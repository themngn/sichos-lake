#!/usr/bin/env python3
"""Game Focus's "Use screen brightness" mode: dims the screens without the
game by lowering their own brightness instead of drawing a black overlay
(GameFocus.qml, IdleDimOverlay.qml).

Subcommands:
  probe         One JSON line {"<output>": "<control>", ...}: "backlight"
                for the laptop panel when /sys/class/backlight has a node,
                else the DDC/CI bus number (as a string) from
                ddc-brightness.py's `list`. Outputs missing from the map have
                no brightness control and keep the overlay. Slow (seconds --
                `ddcutil detect`), so GameFocus runs it once per monitor
                change, never per focus change.
  apply AMOUNT [OUTPUT=CONTROL ...]
                Makes the listed outputs dimmed and every other one this
                script dimmed earlier restored. Idempotent and reconciling,
                so GameFocus can just send the state it wants (an empty list
                = restore everything, which it does on startup too). AMOUNT
                is GameFocus.dimAmount (0..1): the dimmed level is the
                saved original * (1 - AMOUNT), as far down as the screen
                goes; GameFocus's overlay makes up whatever is left.
  set-user AMOUNT OUTPUT=CONTROL FRACTION
                The user picked FRACTION (0..1) for OUTPUT's brightness. If
                it's dimmed right now, that becomes its saved original and
                the real value is that * (1 - AMOUNT) -- so the UI keeps
                showing what the user chose while the screen stays dimmed.
                Otherwise it's just written.
  step AMOUNT OUTPUT=CONTROL PERCENT
                Same, as a relative step of the original (brightness keys).

apply/set-user/step print the state (output -> {control, original, max,
set}) as one JSON line after every change, so GameFocus can show originals
and size the overlay while a slow DDC write is still going.

Originals live in $XDG_STATE_HOME/sichos/game-focus-brightness.json, not in
QML, so a quickshell reload or crash mid-game doesn't leave a monitor stuck
dark: the next apply (GameFocus sends one on load) puts it back. Each entry
also records the value we set; if the screen no longer reads that on restore,
the user changed it themselves (brightness keys, the Control Center slider)
and their value wins.

GameFocus sizes the overlay share from these values, modelling a DDC
monitor's 0 as still giving off some light (it's its backlight's minimum, not
black) -- see GameFocus.overlayFor.
"""
import json
import os
import re
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
STATE_DIR = os.path.join(os.environ.get("XDG_STATE_HOME") or os.path.expanduser("~/.local/state"), "sichos")
STATE = os.path.join(STATE_DIR, "game-focus-brightness.json")
LAPTOP_PANEL_RE = re.compile(r"^(eDP|LVDS|DSI)")
VCP_RE = re.compile(r"VCP 10 C (\d+) (\d+)")


def backlight_device():
    try:
        names = sorted(os.listdir("/sys/class/backlight"))
    except OSError:
        return None
    # First entry, same as Displays.qml -- hybrid-GPU laptops expose the
    # one panel through two nodes.
    return names[0] if names else None


def read_int(path):
    try:
        with open(path) as f:
            return int(f.read().strip())
    except (OSError, ValueError):
        return None


def get(control):
    """(current, max) or None."""
    if control == "backlight":
        dev = backlight_device()
        if not dev:
            return None
        cur = read_int(f"/sys/class/backlight/{dev}/brightness")
        mx = read_int(f"/sys/class/backlight/{dev}/max_brightness")
        return (cur, mx) if cur is not None and mx else None
    try:
        out = subprocess.run(["ddcutil", "getvcp", "10", "--brief", "-b", control],
                             capture_output=True, text=True, timeout=10).stdout
    except (OSError, subprocess.TimeoutExpired):
        return None
    m = VCP_RE.search(out)
    return (int(m.group(1)), int(m.group(2))) if m else None


def set_value(control, value):
    if control == "backlight":
        # brightnessctl goes through logind, sysfs itself is root-only.
        subprocess.run(["brightnessctl", "-q", "-c", "backlight", "set", str(value)],
                       capture_output=True, timeout=5)
    else:
        subprocess.run(["ddcutil", "setvcp", "10", str(value), "-b", control],
                       capture_output=True, timeout=10)


def load_state():
    try:
        with open(STATE) as f:
            data = json.load(f)
        return data if isinstance(data, dict) else {}
    except (OSError, ValueError):
        return {}


def emit(state):
    print(json.dumps(state), flush=True)


