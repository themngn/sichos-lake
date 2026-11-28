#!/usr/bin/env python3
"""XDG autostart entries for Settings > Apps > Startup Apps.

  xdg-autostart.py list            JSON: [{id, name, icon, comment, enabled, user}]
  xdg-autostart.py set <id> on|off

What starts at login besides SichOS's own autostart.lua: every
/etc/xdg/autostart/*.desktop (packages drop these) and ~/.config/autostart.
systemd-xdg-autostart-generator runs them once graphical-session.target is
up (the uwsm session -- see CLAUDE.md), and skips an entry whose user copy
says Hidden=true, which is how "off" is stored: a copy of the system entry
in ~/.config/autostart with Hidden=true, removed again to turn it back on.
A user-only entry is switched by Hidden= in place. Entries limited to other
desktops (OnlyShowIn without Hyprland, NotShowIn with it) aren't listed --
they never start here anyway.
"""
import configparser
import json
import os
import sys

SYSTEM = "/etc/xdg/autostart"
USER = os.path.expanduser("~/.config/autostart")
DESKTOP = "Hyprland"
# User entries SichOS deploys itself (autostart-overrides/ in the repo, via
# update.sh): left out, or switching one would read as a local edit there
MANAGED = {"nm-applet.desktop"}


def read(path):
    cp = configparser.RawConfigParser(interpolation=None, strict=False)
    cp.optionxform = str
    try:
        cp.read(path, encoding="utf-8")
        return dict(cp["Desktop Entry"])
    except (configparser.Error, KeyError, UnicodeDecodeError):
        return None


def applies(e):
    only = [d for d in e.get("OnlyShowIn", "").split(";") if d]
    nots = [d for d in e.get("NotShowIn", "").split(";") if d]
    if only and DESKTOP not in only:
        return False
    if DESKTOP in nots:
        return False
    return True


def entries():
    out = {}
    for base, user in ((SYSTEM, False), (USER, True)):
        if not os.path.isdir(base):
            continue
        for f in sorted(os.listdir(base)):
            if not f.endswith(".desktop") or f in MANAGED:
                continue
            e = read(os.path.join(base, f))
            if e is None:
                continue
            prev = out.get(f)
            if user and prev:
                # A user copy overrides the system one (only Hidden matters here)
                prev["enabled"] = e.get("Hidden", "false").lower() != "true"
                prev["overridden"] = True
                continue
            if not applies(e):
                continue
            out[f] = {
                "id": f,
                "name": e.get("Name", f[:-8]),
                "icon": e.get("Icon", ""),
                "comment": e.get("Comment", ""),
                "enabled": e.get("Hidden", "false").lower() != "true"
                and e.get("X-GNOME-Autostart-enabled", "true").lower() != "false",
                "user": user,
            }
    return sorted(out.values(), key=lambda x: x["name"].lower())


def set_enabled(fid, on):
    if "/" in fid or not fid.endswith(".desktop"):
        sys.exit("bad id")
    upath = os.path.join(USER, fid)
    spath = os.path.join(SYSTEM, fid)
    os.makedirs(USER, exist_ok=True)
    if os.path.exists(spath):
        if on:
            # Back to the system entry, unless the user copy is more than our override
            if os.path.exists(upath):
                os.remove(upath)
        else:
            with open(spath, encoding="utf-8") as f:
                lines = [l for l in f.read().splitlines() if not l.startswith("Hidden=")]
            # Hidden= goes into the [Desktop Entry] group, right after its header
            i = lines.index("[Desktop Entry]") + 1 if "[Desktop Entry]" in lines else 0
            lines.insert(i, "Hidden=true")
            with open(upath, "w", encoding="utf-8") as f:
                f.write("\n".join(lines) + "\n")
        return
    if not os.path.exists(upath):
        sys.exit("no such entry")
    with open(upath, encoding="utf-8") as f:
        lines = [l for l in f.read().splitlines() if not l.startswith("Hidden=")]
    if not on:
        i = lines.index("[Desktop Entry]") + 1 if "[Desktop Entry]" in lines else 0
        lines.insert(i, "Hidden=true")
    with open(upath, "w", encoding="utf-8") as f:
        f.write("\n".join(lines) + "\n")


if __name__ == "__main__":
    if len(sys.argv) >= 2 and sys.argv[1] == "list":
        print(json.dumps(entries()))
    elif len(sys.argv) == 4 and sys.argv[1] == "set":
        set_enabled(sys.argv[2], sys.argv[3] == "on")
    else:
        sys.exit(__doc__)
