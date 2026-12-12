#!/usr/bin/env python3
"""Screen Recording (SUPER+SHIFT+R, keybindings.lua; the Control Center tile,
the launcher's Controls and the bar's red indicator all call this too).

    screen-record.py toggle        start, or stop the running recording
    screen-record.py start [--output NAME | --region WxH+X+Y]
    screen-record.py stop
    screen-record.py pause         pause / resume (SIGUSR2)

`start` without a target asks with slurp -o: a click picks a whole monitor,
a drag a region, Esc cancels (no notification, like text-grab.py). With
"area": "screen" in the settings it takes the focused monitor instead.

Recorder: gpu-screen-recorder (lionheartp/Hyprland COPR). On this AMD box it
captures through KMS (gsr-kms-server, which the package setcaps
cap_sys_admin -- no portal dialog) and encodes on the GPU (VAAPI), and it
mixes desktop + mic into one track by itself ("default_output|default_input").
wf-recorder takes a single audio source, so "both" would have needed a
temporary null-sink + loopbacks. SIGINT finalizes the file (exit 0).

Who owns the recorder: a detached supervisor (this script, forked and
setsid), never the shell. quickshell hot-reloads on every deploy, and a
recorder that's a child of a QML Process dies with the tree -- an mp4 killed
before its SIGINT finalize has no moov atom and doesn't play. The supervisor
writes STATE ($XDG_RUNTIME_DIR/sichos-recording.json: recorder pid, start
time, file) for the shell's ScreenRecord singleton to watch, waits for the
recorder, removes STATE and sends the "saved" notification (Open / Show in
folder) itself, so it arrives however the recording was stopped. `stop` only
signals the pid in STATE.

Controls that stay out of the video: the shell shows a Stop / Pause / mic
pill (RecordingControls.qml) and the bar's red dot only where the recording
can't see them -- STATE carries the recorded box and where the pill goes
(place_controls). Nothing on screen can be *excluded* from this capture:
Hyprland's no_screen_share layer rule exists in this build, but checked
live it (a) paints the layer's whole surface as a black rectangle in
screencopy/portal captures (grim showed a solid black box, transparent
margins included) and (b) is ignored by gpu-screen-recorder's KMS capture,
which reads the scanout buffer (the test layer recorded in full colour).
So the portal / wf-recorder path would only swap "visible" for "a black
box" plus a consent prompt. Recording the only monitor whole leaves no
place: then nothing is shown, and SUPER+SHIFT+R stops.

Settings: ~/.config/quickshell/screen-recording.json (Settings > Apps >
Screen Recording writes it); read here so the keybinding honours them with
the shell down. Missing keys = DEFAULTS.
"""
import fcntl
import json
import os
import signal
import subprocess
import sys
import time

RUNTIME = os.environ.get("XDG_RUNTIME_DIR") or f"/run/user/{os.getuid()}"
STATE = os.path.join(RUNTIME, "sichos-recording.json")
LOCK = os.path.join(RUNTIME, "sichos-recording.lock")
LOG = os.path.join(RUNTIME, "sichos-recording.log")
THUMBS = os.path.join(RUNTIME, "sichos-recording-thumbs")
SETTINGS = os.path.expanduser("~/.config/quickshell/screen-recording.json")

DEFAULTS = {"area": "ask", "audio": "desktop", "format": "mp4", "quality": "very_high",
            "fps": 60, "cursor": True, "folder": ""}
# Container -> (video codec, audio codec). MP4 stays H.264 + AAC so it plays
# and uploads anywhere (gsr's own default audio for mp4 is Opus, which phones
# and some players won't take); MKV/WebM trade that for smaller files.
FORMATS = {"mp4": ("h264", "aac"), "mkv": ("hevc", "opus"), "webm": ("av1", "opus")}
AUDIO = {"desktop": "default_output", "mic": "default_input",
         "both": "default_output|default_input", "none": None}


def settings():
    s = dict(DEFAULTS)
    try:
        with open(SETTINGS) as f:
            s.update(json.load(f))
    except (OSError, ValueError):
        pass
    return s


