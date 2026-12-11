#!/usr/bin/env python3
"""YouTube downloads for the launcher (Launcher.qml + the YtDownload singleton).

  yt-download.py probe <url>          one JSON line: title, channel, duration,
                                      views, a local thumbnail, the heights on
                                      offer with a size estimate for each
  yt-download.py get <url> <preset>   download; preset = best | audio[:mp3|m4a|opus]
                                      | <height>[:avc1|vp9|av01]
  yt-download.py status               every job as one JSON list

`get` is started detached (Quickshell.execDetached) so a shell reload doesn't
kill a download half way; it reports progress by rewriting a small JSON file
per job under $XDG_RUNTIME_DIR/sichos-ytdl/jobs/, which the singleton reads
with `status` while the launcher is open -- the notification server has no
progress bars, and replacing a toast every second would flood the history.
Start, finish and failure are notifications.

Files go to the XDG Downloads folder as "<title> [<id>] 1080p AV1.mp4" (the id
keeps two videos of the same name apart, the quality two downloads of one
video, and a repeat download is a no-op).
"""
import hashlib
import json
import os
import re
import subprocess
import sys
import time
import urllib.request

RUN = os.path.join(os.environ.get("XDG_RUNTIME_DIR") or "/tmp", "sichos-ytdl")
JOBS = os.path.join(RUN, "jobs")
THUMBS = os.path.join(RUN, "thumbs")


def downloads_dir():
    try:
        d = subprocess.run(["xdg-user-dir", "DOWNLOAD"], capture_output=True, text=True).stdout.strip()
    except OSError:
        d = ""
    return d or os.path.expanduser("~/Downloads")


def job_key(url, preset):
    return hashlib.sha1((url + "\n" + preset).encode()).hexdigest()[:16]


def write_json(path, data):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    tmp = path + ".tmp"
    with open(tmp, "w") as f:
        json.dump(data, f)
    os.replace(tmp, path)


def thumbnail_urls(info):
    # The default `thumbnail` is often .webp, which Qt only decodes with the
    # imageformats plugin; YouTube offers the same sizes as .jpg too. Best
    # first -- the biggest ones 404 on old or low-res videos, so `fetch`
    # walks down the list.
    jpgs = [t for t in info.get("thumbnails") or [] if re.search(r"\.jpe?g(\?|$)", t.get("url", ""))]
    jpgs.sort(key=lambda t: (t.get("preference") or 0, t.get("width") or 0), reverse=True)
    return [t["url"] for t in jpgs][:6] + ([info["thumbnail"]] if info.get("thumbnail") else [])


def fetch_thumbnail(info):
    path = os.path.join(THUMBS, re.sub(r"[^\w-]", "_", info.get("id") or "x") + ".jpg")
    if os.path.exists(path):
        return path
    os.makedirs(THUMBS, exist_ok=True)
    for url in thumbnail_urls(info):
        try:
            with urllib.request.urlopen(url, timeout=8) as r, open(path + ".tmp", "wb") as f:
                f.write(r.read())
            os.replace(path + ".tmp", path)
            return path
        except Exception:
            continue
    return ""


def size_of(f):
    return f.get("filesize") or f.get("filesize_approx") or 0


def probe(url):
    p = subprocess.run(["yt-dlp", "-J", "--no-playlist", "--no-warnings", url], capture_output=True, text=True)
    if p.returncode != 0:
        err = [l for l in p.stderr.splitlines() if l.startswith("ERROR")]
        msg = (err[-1] if err else p.stderr.strip().splitlines()[-1:] or ["yt-dlp failed"])
        msg = msg if isinstance(msg, str) else msg[0]
        print(json.dumps({"url": url, "error": re.sub(r"^ERROR:\s*(\[[^\]]*\]\s*)?([\w-]+:\s*)?", "", msg)}))
        return
    info = json.loads(p.stdout)
    fmts = info.get("formats") or []
    audio = [f for f in fmts if f.get("vcodec") == "none" and f.get("acodec") not in (None, "none")]
    m4a = max((size_of(f) for f in audio if f.get("ext") == "m4a"), default=0)
    opus = max((size_of(f) for f in audio if (f.get("acodec") or "").startswith("opus")), default=0)
    any_audio = max((size_of(f) for f in audio), default=0)
    video = [f for f in fmts if f.get("vcodec") not in (None, "none") and f.get("height")]
    heights = sorted({f["height"] for f in video if f["height"] >= 144}, reverse=True)
    # Per height, every codec family on offer: its size (the biggest stream
    # of that family with a known size -- the HLS duplicates have none --
    # plus the m4a audio `get` merges in) and frame rate.
    codecs, sizes = {}, {}
    for h in heights:
        at = [f for f in video if f["height"] == h]
        fams = []
        for fam in CODECS:
            mine = [f for f in at if codec_family(f) == fam]
            if not mine:
                continue
            v = max((size_of(f) for f in mine), default=0)
            fams.append({"id": fam, "size": v + (m4a or any_audio) if v else 0,
                         "fps": max((f.get("fps") or 0 for f in mine), default=0)})
        if fams:
            codecs[str(h)] = fams
        d = default_codec(h, [c["id"] for c in fams])
        size = next((c["size"] for c in fams if c["id"] == d), 0)
        if size:
            sizes[str(h)] = size
    duration = info.get("duration") or 0
    print(json.dumps({
        "url": url,
        "id": info.get("id"),
        "title": info.get("title") or "",
        "channel": info.get("channel") or info.get("uploader") or "",
        "duration": duration,
        "views": info.get("view_count") or 0,
        "uploaded": info.get("upload_date") or "",
        "thumb": fetch_thumbnail(info),
        "heights": heights,
        "sizes": sizes,
        "codecs": codecs,
        # MP3 is re-encoded at yt-dlp's default VBR (~130 kbit/s); M4A and
        # Opus are YouTube's own streams, copied as they are.
        "audio": {"mp3": int(duration * 130000 / 8) if duration else any_audio, "m4a": m4a, "opus": opus},
        "audioSize": any_audio,
        "isLive": bool(info.get("is_live")),
    }))


