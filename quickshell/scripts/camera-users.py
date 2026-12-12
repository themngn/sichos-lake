#!/usr/bin/env python3
"""Which processes have a camera open right now, for the bar's privacy
indicator (PrivacyState.qml). Long-running: prints one JSON line
{"holders": [{"pid", "comm", "exe", "device", "card"}]} at start and again
every time that list changes.

Event-driven, not polled: inotify on each /dev/videoN fires IN_OPEN and
IN_CLOSE whenever anything opens or closes the device node (checked live
with inotifywait while ffmpeg opened /dev/video1), and on /dev itself for
cameras plugged in or removed. Only then is /proc/*/fd scanned (~0.1s here),
debounced so a burst of opens (WirePlumber probes every node of a camera
when one appears) costs one scan.

Apps that read the camera through PipeWire (a portal camera, Firefox) show
up as holder "pipewire" -- PrivacyState names the real app from the
PipeWire stream instead. Loopback devices (v4l2loopback: OBS Virtual
Camera, under /sys/devices/virtual) aren't cameras and are never watched:
reading one films nothing, and OBS feeding it keeps it open all session.
"""
import ctypes
import json
import os
import select
import struct
import sys

IN_OPEN = 0x020
IN_CLOSE_WRITE = 0x008
IN_CLOSE_NOWRITE = 0x010
IN_CREATE = 0x100
IN_DELETE = 0x200
IN_IGNORED = 0x8000

libc = ctypes.CDLL("libc.so.6", use_errno=True)
fd = libc.inotify_init1(os.O_NONBLOCK | os.O_CLOEXEC)
if fd < 0:
    sys.exit("inotify_init1 failed")

watches = {}  # wd -> path


def real_cameras():
    out = {}
    try:
        names = os.listdir("/sys/class/video4linux")
    except OSError:
        return out
    for n in names:
        if not n.startswith("video"):
            continue
        dev = os.path.realpath(f"/sys/class/video4linux/{n}/device")
        if "/virtual/" in dev:
            continue
        try:
            with open(f"/sys/class/video4linux/{n}/name") as f:
                card = f.read().strip()
        except OSError:
            card = n
        out["/dev/" + n] = card
    return out


cameras = {}


def rewatch():
    global cameras
    cameras = real_cameras()
    have = set(watches.values())
    for path in cameras:
        if path in have:
            continue
        wd = libc.inotify_add_watch(fd, path.encode(), IN_OPEN | IN_CLOSE_WRITE | IN_CLOSE_NOWRITE)
        if wd >= 0:
            watches[wd] = path


def scan():
    me = os.getpid()
    holders = []
    for pid in os.listdir("/proc"):
        if not pid.isdigit() or int(pid) == me:
            continue
        base = f"/proc/{pid}"
        try:
            fds = os.listdir(base + "/fd")
        except OSError:
            continue  # another user's process, or gone
        devs = set()
        for f in fds:
            try:
                target = os.readlink(f"{base}/fd/{f}")
            except OSError:
                continue
            if target in cameras:
                devs.add(target)
        if not devs:
            continue
        try:
            with open(base + "/comm") as f:
                comm = f.read().strip()
        except OSError:
            comm = ""
        try:
            exe = os.path.basename(os.readlink(base + "/exe"))
        except OSError:
            exe = ""
        for d in sorted(devs):
            holders.append({"pid": int(pid), "comm": comm, "exe": exe, "device": d, "card": cameras[d]})
    return holders


dev_wd = libc.inotify_add_watch(fd, b"/dev", IN_CREATE | IN_DELETE)
rewatch()

last = None


def emit():
    global last
    holders = scan()
    if holders != last:
        last = holders
        print(json.dumps({"holders": holders}), flush=True)


emit()
pending = False
while True:
    # After an event, wait for the burst to settle (300ms of quiet), then scan.
    r, _, _ = select.select([fd], [], [], 0.3 if pending else None)
    if not r:
        pending = False
        emit()
        continue
    try:
        buf = os.read(fd, 65536)
    except BlockingIOError:
        continue
    i = 0
    replug = False
    while i < len(buf):
        wd, mask, _cookie, length = struct.unpack_from("iIII", buf, i)
        name = buf[i + 16:i + 16 + length].rstrip(b"\0").decode(errors="replace")
        i += 16 + length
        if wd == dev_wd:
            if name.startswith("video"):
                replug = True
            continue
        if mask & IN_IGNORED:  # the device node went away
            watches.pop(wd, None)
            continue
        pending = True
    if replug:
        rewatch()
        pending = True
