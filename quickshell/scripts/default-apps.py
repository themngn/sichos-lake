#!/usr/bin/env python3
"""Default apps for Settings > Apps > Default Apps.

  default-apps.py list                JSON: [{id, label, current, options: [{id, name, icon}]}]
  default-apps.py set <category> <desktop-id | terminal command>

Categories are sets of MIME types set together with `xdg-mime default`
(what xdg-open, GTK/Qt file dialogs and most apps follow). Three of them
also drive SichOS's own keybindings -- SUPER+SHIFT+Return (browser),
SUPER+E (files), SUPER+Return (terminal) -- through hypr/programs.lua,
which reads ~/.config/quickshell/programs.json over its own values; the
caller reloads Hyprland afterwards, since binds take the command at load.
The terminal has no MIME type: its options are the terminals installed.
"""
import configparser
import json
import os
import re
import shutil
import subprocess
import sys

CATEGORIES = [
    ("browser", "Web browser", ["x-scheme-handler/https", "x-scheme-handler/http", "text/html"]),
    ("mail", "Email", ["x-scheme-handler/mailto"]),
    ("files", "Files", ["inode/directory"]),
    ("images", "Images", ["image/png", "image/jpeg", "image/webp", "image/gif"]),
    ("video", "Video", ["video/mp4", "video/x-matroska", "video/webm"]),
    ("music", "Music", ["audio/mpeg", "audio/flac", "audio/ogg"]),
    ("pdf", "PDF documents", ["application/pdf"]),
    ("text", "Text files", ["text/plain"]),
]
PROGRAM_KEY = {"browser": "browser", "files": "fileManager"}
TERMINALS = [("kitty", "kitty"), ("foot", "foot"), ("alacritty", "Alacritty"), ("wezterm", "WezTerm"),
             ("ghostty", "Ghostty"), ("ptyxis", "Ptyxis"), ("gnome-terminal", "GNOME Terminal"),
             ("konsole", "Konsole"), ("xterm", "XTerm")]
PROGRAMS = os.path.expanduser("~/.config/quickshell/programs.json")


def app_dirs():
    data = os.environ.get("XDG_DATA_DIRS", "/usr/local/share:/usr/share").split(":")
    home = os.environ.get("XDG_DATA_HOME", os.path.expanduser("~/.local/share"))
    dirs = [home] + data + [os.path.expanduser("~/.local/share/flatpak/exports/share"),
                            "/var/lib/flatpak/exports/share"]
    seen, out = set(), []
    for d in dirs:
        p = os.path.join(d, "applications")
        if p not in seen and os.path.isdir(p):
            seen.add(p)
            out.append(p)
    return out


def desktop_entries():
    found = {}
    for d in app_dirs():
        for f in os.listdir(d):
            if not f.endswith(".desktop") or f in found:
                continue
            cp = configparser.RawConfigParser(interpolation=None, strict=False)
            cp.optionxform = str
            try:
                cp.read(os.path.join(d, f), encoding="utf-8")
                e = dict(cp["Desktop Entry"])
            except (configparser.Error, KeyError, UnicodeDecodeError):
                continue
            found[f] = e  # first dir wins, like xdg's lookup
    return found


def query(mime):
    try:
        return subprocess.run(["xdg-mime", "query", "default", mime], capture_output=True,
                              text=True, timeout=5).stdout.strip()
    except (OSError, subprocess.TimeoutExpired):
        return ""


def programs():
    try:
        with open(PROGRAMS, encoding="utf-8") as f:
            return json.load(f)
    except (OSError, ValueError):
        return {}


def lua_program(key):
    """programs.lua's own value (what the keybinding uses without an override)."""
    try:
        with open(os.path.expanduser("~/.config/hypr/programs.lua"), encoding="utf-8") as f:
            m = re.search(r'M\.' + key + r'\s*=\s*"([^"]*)"', f.read())
            return m.group(1) if m else ""
    except OSError:
        return ""


def list_all():
    entries = desktop_entries()
    out = []
    for cid, label, mimes in CATEGORIES:
        opts = []
        for fid, e in entries.items():
            if e.get("NoDisplay", "").lower() == "true" or e.get("Hidden", "").lower() == "true":
                continue
            if mimes[0] in [m for m in e.get("MimeType", "").split(";") if m]:
                opts.append({"id": fid, "name": e.get("Name", fid[:-8]), "icon": e.get("Icon", "")})
        opts.sort(key=lambda o: o["name"].lower())
        cur = query(mimes[0])
        # The current one may be hidden from menus (an "Open with" userapp-*)
        cur_name = entries.get(cur, {}).get("Name", cur[:-8] if cur.endswith(".desktop") else cur)
        out.append({"id": cid, "label": label, "current": cur, "currentName": cur_name, "options": opts})
    term_cur = programs().get("terminal") or lua_program("terminal") or "kitty"
    out.append({"id": "terminal", "label": "Terminal", "current": term_cur, "currentName": term_cur,
                "options": [{"id": cmd, "name": name, "icon": cmd} for cmd, name in TERMINALS if shutil.which(cmd)]})
    return out


def exec_of(fid):
    e = desktop_entries().get(fid)
    if not e or "Exec" not in e:
        return ""
    # Field codes (%u %U %f ...) are for a launcher passing files; a bare
    # keybinding launch passes none
    return re.sub(r"\s*%[a-zA-Z]", "", e["Exec"]).strip()


def write_programs(key, value):
    p = programs()
    p[key] = value
    os.makedirs(os.path.dirname(PROGRAMS), exist_ok=True)
    with open(PROGRAMS, "w", encoding="utf-8") as f:
        json.dump(p, f, indent=2)


def set_default(cid, value):
    if cid == "terminal":
        if not shutil.which(value):
            sys.exit("not installed")
        write_programs("terminal", value)
        return
    cat = next((c for c in CATEGORIES if c[0] == cid), None)
    if not cat or "/" in value or not value.endswith(".desktop"):
        sys.exit("bad arguments")
    subprocess.run(["xdg-mime", "default", value] + cat[2], check=False)
    if cid in PROGRAM_KEY:
        cmd = exec_of(value)
        if cmd and '"' not in cmd:
            write_programs(PROGRAM_KEY[cid], cmd)


if __name__ == "__main__":
    if len(sys.argv) == 2 and sys.argv[1] == "list":
        print(json.dumps(list_all()))
    elif len(sys.argv) == 4 and sys.argv[1] == "set":
        set_default(sys.argv[2], sys.argv[3])
    else:
        sys.exit(__doc__)