# Codec families YouTube serves, best-supported first, as `vcodec` prefixes
# (VP9 shows up as both "vp9" and "vp09.00...").
CODECS = ["avc1", "vp9", "av01"]
CODEC_NAMES = {"avc1": "H.264", "vp9": "VP9", "av01": "AV1"}
CODEC_RE = {"avc1": "^avc1", "vp9": "^vp0?9", "av01": "^av01"}


def codec_family(f):
    v = (f.get("vcodec") or "").lower()
    for fam in CODECS:
        if re.match(CODEC_RE[fam], v):
            return fam
    return None


def default_codec(height, available):
    # H.264 where it exists (up to 1080p on YouTube: plays everywhere),
    # else AV1 (fits MP4, smaller than VP9), else whatever there is.
    for fam in (["avc1", "av01", "vp9"] if height <= 1080 else ["av01", "vp9", "avc1"]):
        if fam in available:
            return fam
    return available[0] if available else None


def parse_preset(preset):
    """best | audio[:mp3|m4a|opus] | <height>[:<codec family>]"""
    kind, _, sub = preset.partition(":")
    if kind == "audio":
        return "audio", sub or "mp3"
    if kind == "best":
        return "best", None
    return int(kind), sub or None


def format_args(preset):
    h, sub = parse_preset(preset)
    if h == "audio":
        if sub == "m4a":
            return ["-f", "ba[ext=m4a]/ba", "--embed-metadata"]
        if sub == "opus":
            # Remuxed out of its WebM into .opus -- no re-encode.
            return ["-f", "ba[acodec=opus]/ba", "-x", "--audio-format", "opus", "--embed-metadata"]
        return ["-t", "mp3", "--embed-metadata"]
    if h == "best":
        return ["-f", "bv*+ba/b", "-S", "res,ext:mp4:m4a", "--merge-output-format", "mp4", "--embed-metadata"]
    mp4 = ["--merge-output-format", "mp4", "--embed-metadata"]
    if sub:
        # Exactly this height and codec, m4a audio (AAC) where there is one.
        v = "bv*[height=%d][vcodec~='%s']" % (h, CODEC_RE[sub])
        return ["-f", "%s+ba[ext=m4a]/%s+ba" % (v, v)] + mp4
    cap = "[height<=%d]" % h
    sel = ["-f", "bv*%s+ba/b%s/b" % (cap, cap)]
    if h <= 1080:
        # -t mp4 sorts H.264/AAC first (plays everywhere), but it ranks the
        # codec above resolution, so it can't be used where no H.264 exists
        # (1440p/2160p would quietly fall back to 1080p).
        return sel + ["-t", "mp4", "--embed-metadata"]
    return sel + ["-S", "res,ext:mp4:m4a"] + mp4


def describe(preset):
    """The notification's wording and the file name's quality suffix."""
    h, sub = parse_preset(preset)
    if h == "audio":
        return "audio (%s)" % sub.upper(), ""
    if h == "best":
        return "best quality", " %(height)sp"
    codec = CODEC_NAMES.get(sub, "")
    return ("%dp %s" % (h, codec)).strip(), (" %dp %s" % (h, codec)).rstrip()


