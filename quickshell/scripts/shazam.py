#!/usr/bin/env python3
"""Identify the song that's playing (the Control Center's "Music Search").

  shazam.py [system|mic] [seconds] [auto]   listen and recognise. `auto` (the
      background mode) first checks that something is actually playing and
      answers {"ok": false, "error": "silence"} at once if not. Prints JSON lines:
      {"status": "identifying"}   the listening time is up, answers pending
      {"ok": true, "title", "artist", "album", "cover", "url", "spotify"}
      {"ok": false, "error": "nomatch" | "<message>"}      (always the last line)

One continuous recording, many overlapping attempts: the first one after
FIRST seconds on whatever has been captured, then every STEP seconds on the
last WINDOW seconds, up to 3 requests in flight, until a match or `seconds`
(default 20). A song already playing is found in about 5 s; a noisy or quiet
one gets ~11 chances instead of one unlucky 8 s cut. The first match wins.

Recognition is SongRec (Flatpak re.fossplant.songrec): the reverse-engineered
Shazam client, so no API key or account. Its `audio-file-to-recognized-song`
takes a file; the sandbox can't see ~/.cache unless it's granted per call
(--filesystem), which is why the cuts live in a temp dir in ~/.cache/sichos.
"system" records the default sink's monitor (what the PC is playing), "mic"
the default source. parecord is used rather than pw-record (not installed
here); raw 16 kHz mono s16le is all Shazam's fingerprinter uses.
"""
import json, os, shutil, signal, subprocess, sys, tempfile, threading, time, wave
from concurrent.futures import ThreadPoolExecutor

APP = "re.fossplant.songrec"
RATE, FIRST, STEP, WINDOW, PARALLEL = 16000, 4.0, 1.5, 8.0, 3


def emit(d):
    print(json.dumps(d), flush=True)


def parse(data):
    track = data.get("track")
    if not track:
        return None
    album = ""
    for sec in track.get("sections", []):
        for m in sec.get("metadata", []) or []:
            if m.get("title") == "Album":
                album = m.get("text", "")
    spotify = ""
    for p in (track.get("hub") or {}).get("providers", []):
        if p.get("type") == "SPOTIFY":
            for a in p.get("actions", []):
                if a.get("uri", "").startswith("spotify:"):
                    spotify = a["uri"]
    images = track.get("images") or {}
    return {"ok": True, "title": track.get("title", ""), "artist": track.get("subtitle", ""),
            "album": album, "cover": images.get("coverarthq") or images.get("coverart", ""),
            "url": track.get("url", ""), "spotify": spotify}


def playing():
    """Any uncorked stream playing to a sink (pactl's own JSON)."""
    try:
        r = subprocess.run(["pactl", "-f", "json", "list", "sink-inputs"], capture_output=True, text=True, timeout=5)
        return any(not s.get("corked") for s in json.loads(r.stdout))
    except Exception:
        return True  # can't tell: listen anyway


def main():
    source = sys.argv[1] if len(sys.argv) > 1 else "system"
    total = float(sys.argv[2]) if len(sys.argv) > 2 else 20.0
    if len(sys.argv) > 3 and sys.argv[3] == "auto" and source == "system" and not playing():
        emit({"ok": False, "error": "silence"})
        return
    cache = os.path.expanduser("~/.cache/sichos")
    os.makedirs(cache, exist_ok=True)
    tmp = tempfile.mkdtemp(prefix="shazam-", dir=cache)
    dev = "@DEFAULT_SINK@.monitor" if source == "system" else "@DEFAULT_SOURCE@"
    rec = subprocess.Popen(
        ["parecord", f"--device={dev}", "--format=s16le", f"--rate={RATE}", "--channels=1", "--raw"],
        stdout=subprocess.PIPE, stderr=subprocess.DEVNULL)

    buf, lock = bytearray(), threading.Lock()

    def reader():
        while True:
            chunk = rec.stdout.read(3200)
            if not chunk:
                return
            with lock:
                buf.extend(chunk)
    threading.Thread(target=reader, daemon=True).start()

    def finish(d):
        emit(d)
        rec.kill()
        shutil.rmtree(tmp, ignore_errors=True)
        os._exit(0)  # running songrec requests aren't worth waiting for

    def attempt(n):
        with lock:
            pcm = bytes(buf[-int(WINDOW * RATE) * 2:])
        path = os.path.join(tmp, f"{n}.wav")
        with wave.open(path, "wb") as w:
            w.setnchannels(1); w.setsampwidth(2); w.setframerate(RATE)
            w.writeframes(pcm)
        r = subprocess.run(
            ["flatpak", "run", f"--filesystem={cache}", "--command=songrec", APP,
             "audio-file-to-recognized-song", path],
            capture_output=True, text=True, timeout=40)
        try:
            return parse(json.loads(r.stdout)), None
        except ValueError:
            return None, (r.stderr.strip().splitlines() or ["SongRec failed"])[-1]

    # SIGTERM from the shell's cancel; SIGINT can be ignored when we're started detached.
    def cancelled(*_):
        finish({"ok": False, "error": "cancelled"})
    signal.signal(signal.SIGTERM, cancelled)
    signal.signal(signal.SIGINT, cancelled)
    pool = ThreadPoolExecutor(max_workers=PARALLEL)
    futures, errors, sent = [], [], 0
    start, next_at, said = time.monotonic(), FIRST, False
    try:
        while True:
            now = time.monotonic() - start
            done = [f for f in futures if f.done()]
            for f in done:
                futures.remove(f)
                try:
                    hit, err = f.result()
                except Exception as e:
                    hit, err = None, str(e)
                if hit:
                    finish(hit)
                if err:
                    errors.append(err)
            if rec.poll() is not None and not buf:
                finish({"ok": False, "error": "parecord failed"})
            if now < total and now >= next_at:
                # Skip a cut while every slot is busy rather than queueing stale audio.
                if len(futures) < PARALLEL:
                    sent += 1
                    futures.append(pool.submit(attempt, sent))
                next_at += STEP
            elif now >= total:
                if not said:
                    emit({"status": "identifying"}); said = True
                    rec.kill()
                if not futures:
                    # Every attempt failed to even ask: report that, not "nothing found".
                    finish({"ok": False, "error": errors[-1] if errors and len(errors) >= sent else "nomatch"})
            time.sleep(0.1)
    except KeyboardInterrupt:  # cancelled
        finish({"ok": False, "error": "cancelled"})


main()
