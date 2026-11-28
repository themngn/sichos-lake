#!/usr/bin/env python3
# Hardware/OS facts for the Settings app's About page, as one JSON object.
# Everything is read from /proc, /sys and /etc where possible (no root, no
# network); the few external commands (lspci, hyprctl, quickshell) are
# optional and just leave their field empty when missing.
import json
import os
import platform
import shutil
import subprocess
import time


def read(path, default=""):
    try:
        with open(path) as f:
            return f.read().strip()
    except OSError:
        return default


def run(*cmd):
    try:
        return subprocess.run(cmd, capture_output=True, text=True, timeout=5).stdout.strip()
    except (OSError, subprocess.SubprocessError):
        return ""


def os_release():
    info = {}
    for line in read("/etc/os-release").splitlines():
        k, _, v = line.partition("=")
        info[k] = v.strip('"')
    return info.get("PRETTY_NAME") or info.get("NAME", "Linux")


def cpu():
    model = ""
    for line in read("/proc/cpuinfo").splitlines():
        if line.startswith("model name"):
            model = line.split(":", 1)[1].strip()
            break
    # "AMD Ryzen 7 7840HS w/ Radeon 780M Graphics" -> drop the iGPU tail
    model = model.split(" w/ ")[0]
    return {"model": model, "threads": os.cpu_count() or 0}


def gpus():
    out = []
    for line in run("lspci", "-mm").splitlines():
        # lspci -mm: slot "class" "vendor" "device" ...
        parts = [p for p in line.split('"') if p.strip()]
        if len(parts) >= 4 and ("VGA" in parts[1] or "3D" in parts[1] or "Display" in parts[1]):
            vendor = parts[2].replace("Advanced Micro Devices, Inc. [AMD/ATI]", "AMD") \
                .replace("NVIDIA Corporation", "NVIDIA").replace("Intel Corporation", "Intel")
            # Device names carry the marketing name in brackets: "Navi 32 [Radeon RX 7800 XT]"
            dev = parts[3]
            if "[" in dev and dev.endswith("]"):
                dev = dev[dev.rindex("[") + 1:-1]
            out.append(f"{vendor} {dev}")
    return out


def memory():
    for line in read("/proc/meminfo").splitlines():
        if line.startswith("MemTotal:"):
            return int(line.split()[1]) * 1024
    return 0


def disk():
    u = shutil.disk_usage("/")
    return {"total": u.total, "used": u.used}


def model():
    vendor = read("/sys/class/dmi/id/sys_vendor")
    name = read("/sys/class/dmi/id/product_name")
    # Desktop boards report placeholders here; fall back to the board name
    junk = {"", "System Product Name", "To Be Filled By O.E.M.", "Default string"}
    if name in junk:
        vendor = read("/sys/class/dmi/id/board_vendor")
        name = read("/sys/class/dmi/id/board_name")
    if name in junk:
        return ""
    # "UM3406HA_UM3406HA": some firmware repeats the SKU after an underscore
    head, _, tail = name.rpartition("_")
    if head and head.split()[-1] == tail:
        name = head
    # Skip the vendor when the name already carries the brand: "ASUSTeK
    # COMPUTER INC." + "ASUS Zenbook 14 ..." -> "ASUS Zenbook 14 ..."
    brand = vendor.split()[0][:4].lower() if vendor else ""
    return name if not brand or name.lower().startswith(brand) else f"{vendor} {name}"


def hyprland():
    try:
        return json.loads(run("hyprctl", "version", "-j") or "{}").get("tag", "")
    except ValueError:
        return ""


def quickshell():
    # "Quickshell 0.3.2 (revision ...)"
    v = run("quickshell", "--version").split()
    return v[1] if len(v) > 1 else ""


uptime = float(read("/proc/uptime", "0").split()[0])
print(json.dumps({
    "hostname": platform.node(),
    "model": model(),
    "os": os_release(),
    "kernel": platform.release(),
    "cpu": cpu(),
    "gpus": gpus(),
    "memory": memory(),
    "disk": disk(),
    "bootTime": int(time.time() - uptime),
    "hyprland": hyprland(),
    "quickshell": quickshell(),
}))