def notify(*args, wait=False):
    cmd = ["notify-send", "-a", "YouTube Downloader"] + list(args)
    try:
        if wait:
            return subprocess.run(cmd, capture_output=True, text=True).stdout.strip()
        subprocess.Popen(cmd, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    except OSError:
        pass
    return ""


PROGRESS = re.compile(r"^PROG\s+(\S+)\s+(.*?)\s*\|\s*(.*?)\s*\|\s*(\S*)\s*$")


def get(url, preset, title, thumb):
    key = job_key(url, preset)
    path = os.path.join(JOBS, key + ".json")
    # Already running (a second Enter, or "best" and its height row): leave it.
    try:
        with open(path) as f:
            prev = json.load(f)
        if prev.get("status") == "running":
            os.kill(prev.get("pid", 0), 0)
            return
    except (OSError, ValueError, TypeError):
        pass
    job = {"key": key, "url": url, "preset": preset, "title": title, "status": "running",
           "percent": 0, "speed": "", "eta": "", "file": "", "error": "", "pid": os.getpid(),
           "started": time.time()}
    write_json(path, job)
    out = downloads_dir()
    os.makedirs(out, exist_ok=True)
    label, suffix = describe(preset)
    notify("-i", thumb or "folder-download", "Downloading " + label, title or url)
    cmd = (["yt-dlp", "--no-playlist", "--newline", "--no-colors", "--no-simulate",
            "-P", out, "-o", "%(title).170B [%(id)s]" + suffix + ".%(ext)s",
            "--progress-template", "download:PROG %(progress._percent_str)s %(progress._speed_str)s | %(progress._eta_str)s | %(info.format_id)s",
            "--print", "after_move:FILE %(filepath)s"]
           + format_args(preset) + [url])
    p = subprocess.Popen(cmd, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
    last_write, errors, parts = 0, [], 0
    last_fmt = None
    for line in p.stdout:
        line = line.rstrip()
        m = PROGRESS.match(line)
        if m:
            pct = float(m.group(1).rstrip("%")) if re.match(r"^[\d.]+%$", m.group(1)) else job["percent"]
            # A video download is usually two streams (video, then audio),
            # each running 0..100%: the video is the first 90%, the audio the
            # rest. A single-file format just stops at 90 until it's done.
            fmt = m.group(4)
            if fmt != last_fmt:
                if last_fmt is not None:
                    parts += 1
                last_fmt = fmt
            if preset == "audio":
                job["percent"] = pct
            else:
                job["percent"] = pct * 0.9 if parts == 0 else min(99.0, 90 + pct / 10)
            job["speed"] = m.group(2).strip()
            job["eta"] = m.group(3).strip()
            if time.time() - last_write > 0.4:
                write_json(path, job)
                last_write = time.time()
        elif line.startswith("FILE "):
            job["file"] = line[5:]
        elif line.startswith("ERROR"):
            errors.append(re.sub(r"^ERROR:\s*(\[[^\]]*\]\s*)?([\w-]+:\s*)?", "", line))
        elif "[Merger]" in line or "[ExtractAudio]" in line or "[VideoConvertor]" in line:
            job["percent"], job["speed"], job["eta"] = 99, "", "Finishing…"
            write_json(path, job)
    p.wait()
    if p.returncode == 0 and job["file"]:
        job.update(status="done", percent=100, speed="", eta="")
        write_json(path, job)
        act = notify("-i", thumb or "folder-download", "-A", "default=Open", "-A", "folder=Show in Folder",
                     "Downloaded", os.path.basename(job["file"]), wait=True)
        if act == "default":
            subprocess.Popen(["xdg-open", job["file"]])
        elif act == "folder":
            show_in_folder(job["file"])
    else:
        job.update(status="failed", error=(errors[-1] if errors else "yt-dlp exited with %d" % p.returncode))
        write_json(path, job)
        notify("-u", "critical", "-i", "dialog-error", "Download failed", job["error"])


def show_in_folder(file):
    # FileManager1.ShowItems opens the folder with the file selected
    # (Nautilus, Dolphin, Thunar all own the name); xdg-open on the folder
    # where nothing does.
    r = subprocess.run(["gdbus", "call", "--session", "--dest", "org.freedesktop.FileManager1",
                        "--object-path", "/org/freedesktop/FileManager1",
                        "--method", "org.freedesktop.FileManager1.ShowItems",
                        "['file://%s']" % urllib.request.pathname2url(file), ""],
                       capture_output=True)
    if r.returncode != 0:
        subprocess.Popen(["xdg-open", os.path.dirname(file)])


def status():
    jobs = []
    if os.path.isdir(JOBS):
        for name in os.listdir(JOBS):
            if not name.endswith(".json"):
                continue
            try:
                with open(os.path.join(JOBS, name)) as f:
                    job = json.load(f)
            except (OSError, ValueError):
                continue
            # A running job whose process is gone (killed, logout) failed.
            if job.get("status") == "running":
                try:
                    os.kill(job.get("pid", 0), 0)
                except (OSError, TypeError):
                    job.update(status="failed", error="Interrupted")
            jobs.append(job)
    print(json.dumps(jobs))


def main():
    a = sys.argv[1:]
    if len(a) == 2 and a[0] == "probe":
        probe(a[1])
    elif len(a) >= 3 and a[0] == "get":
        get(a[1], a[2], a[3] if len(a) > 3 else "", a[4] if len(a) > 4 else "")
    elif a == ["status"]:
        status()
    else:
        sys.exit(__doc__)


if __name__ == "__main__":
    main()
