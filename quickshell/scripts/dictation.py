#!/usr/bin/env python3
"""Dictation (SUPER+H, keybindings.lua; Settings > Apps > Dictation, the
launcher's Controls and the Control Center tile call this too): hold the key,
speak, let go, and what was said is typed into the focused window. Speech
recognition is local (faster-whisper, Whisper on the CPU); no audio leaves
the machine.

    dictation.py press | release   the key's two halves (see "Modes" below)
    dictation.py toggle            start listening / stop and type
    dictation.py cancel            stop listening, throw the audio away
    dictation.py setup [MODEL]     install the engine and download MODEL
    dictation.py info              JSON: engine installed, models on disk
    dictation.py remove MODEL      delete a downloaded model

Engine: faster-whisper (CTranslate2, int8 on the CPU), in a venv this script
makes under ~/.local/share/sichos/dictation (first use, not install.sh).
Picked over whisper.cpp after measuring on the 780M machine: Fedora's
whisper-cpp package is only libwhisper/libggml built for HIP (ROCm, which
doesn't support the 780M's gfx1103 officially) -- no CLI -- so the GPU route
would be a hand build. On the CPU, `small` int8 took ~2 s for 7-11 s of real
Ukrainian and English speech and got it right; `base` ~0.7 s but mangles
Ukrainian (heard as Russian); large-v3-turbo 17+ s. So `small` is the default.
The venv is python3.14's (packages.txt): PyAV, which faster-whisper imports,
has no wheel for Fedora's default 3.15 and won't build without ffmpeg-devel.

Who owns the model: a detached daemon (`serve`, this script under the venv's
python, setsid) -- not the shell, which hot-reloads, and not one process per
key press, which would pay ~1-2 s of import + model load each time. It loads
the model on a press, in parallel with the recording, and exits after
IDLE_EXIT seconds without use, which frees its ~0.5-1 GB. The client half
(every command above) is stdlib only and runs under the system python: it
starts the daemon when there's none and talks to it over SOCK.

State for the shell (Dictation.qml, DictationOSD.qml): STATE, rewritten on
every change and ~15x a second while listening (the mic level):
{pid, phase: idle|listening|transcribing|done|error|setup, level 0..1,
started (ms), latched, text, lang, message, progress (0..1 or -1), model}.

Modes (settings "mode"): "auto" -- hold to talk, or tap to start and tap
again to stop; "hold" -- only while held; "toggle" -- each press starts or
stops. A recording also ends by itself after MAX_SECONDS.

Output (settings "output"): "type" -- wtype types it (checked on Cyrillic in
kitty and GTK); "paste" -- copied, then Ctrl+V (Ctrl+Shift+V in a
terminal); "clipboard" -- only copied. Text is typed only once the key is
up: wtype's keys with SUPER still held would hit SUPER+<letter> binds.

Settings: ~/.config/quickshell/dictation.json (Settings > Apps > Dictation),
read on every press so changes apply at once; missing keys = DEFAULTS.
"""
import json
import math
import os
import shutil
import signal
import socket
import struct
import subprocess
import sys
import threading
import time
import urllib.request

HOME = os.path.expanduser("~")
RUNTIME = os.environ.get("XDG_RUNTIME_DIR") or f"/run/user/{os.getuid()}"
STATE = os.path.join(RUNTIME, "sichos-dictation.json")
SOCK = os.path.join(RUNTIME, "sichos-dictation.sock")
SETTINGS = os.path.join(HOME, ".config/quickshell/dictation.json")
DATA = os.path.join(os.environ.get("XDG_DATA_HOME") or os.path.join(HOME, ".local/share"), "sichos/dictation")
VENV = os.path.join(DATA, "venv")
VENV_PY = os.path.join(VENV, "bin/python")
MODELS = os.path.join(DATA, "models")
LOG = os.path.join(DATA, "dictation.log")
PYTHON = "python3.14"
# Pinned: the transcribe()/detect_language() keywords below are 1.2's.
ENGINE = ["faster-whisper==1.2.1"]