def save_state(state):
    emit(state)
    os.makedirs(STATE_DIR, exist_ok=True)
    if not state:
        try:
            os.remove(STATE)
        except FileNotFoundError:
            pass
        return
    tmp = STATE + ".tmp"
    with open(tmp, "w") as f:
        json.dump(state, f)
    os.replace(tmp, STATE)


def probe():
    result = {}
    try:
        mons = json.loads(subprocess.run(["hyprctl", "monitors", "-j"],
                                         capture_output=True, text=True, timeout=5).stdout)
    except (OSError, ValueError, subprocess.TimeoutExpired):
        mons = []
    if backlight_device():
        for m in mons:
            if LAPTOP_PANEL_RE.match(m.get("name", "")):
                result[m["name"]] = "backlight"
    try:
        ddc = json.loads(subprocess.run([sys.executable, os.path.join(HERE, "ddc-brightness.py"), "list"],
                                        capture_output=True, text=True, timeout=60).stdout)
    except (OSError, ValueError, subprocess.TimeoutExpired):
        ddc = []
    for d in ddc:
        if d.get("max", 0) > 0:
            result[d["output"]] = str(d["bus"])
    print(json.dumps(result))


def floor_for(control, mx):
    # 0 turns the amdgpu panel fully off, which reads as a dead screen (same
    # 1% floor as Displays.setBrightness).
    return max(1, round(mx * 0.01)) if control == "backlight" else 0


def dimmed_value(entry, amount):
    return max(round(entry["original"] * (1 - amount)), floor_for(entry["control"], entry["max"]))


def apply(amount, wanted):
    state = load_state()
    emit(state)

    # Restore whatever is dimmed but no longer wanted (or wanted through a
    # different control -- a re-plugged monitor on a new bus).
    for name in list(state):
        entry = state[name]
        if wanted.get(name) == entry["control"]:
            continue
        now = get(entry["control"])
        if now is None or now[0] == entry["set"]:
            set_value(entry["control"], entry["original"])
        del state[name]
        save_state(state)

    for name, control in wanted.items():
        entry = state.get(name)
        if entry is None:
            now = get(control)
            if now is None:
                continue
            entry = {"control": control, "original": now[0], "max": now[1], "set": None}
        target = dimmed_value(entry, amount)
        if target != entry["set"]:
            # Announce before the (slow, for DDC) write, so GameFocus shrinks
            # the overlay as the screen goes down rather than after; the file
            # only records it once it's written (a crash in between must not
            # make the restore think the user changed it).
            entry["set"] = target
            state[name] = entry
            emit(state)
            set_value(control, target)
        state[name] = entry
        save_state(state)


def set_user(amount, name, control, fraction=None, step=None):
    state = load_state()
    entry = state.get(name)
    if entry is not None and entry["control"] != control:
        entry = None
    if entry is None:
        now = get(control)
        if now is None:
            return
        cur, mx = now
        value = round(fraction * mx) if fraction is not None else cur + round(step / 100 * mx)
        value = max(floor_for(control, mx), min(mx, value))
        if value != cur:
            set_value(control, value)
        emit(state)
        return
    mx = entry["max"]
    value = round(fraction * mx) if fraction is not None else entry["original"] + round(step / 100 * mx)
    entry["original"] = max(floor_for(control, mx), min(mx, value))
    target = dimmed_value(entry, amount)
    if target != entry["set"]:
        set_value(control, target)
        entry["set"] = target
    state[name] = entry
    save_state(state)


def main():
    if len(sys.argv) == 2 and sys.argv[1] == "probe":
        probe()
    elif len(sys.argv) >= 3 and sys.argv[1] == "apply":
        amount = max(0.0, min(1.0, float(sys.argv[2])))
        wanted = dict(a.split("=", 1) for a in sys.argv[3:] if "=" in a)
        apply(amount, wanted)
    elif len(sys.argv) == 5 and sys.argv[1] in ("set-user", "step") and "=" in sys.argv[3]:
        amount = max(0.0, min(1.0, float(sys.argv[2])))
        name, control = sys.argv[3].split("=", 1)
        if sys.argv[1] == "set-user":
            set_user(amount, name, control, fraction=max(0.0, min(1.0, float(sys.argv[4]))))
        else:
            set_user(amount, name, control, step=float(sys.argv[4]))
    else:
        print("usage: game-focus-brightness.py probe | apply AMOUNT [OUTPUT=CONTROL ...] | set-user AMOUNT OUTPUT=CONTROL FRACTION | step AMOUNT OUTPUT=CONTROL PERCENT", file=sys.stderr)
        sys.exit(1)


if __name__ == "__main__":
    main()
