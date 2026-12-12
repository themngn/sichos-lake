#!/usr/bin/env python3
"""Screen Recording (SUPER+SHIFT+R, keybindings.lua; the Control Center tile,
the launcher's Controls and the on-screen controls all call this too).

    screen-record.py toggle        start, or stop the running recording
    screen-record.py start [--output NAME | --region WxH+X+Y]
    screen-record.py stop
    screen-record.py pause         pause / resume

`start` without a target records the monitor under the pointer ("area":
"screen", the default); with "area": "ask" it asks with slurp -o -- a click
picks a whole monitor, a drag a region, Esc cancels.

Recorder: gpu-screen-recorder (lionheartp/Hyprland COPR): GPU encode (VAAPI),
desktop + mic mixed into one track by itself ("default_output|default_input";
wf-recorder takes one source). SIGINT finalizes a file (exit 0).

The red border and the controls pill (RecordingBorder.qml,
RecordingControls.qml) sit on the recorded screen and are not in the video:
- A monitor is recorded as its *workspace*, through the portal (-w portal):
  Hyprland 0.57's workspace capture (hyprland-workspace-image-capture-source,
  which xdg-desktop-portal-hyprland 1.5 uses for a "workspace" share, in its
  "everything" mode: windows plus bar and wallpaper) renders the scene afresh
  and skips every surface with the no_screen_share rule (Renderer.cpp's
  shouldRenderContent; window_rules.lua gives it to "sichos-recording").
  Checked live: a no_screen_share test layer was absent from the video, the
  content under it present. A *monitor* capture can't do this -- it copies
  the finished frame and paints such surfaces black (grim showed a black box)
  -- and KMS capture ignores the rule outright.
  No dialog: xdph asks our picker (screen-record-picker.py, hypr/xdph.conf),
  which answers REQUEST -- a one-shot file naming the workspace -- and hands
  any other app's request to the stock picker.
  A workspace capture follows its workspace, not the monitor, so each switch
  on the recorded monitor ends a segment and starts one for the new
  workspace (~0.3 s of video lost per switch); pause/resume does the same.
  At the end the segments are joined (ffmpeg concat, no re-encode).
  Not in the video: scratchpads (special workspaces aren't part of the
  workspace's render).
- A region stays on KMS capture (a portal region is a monitor capture, black
  boxes and all) and its border and pill go just outside it.
- If the portal path fails (old Hyprland/xdph, portal not restarted after
  xdph.conf changed), the monitor is recorded over KMS instead, and the pill
  goes to another monitor -- the old behaviour.

Who owns the recorder: a detached supervisor (this script, forked and
setsid), never the shell -- quickshell hot-reloads on every deploy, and a
recorder killed before its SIGINT finalize leaves an mp4 without a moov
atom. It writes STATE ($XDG_RUNTIME_DIR/sichos-recording.json: its own pid,
times, the recorded box, where the border and pill go) for the shell's
ScreenRecord singleton, and sends the "saved" notification (Open / Show in
folder) itself. `stop` and `pause` signal it (SIGINT / SIGUSR2).

Settings: ~/.config/quickshell/screen-recording.json (Settings > Apps >
Screen Recording writes it); read here so the keybinding honours them with
the shell down. Missing keys = DEFAULTS. `start`'s --audio/--mic/--format/
--codec/--encoder/--quality/--fps override them for one recording (the
SUPER+SHIFT+R bar, RecordingControls.qml, passes its choices that way).

Commands: toggle [start args] | start [--here | --choose | --output NAME |
--region WxH+X+Y] [overrides] | stop | pause | options (SUPER+SHIFT+R: stop
a running recording, else open the card on the pointer's monitor, else --
shell down -- record that monitor at once) | live [--cursor B] [--audio A]
[--mic M] (change a running portal recording: a new segment with them) |
without-ui CMD... (run CMD -- the Print screenshot tool -- with the pill,
frame and card hidden, so a screenshot doesn't get them as black boxes).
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
REQUEST = os.path.join(RUNTIME, "sichos-recording-share.json")  # screen-record-picker.py reads it
LIVE = os.path.join(RUNTIME, "sichos-recording-live.json")  # `live` -> the supervisor (SIGUSR1)
# What a running portal recording takes in its next segment. Quality and
# bitrate too: a joined file (concat -c copy) keeps the first segment's
# header, and H.264/HEVC's differs per bitrate and preset (HEVC's level
# even moved 150 -> 153), but gsr repeats SPS/PPS(/VPS) at every keyframe,
# so decoders switch at the join -- checked on full-screen noise with
# cbr 8000 -> 40000 -> very_high -> 8000: no errors in ffmpeg (software and
# VAAPI) or mpv, every frame there, the rate per second following each part.
# AV1's header didn't change across presets.
LIVE_KEYS = ("cursor", "audio", "mic", "quality", "bitrate")
SETTINGS = os.path.expanduser("~/.config/quickshell/screen-recording.json")

DEFAULTS = {"area": "screen", "audio": "desktop", "format": "mp4", "quality": "very_high",
            "fps": 60, "cursor": True, "folder": "", "codec": "", "encoder": "gpu", "mic": "",
            "bitrate": 12000}
# Container -> (video codec, audio codec). MP4 stays H.264 + AAC so it plays
# and uploads anywhere (gsr's own default audio for mp4 is Opus, which phones
# and some players won't take); MKV/WebM trade that for smaller files.
FORMATS = {"mp4": ("h264", "aac"), "mkv": ("hevc", "opus"), "webm": ("av1", "opus")}
CODECS = ("h264", "hevc", "av1")
AUDIO = {"desktop": "default_output", "mic": "default_input",
         "both": "default_output|default_input", "none": None}
OVERRIDES = ("audio", "mic", "format", "codec", "encoder", "quality", "bitrate", "fps", "cursor", "folder")


def normalized(s):
    """Settings gsr will actually take, checked live with gsr 6.2 on the 780M:
    the CPU encoder is H.264 only (--info lists just h264_software; -encoder
    cpu -k hevc exits 1), and WebM takes no H.264/HEVC (exits 1). The card
    and Settings keep to these too; this is for hand-edited JSON. A custom
    (constant) bitrate isn't AV1, below."""
    s = dict(s)
    if isinstance(s.get("cursor"), str):
        s["cursor"] = s["cursor"].lower() not in ("false", "no", "0", "")
    try:
        s["bitrate"] = max(500, min(200000, int(s.get("bitrate") or 12000)))
    except ValueError:
        s["bitrate"] = 12000
    if s.get("format") not in FORMATS:
        s["format"] = "mp4"
    if s.get("codec") not in CODECS:
        s["codec"] = FORMATS[s["format"]][0]
    # AV1 doesn't keep to a set bitrate here (VAAPI on the 780M: cbr 4000
    # and 16000 both gave ~2 Mbit/s, 40000 aborted gsr, no moov).
    if s.get("quality") == "custom" and s["codec"] == "av1":
        s["quality"] = "very_high"
    if s.get("encoder") == "cpu":
        s["codec"] = "h264"
    else:
        s["encoder"] = "gpu"
    if s["format"] == "webm" and s["codec"] != "av1":
        s["format"] = "mp4"
    return s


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
                     "focused": m.get("focused", False),
                     "workspace": (m.get("activeWorkspace") or {}).get("name")})
    return mons