DEFAULTS = {
    "model": "small",       # base | small | medium
    "language": "auto",     # auto (English or Ukrainian) | any | en | uk | ...
    "mode": "auto",         # auto | hold | toggle
    "output": "type",       # type | paste | clipboard
    "mic": "",              # "" = the default source, else a PulseAudio source name
}
# Hugging Face repos of the CTranslate2 conversions faster-whisper itself
# uses for these names (faster_whisper/utils.py _MODELS).
REPOS = {
    "base": "Systran/faster-whisper-base",
    "small": "Systran/faster-whisper-small",
    "medium": "Systran/faster-whisper-medium",
}
# Languages "auto" chooses between. Whisper's own 99-way detection on a few
# seconds of speech misfires (base heard real Ukrainian as Russian; short
# clips came back as Persian/Latin), so auto only weighs the user's two.
AUTO_LANGS = ("en", "uk")
RATE = 16000
CHUNK = RATE // 15 * 2       # bytes per level update (~15 Hz, s16le mono)
MAX_SECONDS = 120
TAP = 0.35                   # a press released sooner is a tap (auto mode)
KEY_WAIT = 10                # seconds output waits for the key to come up
IDLE_EXIT = 600
TERMINALS = {"kitty", "foot", "alacritty", "org.wezfurlong.wezterm", "com.mitchellh.ghostty",
             "org.gnome.ptyxis", "org.gnome.console", "konsole", "xterm"}


def settings():
    s = dict(DEFAULTS)
    try:
        with open(SETTINGS) as f:
            s.update({k: v for k, v in json.load(f).items() if k in DEFAULTS})
    except (OSError, ValueError):
        pass
    if s["model"] not in REPOS:
        s["model"] = DEFAULTS["model"]
    return s


def write_state(st):
    tmp = STATE + ".tmp"
    with open(tmp, "w") as f:
        json.dump(st, f)
    os.replace(tmp, STATE)


def log(*a):
    try:
        os.makedirs(DATA, exist_ok=True)
        with open(LOG, "a") as f:
            print(time.strftime("%F %T"), *a, file=f)
    except OSError:
        pass


def model_dir(name):
    return os.path.join(MODELS, name)


def model_ready(name):
    return os.path.exists(os.path.join(model_dir(name), ".complete"))


def engine_ready():
    return os.path.exists(os.path.join(VENV, ".complete"))


# ── Client ──

def send(cmd, start=True):
    """Hands `cmd` to the daemon, starting one if needed. False if none."""
    for attempt in range(40):
        try:
            s = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
            s.settimeout(2)
            s.connect(SOCK)
            s.sendall(cmd.encode() + b"\n")
            s.close()
            return True
        except OSError:
            if not start:
                return False
            if attempt == 0:
                spawn_daemon()
            time.sleep(0.05)
    return False


def spawn_daemon():
    subprocess.Popen([VENV_PY, os.path.abspath(__file__), "serve"], start_new_session=True,
                     stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL,
                     stderr=open(LOG, "a") if os.path.isdir(DATA) else subprocess.DEVNULL)


def setup_running():
    try:
        with open(STATE) as f:
            st = json.load(f)
        if st.get("phase") == "setup":
            os.kill(st["pid"], 0)
            return True
    except (OSError, ValueError, KeyError):
        pass
    return False


def start_setup(model):
    """Runs setup detached, so the key's client returns at once."""
    if setup_running():
        return
    subprocess.Popen([sys.executable, os.path.abspath(__file__), "setup", model], start_new_session=True,
                     stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)


def client(cmd):
    s = settings()
    if not (engine_ready() and model_ready(s["model"])):
        # First use: the key installs what's missing (with progress in the
        # overlay) instead of recording into nothing.
        if cmd in ("press", "toggle"):
            start_setup(s["model"])
        return
    if cmd in ("release", "cancel", "stop"):
        send(cmd, start=False)
    else:
        send(cmd)


# ── Setup (system python) ──