def folder(s):
    if s.get("folder"):
        return os.path.expanduser(s["folder"])
    try:
        videos = subprocess.run(["xdg-user-dir", "VIDEOS"], capture_output=True, text=True).stdout.strip()
    except OSError:
        videos = ""
    return os.path.join(videos or os.path.expanduser("~/Videos"), "Recordings")


def notify(summary, body="", icon="media-record", actions=()):
    cmd = ["notify-send", "-a", "Screen Recording", "-i", icon]
    for key, label in actions:
        cmd += ["-A", f"{key}={label}"]
    # With actions notify-send waits for one and prints its key.
    r = subprocess.run(cmd + [summary, body], capture_output=True, text=True)
    return r.stdout.strip()


def read_state():
    try:
        with open(STATE) as f:
            st = json.load(f)
        os.kill(st["pid"], 0)
        return st
    except (OSError, ValueError, KeyError):
        # Stale (supervisor killed hard): nothing is recording.
        try:
            os.unlink(STATE)
        except OSError:
            pass
        return None


def write_state(st):
    tmp = STATE + ".tmp"
    with open(tmp, "w") as f:
        json.dump(st, f)
    os.replace(tmp, STATE)


def monitors():
    out = subprocess.run(["hyprctl", "monitors", "-j"], capture_output=True, text=True).stdout
    mons = []
    for m in json.loads(out or "[]"):
        w, h = m["width"] / m["scale"], m["height"] / m["scale"]
        if m.get("transform", 0) % 2:
            w, h = h, w
        mons.append({"name": m["name"], "x": m["x"], "y": m["y"], "w": round(w), "h": round(h),
                     "focused": m.get("focused", False)})
    return mons


def pick_target(s):
    """("monitor", name) or ("region", "WxH+X+Y"), None when cancelled."""
    mons = monitors()
    if s.get("area") == "screen":
        m = next((m for m in mons if m["focused"]), mons[0] if mons else None)
        return ("monitor", m["name"]) if m else None
    sel = subprocess.run(["slurp", "-o", "-d", "-f", "%x %y %w %h"], capture_output=True, text=True)
    if sel.returncode != 0 or not sel.stdout.strip():
        return None
    x, y, w, h = (int(v) for v in sel.stdout.split())
    # slurp -o: a click selects the monitor's whole box. Record that monitor
    # by name then (gsr's monitor capture), not as a region of the same size.
    for m in mons:
        if (m["x"], m["y"], m["w"], m["h"]) == (x, y, w, h):
            return ("monitor", m["name"])
    if w < 2 or h < 2:
        return None
    # H.264/HEVC want even dimensions.
    return ("region", f"{w - w % 2}x{h - h % 2}+{x}+{y}")


# The controls pill (RecordingControls.qml uses the same size, so a planned
# spot is never too small) and its gap from the recorded box / bar.
PILL_W, PILL_H, GAP, BAR_CLEAR = 300, 44, 16, 40


def rect_of(target, mons):
    """The recorded box in layout (logical) coordinates."""
    if target[0] == "monitor":
        m = next((m for m in mons if m["name"] == target[1]), None)
        return (m["x"], m["y"], m["w"], m["h"]) if m else None
    wh, x, y = target[1].split("+")
    w, h = wh.split("x")
    return (int(x), int(y), int(w), int(h))


def intersects(a, b):
    return a[0] < b[0] + b[2] and b[0] < a[0] + a[2] and a[1] < b[1] + b[3] and b[1] < a[1] + a[3]