def pick_target(s):
    """("monitor", name) or ("region", "WxH+X+Y"), None when cancelled."""
    mons = monitors()
    if s.get("area") != "ask":
        m = under_pointer(mons) or next((m for m in mons if m["focused"]), mons[0] if mons else None)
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


def under_pointer(mons):
    try:
        cx, cy = (int(float(v)) for v in subprocess.run(["hyprctl", "cursorpos"], capture_output=True,
                                                          text=True).stdout.replace(",", " ").split())
    except ValueError:
        return None
    return next((m for m in mons if m["x"] <= cx < m["x"] + m["w"] and m["y"] <= cy < m["y"] + m["h"]), None)


# The controls pill (RecordingControls.qml uses the same size, so a planned
# spot is never too small) and its gap from the recorded box / bar.
PILL_W, PILL_H, GAP, BAR_CLEAR = 540, 44, 16, 40  # RecordingControls.qml's size
BORDER = 3  # RecordingBorder.qml's line width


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


def place_controls(rect, mons, outside=True):
    """{monitor, x, y} (x/y relative to that monitor) for the pill, or None.
    outside=False (workspace capture, which leaves the pill out of the
    video): top centre of the recorded monitor itself. Otherwise somewhere
    the recording can't see: just outside a region on its own monitor
    (below, above, right, left), else another monitor (the focused one, else
    the pointer's), else nowhere."""
    if not rect:
        return None
    rx, ry, rw, rh = rect
    home = next((m for m in mons if m["x"] <= rx + rw // 2 < m["x"] + m["w"]
                 and m["y"] <= ry + rh // 2 < m["y"] + m["h"]), None)
    if not outside:
        return {"monitor": home["name"], "x": (home["w"] - PILL_W) // 2, "y": BAR_CLEAR} if home else None
    if home:
        mx, my, mw, mh = home["x"], home["y"], home["w"], home["h"]
        top = my + BAR_CLEAR  # not over the bar
        # Clear of the border too.
        gap = GAP + BORDER
        cxs = min(max(rx + (rw - PILL_W) // 2, mx + GAP), mx + mw - PILL_W - GAP)
        cys = min(max(ry + (rh - PILL_H) // 2, top), my + mh - PILL_H - GAP)
        spots = [(cxs, ry + rh + gap), (cxs, ry - gap - PILL_H), (rx + rw + gap, cys), (rx - gap - PILL_W, cys)]
        for x, y in spots:
            box = (x, y, PILL_W, PILL_H)
            if (x >= mx and y >= top and x + PILL_W <= mx + mw and y + PILL_H <= my + mh
                    and not intersects(box, rect)):
                return {"monitor": home["name"], "x": x - mx, "y": y - my}
    free = [m for m in mons if not intersects(rect, (m["x"], m["y"], m["w"], m["h"]))]
    if not free:
        return None
    p = under_pointer(mons)
    m = (next((m for m in free if m["focused"]), None) or next((m for m in free if p and m["name"] == p["name"]), None)
         or free[0])
    return {"monitor": m["name"], "x": (m["w"] - PILL_W) // 2, "y": BAR_CLEAR}


def place_border(rect, mons, inside):
    """{monitor, x, y, w, h}: the border's outer box, relative to its monitor.
    inside (workspace capture): the monitor's own edges -- out of the video
    anyway. Otherwise around the region, outside it so KMS doesn't record it,
    clipped to the region's monitor."""
    if not rect:
        return None
    rx, ry, rw, rh = rect
    m = next((m for m in mons if m["x"] <= rx + rw // 2 < m["x"] + m["w"]
              and m["y"] <= ry + rh // 2 < m["y"] + m["h"]), None)
    if not m:
        return None
    if inside:
        return {"monitor": m["name"], "x": 0, "y": 0, "w": m["w"], "h": m["h"]}
    x0, y0 = max(rx - BORDER, m["x"]), max(ry - BORDER, m["y"])
    x1, y1 = min(rx + rw + BORDER, m["x"] + m["w"]), min(ry + rh + BORDER, m["y"] + m["h"])
    return {"monitor": m["name"], "x": x0 - m["x"], "y": y0 - m["y"], "w": x1 - x0, "h": y1 - y0}


def recorder_cmd(s, target, path):
    s = normalized(s)
    vcodec, acodec = s["codec"], FORMATS[s["format"]][1]
    cmd = ["gpu-screen-recorder"]
    if target[0] == "portal":
        # No restore token: the picker answers every time, and a token
        # would pin the first workspace.
        cmd += ["-w", "portal", "-restore-portal-session", "no"]
    elif target[0] == "monitor":
        cmd += ["-w", target[1]]
    else:
        cmd += ["-w", "region", "-region", target[1]]
    cmd += ["-c", s["format"], "-k", vcodec, "-ac", acodec, "-encoder", s["encoder"],
            "-f", str(int(s.get("fps") or 60)),
            # The presets are constant quality (gsr's default QP mode, VFR):
            # their bitrate follows the content -- measured on a near-static
            # 1920x1200 desktop, "medium" came out at 3.4 Mbit/s and
            # "very_high" at 0.6, so no number can be promised for them.
            # "custom" is constant bitrate, kbps: -bm cbr -q 8000 measured
            # 7.5 Mbit/s over 3.8 s (start-up included), 20000 -> 18.7.
            *(["-bm", "cbr", "-q", str(s["bitrate"])] if s.get("quality") == "custom"
              else ["-q", str(s.get("quality") or "very_high")]),
            "-cursor", "yes" if s.get("cursor", True) else "no", "-o", path]
    audio = AUDIO.get(s.get("audio"), None)
    # A chosen mic by its gsr device name (--list-audio-devices), in place
    # of default_input.
    if audio and s.get("mic"):
        audio = audio.replace("default_input", s["mic"])
    if audio:
        cmd += ["-a", audio]
    return cmd


def human_size(n):
    for unit in ("B", "KB", "MB", "GB"):
        if n < 1024 or unit == "GB":
            return f"{n:.0f} {unit}" if unit in ("B", "KB") else f"{n:.1f} {unit}"
        n /= 1024


class Segment:
    """One gpu-screen-recorder run, its log alongside."""

    def __init__(self, cmd, path):
        self.path = path
        self.log = open(path + ".log", "w")
        self.proc = subprocess.Popen(cmd, stdout=self.log, stderr=subprocess.STDOUT, stdin=subprocess.DEVNULL)

    def streaming(self, timeout):
        """Portal: wait until PipeWire streams (or the recorder gives up)."""
        end = time.time() + timeout
        while time.time() < end:
            if self.proc.poll() is not None:
                return False
            try:
                if '"streaming"' in open(self.path + ".log").read():
                    return True
            except OSError:
                pass
            time.sleep(0.05)
        return False

    def finish(self):
        if self.proc.poll() is None:
            self.proc.send_signal(signal.SIGINT)
        try:
            rc = self.proc.wait(timeout=30)
        except subprocess.TimeoutExpired:
            self.proc.kill()
            rc = self.proc.wait()
        self.log.close()
        return rc


def hypr_events():
    """Hyprland's event socket, non-blocking, or None."""
    import socket
    sig = os.environ.get("HYPRLAND_INSTANCE_SIGNATURE")
    if not sig:
        return None
    sk = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
    try:
        sk.connect(os.path.join(RUNTIME, "hypr", sig, ".socket2.sock"))
    except OSError:
        return None
    sk.setblocking(False)
    return sk


def active_workspace(name):
    return next((m["workspace"] for m in monitors() if m["name"] == name), None)


def request_share(workspace):
    tmp = REQUEST + ".tmp"
    with open(tmp, "w") as f:
        json.dump({"workspace": workspace, "at": time.time()}, f)
    os.replace(tmp, REQUEST)


def drop_request():
    try:
        os.unlink(REQUEST)
    except OSError:
        pass


def supervise(s, target, path, lock_fd):
    """Runs in the detached child: record, then tell the user."""
    import select
    flags = {"stop": False, "pause": False}
    signal.signal(signal.SIGINT, lambda *_: flags.update(stop=True))
    signal.signal(signal.SIGTERM, lambda *_: flags.update(stop=True))
    signal.signal(signal.SIGUSR2, lambda *_: flags.update(pause=True))
    flags["live"] = False
    signal.signal(signal.SIGUSR1, lambda *_: flags.update(live=True))

    mons = monitors()
    rect = rect_of(target, mons)
    parts = os.path.join(os.path.dirname(path), "." + os.path.basename(path) + ".partial")
    os.makedirs(parts, exist_ok=True)
    ext = os.path.splitext(path)[1]
    segments = []
    workspace = None

    def start_portal():
        """A segment of the recorded monitor's current workspace, or None."""
        nonlocal workspace
        workspace = active_workspace(target[1])
        if not workspace:
            return None
        request_share(workspace)
        out = os.path.join(parts, f"{len(segments):03d}{ext}")
        seg = Segment(recorder_cmd(s, ("portal", ""), out), out)
        ok = seg.streaming(8)
        drop_request()
        if not ok:
            seg.finish()
            return None
        segments.append(seg)
        return seg

    capture = "portal" if target[0] == "monitor" else "kms"
    seg = start_portal() if capture == "portal" else None
    if capture == "portal" and seg is None:
        capture = "kms"  # portal unavailable: the old KMS monitor capture
        for f in os.listdir(parts):
            os.unlink(os.path.join(parts, f))
    if capture == "kms":
        seg = Segment(recorder_cmd(s, target, os.path.join(parts, "000" + ext)), os.path.join(parts, "000" + ext))
        segments.append(seg)

    started = time.time()
    portal = capture == "portal"
    state = {"pid": os.getpid(), "started": int(started * 1000), "file": path,
             "target": target[1], "kind": target[0], "capture": capture, "audio": s.get("audio"), "mic": s.get("mic") or "", "parts": parts,
             "cursor": bool(s.get("cursor", True)),
             # What this recording is encoding with, for the pill's summary
             # line (codec · encoder · fps · quality), after normalized().
             "codec": normalized(s)["codec"], "encoder": normalized(s)["encoder"],
             "fps": int(s.get("fps") or 60), "quality": s.get("quality"), "bitrate": normalized(s)["bitrate"],
             "rect": list(rect) if rect else None,
             # The pill and border stay on the recorded screen only where the
             # capture leaves them out (portal); else outside the recorded box.
             "controls": place_controls(rect, mons, outside=not portal),
             "border": place_border(rect, mons, inside=True) if portal
                       else place_border(rect, mons, inside=False) if target[0] == "region" else None,
             "paused": False, "pausedAt": 0, "pausedTotal": 0}
    write_state(state)
    os.close(lock_fd)  # selection's over and STATE says we're recording

    events = hypr_events() if portal else None
    buf = b""
    try:
        while not flags["stop"]:
            if flags["pause"]:
                flags["pause"] = False
                now = int(time.time() * 1000)
                if state["paused"]:
                    state["pausedTotal"] += now - state["pausedAt"]
                    state["paused"], state["pausedAt"] = False, 0
                    if portal:
                        seg = start_portal()
                    else:
                        seg.proc.send_signal(signal.SIGUSR2)
                else:
                    state["paused"], state["pausedAt"] = True, now
                    if portal:
                        seg.finish()
                        seg = None
                    else:
                        seg.proc.send_signal(signal.SIGUSR2)
                write_state(state)
            if flags["live"]:
                # The pill's live rows (pointer, audio source, mic): a new
                # portal segment with them, as a workspace switch does. Not
                # between no audio and some -- the parts would have
                # different streams and wouldn't join -- and not over KMS
                # (one recorder for the whole file).
                flags["live"] = False
                try:
                    with open(LIVE) as f:
                        req = json.load(f)
                    os.unlink(LIVE)
                except (OSError, ValueError):
                    req = {}
                new = dict(s)
                new.update({k: req[k] for k in LIVE_KEYS if k in req})
                new = normalized(new)
                if (new.get("audio") == "none") != (s.get("audio") == "none"):
                    new["audio"], new["mic"] = s.get("audio"), s.get("mic")
                if portal and any(new.get(k) != s.get(k) for k in LIVE_KEYS):
                    s = new
                    state.update(audio=s.get("audio"), mic=s.get("mic") or "", cursor=bool(s.get("cursor", True)),
                                 quality=s.get("quality"), bitrate=s["bitrate"])
                    write_state(state)
                    if seg is not None and not state["paused"]:
                        seg.finish()
                        seg = start_portal()
            if seg is not None and seg.proc.poll() is not None:
                if not portal:
                    break  # the KMS recorder ended (or died): done
                seg = None
            # Portal: a workspace switch on the recorded monitor (or a
            # segment that died) -> next segment for what it shows now.
            changed = False
            if events is not None:
                r, _, _ = select.select([events], [], [], 0.5)
                if r:
                    try:
                        data = events.recv(65536)
                    except BlockingIOError:
                        data = b""
                    if not data:
                        events = None
                    buf += data
                    *lines, buf = buf.split(b"\n")
                    changed = any(l.split(b">>")[0] in (b"workspacev2", b"focusedmonv2", b"moveworkspacev2",
                                                         b"monitorremovedv2", b"monitoraddedv2", b"renameworkspace")
                                  for l in lines)
            else:
                time.sleep(0.5)
            if portal and not state["paused"] and not flags["stop"]:
                if seg is None or (changed and active_workspace(target[1]) != workspace):
                    if seg is not None:
                        seg.finish()
                    seg = start_portal()
                    if seg is None and active_workspace(target[1]) is None:
                        break  # the monitor's gone
    finally:
        if seg is not None:
            seg.finish()
        drop_request()
        try:
            os.unlink(STATE)
        except OSError:
            pass

    done = [x.path for x in segments if os.path.exists(x.path) and os.path.getsize(x.path) > 0]
    err = ""
    if len(done) == 1:
        os.replace(done[0], path)
    elif done:
        lst = os.path.join(parts, "list.txt")
        with open(lst, "w") as f:
            f.writelines(f"file '{d}'\n" for d in done)
        r = subprocess.run(["ffmpeg", "-v", "error", "-y", "-f", "concat", "-safe", "0", "-i", lst,
                            "-c", "copy", path], capture_output=True, text=True)
        if r.returncode != 0:
            err = f"Joining {len(done)} parts failed; they're kept in {parts}: " + r.stderr.strip()[-120:]
    if not err:
        for f in os.listdir(parts):
            os.unlink(os.path.join(parts, f))
        os.rmdir(parts)

    size = os.path.getsize(path) if os.path.exists(path) else 0
    if err or size == 0:
        last = []
        for x in segments:
            try:
                last += [l for l in open(x.path + ".log").read().splitlines() if "error" in l.lower()]
            except OSError:
                pass
        notify("Recording failed", (err or (last[-1] if last else "gpu-screen-recorder recorded nothing"))[:200],
               icon="dialog-error")
        return
    try:
        secs = int(float(subprocess.run(["ffprobe", "-v", "error", "-show_entries", "format=duration",
                                         "-of", "csv=p=0", path], capture_output=True, text=True).stdout))
    except ValueError:
        secs = 0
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
    for key in OVERRIDES:
        flag = "--" + key
        if flag in argv and argv.index(flag) + 1 < len(argv):
            s[key] = argv[argv.index(flag) + 1]
    s = normalized(s)
    if "--output" in argv:
        target = ("monitor", argv[argv.index("--output") + 1])
    elif "--region" in argv:
        target = ("region", argv[argv.index("--region") + 1])
    else:
        # --here: the pointer's monitor whatever Settings' area says
        # (SUPER+R); --choose: slurp (the card's "Choose").
        if "--here" in argv:
            s["area"] = "screen"
        elif "--choose" in argv:
            s["area"] = "ask"
        target = pick_target(s)
    if not target:
        return 0
    out_dir = folder(s)
    os.makedirs(out_dir, exist_ok=True)
    ext = s["format"]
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
    """Pause / resume: the supervisor ends the segment (portal) or forwards
    SIGUSR2 (KMS), and keeps the pause bookkeeping in STATE for the clock."""
    st = read_state()
    if st:
        os.kill(st["pid"], signal.SIGUSR2)
    return 0


def live(argv):
    st = read_state()
    if not st:
        return 0
    req = {}
    for key in LIVE_KEYS:
        flag = "--" + key
        if flag in argv and argv.index(flag) + 1 < len(argv):
            req[key] = argv[argv.index(flag) + 1]
    tmp = LIVE + ".tmp"
    with open(tmp, "w") as f:
        json.dump(req, f)
    os.replace(tmp, LIVE)
    os.kill(st["pid"], signal.SIGUSR1)
    return 0


def without_ui(cmd):
    """Run CMD with Screen Recording's bar and frame hidden.
    They're no_screen_share (kept out of the video), and a screencopy --
    grim, HyprQuickFrame's live view -- paints such a surface as a black
    box; Hyprland has no rule for "hide from the recording, show to
    screenshots" (workspace capture skips them, screencopy blacks them
    out, both from the same flag). So the Print keys come through here."""
    if not cmd:
        return 2
    # The idle bar (SUPER+SHIFT+R) is no_screen_share too, so ask the shell
    # rather than only checking for a recording; it answers whether
    # anything was showing.
    r = subprocess.run(["quickshell", "ipc", "call", "screenrecord", "hideUi"], capture_output=True, text=True)
    if r.stdout.strip() != "true":
        if r.returncode == 0:
            subprocess.run(["quickshell", "ipc", "call", "screenrecord", "showUi"], capture_output=True)
        os.execvp(cmd[0], cmd)
    time.sleep(0.1)  # a frame or two for the layers to unmap before the tool's first screencopy
    try:
        return subprocess.run(cmd).returncode
    finally:
        subprocess.run(["quickshell", "ipc", "call", "screenrecord", "showUi"], capture_output=True)


def options():
    """SUPER+SHIFT+R: the recording bar, idle with its settings, on the
    pointer's monitor. A running recording stops instead; with the shell
    down (the IPC call fails) it records that monitor at once."""
    if read_state():
        return stop()
    m = under_pointer(monitors())
    name = m["name"] if m else ""
    r = subprocess.run(["quickshell", "ipc", "call", "recordoptions", "open", name],
                       capture_output=True, text=True)
    if r.returncode != 0:
        return start(["--here"])
    return 0


def main():
    cmd = sys.argv[1] if len(sys.argv) > 1 else "toggle"
    if cmd == "options":
        return options()
    if cmd == "live":
        return live(sys.argv[2:])
    if cmd == "without-ui":
        return without_ui(sys.argv[2:])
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