def setup(model):
    st = {"pid": os.getpid(), "phase": "setup", "level": 0, "progress": -1, "model": model,
          "message": "Installing the engine"}
    write_state(st)
    os.makedirs(DATA, exist_ok=True)
    try:
        if not engine_ready():
            if not shutil.which(PYTHON):
                raise RuntimeError(f"{PYTHON} isn't installed (./update.sh system)")
            shutil.rmtree(VENV, ignore_errors=True)
            with open(LOG, "a") as lf:
                subprocess.run([PYTHON, "-m", "venv", VENV], check=True, stdout=lf, stderr=lf)
                subprocess.run([os.path.join(VENV, "bin/pip"), "install", "--disable-pip-version-check",
                                "--progress-bar", "off", *ENGINE], check=True, stdout=lf, stderr=lf)
            open(os.path.join(VENV, ".complete"), "w").close()
        if not model_ready(model):
            download(model, st)
        st.update(phase="done", progress=1, text="", message="Ready: hold SUPER+H and speak")
        write_state(st)
        time.sleep(3)
        st.update(phase="idle", message="")
        write_state(st)
    except Exception as e:  # shown in the overlay, details in the log
        log("setup failed:", repr(e))
        st.update(phase="error", progress=-1, message="Setup failed: " + str(e)[:120])
        write_state(st)
        time.sleep(6)
        st.update(phase="idle", message="")
        write_state(st)
        sys.exit(1)


def download(model, st):
    repo = REPOS[model]
    with urllib.request.urlopen(f"https://huggingface.co/api/models/{repo}?blobs=true", timeout=30) as r:
        files = [(f["rfilename"], f.get("size") or 0) for f in json.load(r)["siblings"]
                 if not f["rfilename"].startswith(".") and f["rfilename"] != "README.md"]
    total = sum(sz for _, sz in files) or 1
    d = model_dir(model)
    os.makedirs(d, exist_ok=True)
    done = 0
    st.update(message="Downloading the model", progress=0)
    write_state(st)
    last = 0
    for name, size in files:
        path = os.path.join(d, name)
        if os.path.exists(path) and size and os.path.getsize(path) == size:
            done += size
            continue
        with urllib.request.urlopen(f"https://huggingface.co/{repo}/resolve/main/{name}", timeout=30) as r, \
                open(path + ".part", "wb") as f:
            while True:
                buf = r.read(1 << 16)
                if not buf:
                    break
                f.write(buf)
                done += len(buf)
                if time.monotonic() - last > 0.25:
                    last = time.monotonic()
                    st["progress"] = min(done / total, 1)
                    write_state(st)
        os.replace(path + ".part", path)
    open(os.path.join(d, ".complete"), "w").close()


def info():
    out = {"engine": engine_ready(), "python": bool(shutil.which(PYTHON)), "setup": setup_running(),
           "models": {}}
    for name in REPOS:
        size = 0
        if model_ready(name):
            for f in os.listdir(model_dir(name)):
                size += os.path.getsize(os.path.join(model_dir(name), f))
        out["models"][name] = size
    print(json.dumps(out))


# ── Daemon (venv python) ──