def place_controls(rect, mons):
    """{monitor, x, y} (x/y relative to that monitor) for the pill, or None
    when every spot is inside the recording."""
    if not rect:
        return None
    free = [m for m in mons if not intersects(rect, (m["x"], m["y"], m["w"], m["h"]))]
    if free:
        # The monitor the user is on (focus), else the pointer's, else any:
        # top centre, under the bar.
        try:
            cx, cy = (int(v) for v in subprocess.run(["hyprctl", "cursorpos"], capture_output=True,
                                                      text=True).stdout.replace(",", " ").split())
        except ValueError:
            cx = cy = None
        m = (next((m for m in free if m["focused"]), None)
             or next((m for m in free if cx is not None and m["x"] <= cx < m["x"] + m["w"]
                      and m["y"] <= cy < m["y"] + m["h"]), None) or free[0])
        return {"monitor": m["name"], "x": (m["w"] - PILL_W) // 2, "y": BAR_CLEAR}
    # A region: just outside it on its own monitor -- below, above, right, left.
    rx, ry, rw, rh = rect
    m = next((m for m in mons if m["x"] <= rx + rw // 2 < m["x"] + m["w"]
              and m["y"] <= ry + rh // 2 < m["y"] + m["h"]), None)
    if not m:
        return None
    mx, my, mw, mh = m["x"], m["y"], m["w"], m["h"]
    top = my + BAR_CLEAR  # not over the bar
    cxs = min(max(rx + (rw - PILL_W) // 2, mx + GAP), mx + mw - PILL_W - GAP)
    cys = min(max(ry + (rh - PILL_H) // 2, top), my + mh - PILL_H - GAP)
    spots = [(cxs, ry + rh + GAP), (cxs, ry - GAP - PILL_H), (rx + rw + GAP, cys), (rx - GAP - PILL_W, cys)]
    for x, y in spots:
        box = (x, y, PILL_W, PILL_H)
        if (x >= mx and y >= top and x + PILL_W <= mx + mw and y + PILL_H <= my + mh
                and not intersects(box, rect)):
            return {"monitor": m["name"], "x": x - mx, "y": y - my}
    return None


def recorder_cmd(s, target, path):
    vcodec, acodec = FORMATS.get(s.get("format"), FORMATS["mp4"])
    cmd = ["gpu-screen-recorder"]
    if target[0] == "monitor":
        cmd += ["-w", target[1]]
    else:
        cmd += ["-w", "region", "-region", target[1]]
    cmd += ["-c", s.get("format") if s.get("format") in FORMATS else "mp4",
            "-k", vcodec, "-ac", acodec, "-f", str(int(s.get("fps") or 60)),
            "-q", str(s.get("quality") or "very_high"),
            "-cursor", "yes" if s.get("cursor", True) else "no", "-o", path]
    audio = AUDIO.get(s.get("audio"), None)
    if audio:
        cmd += ["-a", audio]
    return cmd


def human_size(n):
    for unit in ("B", "KB", "MB", "GB"):
        if n < 1024 or unit == "GB":
            return f"{n:.0f} {unit}" if unit in ("B", "KB") else f"{n:.1f} {unit}"
        n /= 1024


def supervise(s, target, path, lock_fd):
    """Runs in the detached child: record, then tell the user."""
    log = open(LOG, "w")
    rec = subprocess.Popen(recorder_cmd(s, target, path), stdout=log, stderr=subprocess.STDOUT,
                           stdin=subprocess.DEVNULL)
    started = time.time()
    mons = monitors()
    rect = rect_of(target, mons)
    write_state({"pid": rec.pid, "supervisor": os.getpid(), "started": int(started * 1000),
                 "file": path, "target": target[1], "kind": target[0], "audio": s.get("audio"),
                 "rect": list(rect) if rect else None, "controls": place_controls(rect, mons),
                 "paused": False, "pausedAt": 0, "pausedTotal": 0})
    os.close(lock_fd)  # selection's over and STATE says we're recording
    paused_ms = [0]
    try:
        while True:
            try:
                rc = rec.wait(timeout=1)
                break
            except subprocess.TimeoutExpired:
                pass
            try:
                with open(STATE) as f:
                    st = json.load(f)
                now = int(time.time() * 1000)
                paused_ms[0] = st.get("pausedTotal", 0) + (now - st["pausedAt"] if st.get("paused") else 0)
            except (OSError, ValueError, KeyError):
                pass
    finally:
        try:
            os.unlink(STATE)
        except OSError:
            pass
    log.close()
    # The video's length: wall time minus the paused stretches. STATE is
    # gone by now, so the pause bookkeeping came along in `paused_ms`.
    secs = int(time.time() - started - paused_ms[0] / 1000)
    size = os.path.getsize(path) if os.path.exists(path) else 0
    if rc != 0 or size == 0:
        try:
            last = [l for l in open(LOG).read().splitlines() if "error" in l.lower()][-1:]
        except OSError:
            last = []
        notify("Recording failed", (last[0] if last else f"gpu-screen-recorder exited with {rc}")[:200],
               icon="dialog-error")
        return
    os.makedirs(THUMBS, exist_ok=True)
    thumb = os.path.join(THUMBS, os.path.basename(path) + ".png")
    subprocess.run(["ffmpegthumbnailer", "-i", path, "-o", thumb, "-s", "256", "-t", "10%"],
                   stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    icon = thumb if os.path.exists(thumb) else "video-x-generic"
    body = f"{os.path.basename(path)}\n{secs // 60}:{secs % 60:02d} · {human_size(size)}"
    action = notify("Recording saved", body, icon=icon, actions=(("open", "Open"), ("folder", "Show in folder")))
    if action == "open":
        subprocess.Popen(["xdg-open", path])
    elif action == "folder":
        # FileManager1.ShowItems: Nautilus opens the folder with the file
        # selected; fall back to just the folder.
        uri = "file://" + path
        r = subprocess.run(["gdbus", "call", "--session", "--dest", "org.freedesktop.FileManager1",
                            "--object-path", "/org/freedesktop/FileManager1",
                            "--method", "org.freedesktop.FileManager1.ShowItems", f"['{uri}']", ""],
                           capture_output=True)
        if r.returncode != 0:
            subprocess.Popen(["xdg-open", os.path.dirname(path)])


def start(argv):
    lock_fd = os.open(LOCK, os.O_CREAT | os.O_RDWR, 0o600)
    try:
        fcntl.flock(lock_fd, fcntl.LOCK_EX | fcntl.LOCK_NB)
    except BlockingIOError:
        return 0  # a selection is already on screen
    if read_state():
        return 0
    s = settings()
    if "--output" in argv:
        target = ("monitor", argv[argv.index("--output") + 1])
    elif "--region" in argv:
        target = ("region", argv[argv.index("--region") + 1])
    else:
        target = pick_target(s)
    if not target:
        return 0
    out_dir = folder(s)
    os.makedirs(out_dir, exist_ok=True)
    ext = s.get("format") if s.get("format") in FORMATS else "mp4"
    path = os.path.join(out_dir, time.strftime("recording-%Y-%m-%d_%H-%M-%S.") + ext)

    # Detach: the caller (Hyprland's exec, the shell's execDetached) gets
    # its exit right away; the child keeps the lock until STATE is written.
    if os.fork() > 0:
        return 0
    os.setsid()
    devnull = os.open(os.devnull, os.O_RDWR)
    for fd in (0, 1, 2):
        os.dup2(devnull, fd)
    supervise(s, target, path, lock_fd)
    return 0


def stop():
    st = read_state()
    if st:
        os.kill(st["pid"], signal.SIGINT)
    return 0


def pause():
    """Pause / resume: SIGUSR2 to the recorder, and the bookkeeping in STATE
    so the shell's clock stops with it."""
    st = read_state()
    if not st:
        return 0
    os.kill(st["pid"], signal.SIGUSR2)
    now = int(time.time() * 1000)
    if st.get("paused"):
        st["pausedTotal"] = st.get("pausedTotal", 0) + now - st.get("pausedAt", now)
        st["paused"], st["pausedAt"] = False, 0
    else:
        st["paused"], st["pausedAt"] = True, now
    write_state(st)
    return 0


def main():
    cmd = sys.argv[1] if len(sys.argv) > 1 else "toggle"
    if cmd == "stop":
        return stop()
    if cmd == "pause":
        return pause()
    if cmd == "start":
        return start(sys.argv[2:])
    if cmd == "toggle":
        return stop() if read_state() else start(sys.argv[2:])
    print(__doc__.split("\n\n")[1], file=sys.stderr)
    return 2


if __name__ == "__main__":
    sys.exit(main())