class Daemon:
    def __init__(self):
        self.lock = threading.RLock()
        self.st = {"pid": os.getpid(), "phase": "idle", "level": 0, "started": 0, "latched": False,
                   "text": "", "lang": "", "message": "", "progress": -1, "model": ""}
        self.model = None
        self.model_name = ""
        self.loading = None          # thread loading the model
        self.rec = None              # parecord
        self.audio = bytearray()
        self.pressed_at = 0.0
        self.key_down = False
        self.cfg = settings()
        self.last_use = time.monotonic()
        self.job = 0                 # bumps on every new recording / cancel

    def publish(self, **kw):
        with self.lock:
            self.st.update(kw)
            write_state(self.st)

    # The model loads on the press, while the user is still talking.
    def ensure_model(self):
        name = self.cfg["model"]
        if self.model is not None and self.model_name == name:
            return
        if self.loading and self.loading.is_alive():
            return

        def load():
            from faster_whisper import WhisperModel
            t = time.monotonic()
            m = WhisperModel(model_dir(name), device="cpu", compute_type="int8",
                             cpu_threads=min(8, os.cpu_count() or 4))
            self.model, self.model_name = m, name
            log(f"loaded {name} in {time.monotonic() - t:.1f}s")
        self.model = None
        self.loading = threading.Thread(target=load, daemon=True)
        self.loading.start()

    def start(self):
        self.cfg = settings()
        self.job += 1
        self.audio = bytearray()
        self.ensure_model()
        cmd = ["parecord", "--raw", "--format=s16le", f"--rate={RATE}", "--channels=1", "--latency-msec=30",
               "--client-name=Dictation", "--stream-name=Dictation",
               "--property=application.icon_name=audio-input-microphone"]
        if self.cfg["mic"]:
            cmd.append("--device=" + self.cfg["mic"])
        self.rec = subprocess.Popen(cmd, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL)
        job = self.job
        threading.Thread(target=self.read_mic, args=(self.rec, job), daemon=True).start()
        self.publish(phase="listening", level=0, started=int(time.time() * 1000), latched=False,
                     text="", message="", lang="", model=self.cfg["model"])

    def read_mic(self, proc, job):
        while True:
            buf = proc.stdout.read(CHUNK)
            if not buf:
                break
            if job != self.job:
                continue
            self.audio += buf
            n = len(buf) // 2
            samples = struct.unpack(f"<{n}h", buf[:n * 2])
            rms = math.sqrt(sum(x * x for x in samples) / max(n, 1)) / 32768
            # -55 dBFS (room) .. -15 dBFS (close speech) -> 0..1
            level = max(0.0, min(1.0, (20 * math.log10(rms + 1e-9) + 55) / 40))
            self.publish(level=round(level, 3))
            if len(self.audio) > MAX_SECONDS * RATE * 2:
                threading.Thread(target=self.finish, daemon=True).start()
                break

    def stop_rec(self):
        if self.rec:
            self.rec.terminate()
            try:
                self.rec.wait(2)
            except subprocess.TimeoutExpired:
                self.rec.kill()
            self.rec = None

    def finish(self):
        with self.lock:
            if self.st["phase"] != "listening":
                return
            # A few ms more: the end of the last word is still in parecord's buffer.
            time.sleep(0.12)
            self.stop_rec()
            job = self.job
            self.publish(phase="transcribing", level=0)
        threading.Thread(target=self.transcribe, args=(job, bytes(self.audio)), daemon=True).start()

    def cancel(self):
        with self.lock:
            self.job += 1
            self.stop_rec()
            self.publish(phase="idle", level=0, latched=False, text="")

    def transcribe(self, job, raw):
        import numpy as np
        try:
            audio = np.frombuffer(raw, np.int16).astype(np.float32) / 32768
            if len(audio) < RATE * 0.3 or float(np.abs(audio).max(initial=0)) < 0.01:
                return self.done(job, "", "", "Didn't hear anything")
            if self.loading:
                self.loading.join()
            if self.model is None:
                return self.done(job, "", "", "The speech model didn't load (see dictation.log)")
            t = time.monotonic()
            lang = self.cfg["language"]
            if lang == "any":
                lang = None
            elif lang == "auto":
                # One extra encoder pass on the first 30 s; restricted to AUTO_LANGS.
                _, _, probs = self.model.detect_language(audio)
                probs = dict(probs)
                lang = max(AUTO_LANGS, key=lambda l: probs.get(l, 0))
            segs, inf = self.model.transcribe(audio, language=lang, beam_size=1, vad_filter=False,
                                              condition_on_previous_text=False, without_timestamps=True)
            text = " ".join(s.text.strip() for s in segs).strip()
            log(f"{len(audio) / RATE:.1f}s audio -> {time.monotonic() - t:.2f}s, {inf.language}")
            if job != self.job:
                return
            if not text:
                return self.done(job, "", inf.language, "Didn't catch that")
            note = self.output(text)
            self.done(job, text, inf.language, note or "")
        except Exception as e:
            log("transcribe failed:", repr(e))
            self.done(job, "", "", "Dictation failed: " + str(e)[:100])

    def output(self, text):
        mode = self.cfg["output"]
        if mode == "clipboard":
            subprocess.run(["wl-copy", "--", text])
            return None
        # The key must be up first (wtype's letters plus a held SUPER would be
        # SUPER+letter binds); and a little later than the release, as SUPER
        # tends to come up just after the letter.
        # Never typed with it still down (checked live: a missed release
        # plus a timeout typed "...r...e..." as SUPER+R, SUPER+E): after
        # KEY_WAIT it goes to the clipboard instead.
        deadline = time.monotonic() + KEY_WAIT
        while self.key_down and time.monotonic() < deadline:
            time.sleep(0.03)
        if self.key_down:
            subprocess.run(["wl-copy", "--", text])
            return "Copied: the key was still held"
        time.sleep(max(0.0, 0.35 - (time.monotonic() - self.released_at)))
        win = {}
        try:
            win = json.loads(subprocess.run(["hyprctl", "activewindow", "-j"], capture_output=True,
                                            text=True).stdout or "{}")
        except ValueError:
            pass
        # Dictating again into the same window soon after: the sentences
        # would run together ("...витихає.And so"), so a space goes first.
        # Address plus pid: Hyprland reuses a closed window's address.
        addr, now = f'{win.get("address", "")}:{win.get("pid", "")}' if win else "", time.monotonic()
        if addr and self.last_out[0] == addr and now - self.last_out[1] < 300 and text[0] not in ",.;:!?)":
            text = " " + text
        self.last_out = (addr, now)
        if mode == "paste":
            subprocess.run(["wl-copy", "--", text])
            cls = (win.get("class") or "").lower()
            mods = ["ctrl", "shift"] if cls in TERMINALS else ["ctrl"]
            # Released explicitly: without the -m's kitty ignored the key
            # (checked: nothing pasted; with them it pastes).
            subprocess.run(["wtype", *[a for m in mods for a in ("-M", m)], "-k", "v",
                            *[a for m in reversed(mods) for a in ("-m", m)]])
        else:
            subprocess.run(["wtype", "--", text])

    def done(self, job, text, lang, message):
        if job != self.job:
            return
        self.last_use = time.monotonic()
        self.publish(phase="error" if message else "done", text=text, lang=lang or "", message=message,
                     latched=False, level=0)
        time.sleep(1.6 if not message else 2.5)
        with self.lock:
            if job == self.job and self.st["phase"] in ("done", "error"):
                self.publish(phase="idle", message="")

    released_at = 0.0
    last_out = ("", 0.0)       # (window address, time) of the last text typed

    def handle(self, cmd):
        self.last_use = time.monotonic()
        phase = self.st["phase"]
        mode = settings()["mode"]
        if cmd == "press":
            self.key_down = True
            if phase == "listening":
                # Second tap of a latched (or toggle-mode) recording.
                self.finish()
                self.key_down = True
                return
            self.pressed_at = time.monotonic()
            self.start()
        elif cmd == "release":
            self.key_down = False
            self.released_at = time.monotonic()
            if phase != "listening" or self.st.get("latched"):
                return
            if mode == "toggle" or (mode == "auto" and time.monotonic() - self.pressed_at < TAP):
                self.publish(latched=True)
            else:
                self.finish()
        elif cmd == "toggle":
            self.released_at = time.monotonic()
            if phase == "listening":
                self.finish()
            else:
                self.start()
                self.publish(latched=True)
        elif cmd == "cancel":
            self.cancel()
        elif cmd == "stop":
            if phase == "listening":
                self.finish()

    def serve(self):
        try:
            os.unlink(SOCK)
        except FileNotFoundError:
            pass
        srv = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
        srv.bind(SOCK)
        os.chmod(SOCK, 0o600)
        srv.listen(8)
        srv.settimeout(5)
        write_state(self.st)
        signal.signal(signal.SIGTERM, lambda *_: sys.exit(0))
        try:
            while True:
                try:
                    conn, _ = srv.accept()
                except socket.timeout:
                    if self.st["phase"] == "idle" and time.monotonic() - self.last_use > IDLE_EXIT:
                        break
                    continue
                with conn:
                    conn.settimeout(2)
                    try:
                        line = conn.makefile().readline().strip()
                    except OSError:
                        continue
                with self.lock:
                    self.handle(line)
        finally:
            self.stop_rec()
            try:
                os.unlink(SOCK)
            except OSError:
                pass
            try:
                with open(STATE) as f:
                    if json.load(f).get("pid") == os.getpid():
                        os.unlink(STATE)
            except (OSError, ValueError):
                pass


def main():
    args = sys.argv[1:]
    cmd = args[0] if args else "toggle"
    if cmd == "serve":
        Daemon().serve()
    elif cmd == "setup":
        setup(args[1] if len(args) > 1 and args[1] in REPOS else settings()["model"])
    elif cmd == "info":
        info()
    elif cmd == "remove" and len(args) > 1 and args[1] in REPOS:
        shutil.rmtree(model_dir(args[1]), ignore_errors=True)
    elif cmd in ("press", "release", "toggle", "cancel", "stop"):
        client(cmd)
    else:
        print(__doc__)
        sys.exit(2)


if __name__ == "__main__":
    main()
