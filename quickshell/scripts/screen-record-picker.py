#!/usr/bin/env python3
"""xdg-desktop-portal-hyprland's share picker (hypr/xdph.conf's
custom_picker_binary). xdph runs it for every screen-share request and reads
"[SELECTION]<flags>/<what>" from its stdout (xdph 1.5.0's
parsePickerSelection: screen:<output>, window:<handle>, workspace-id:<id>,
region:<output>@x,y,w,h).

Screen Recording (screen-record.py) records a *workspace* through the portal:
Hyprland 0.57 renders a workspace capture afresh, and that render skips
every surface with the no_screen_share rule (Renderer.cpp's
shouldRenderContent) -- so the recording's own border and controls stay on
the recorded screen and out of the video. A monitor capture can't do that:
it copies the finished frame and only paints such surfaces black.

So: when screen-record.py has just asked (REQUEST, a one-shot file under
$XDG_RUNTIME_DIR naming the workspace, at most MAX_AGE old), answer with that
workspace's tracker id from xdph's XDPH_WORKSPACE_SHARING_LIST_V3 and delete
the request -- no dialog. Anything else is a real app asking: hand over to
the stock hyprland-share-picker with the same arguments, exactly as without
this file.
"""
import json
import os
import sys
import time

RUNTIME = os.environ.get("XDG_RUNTIME_DIR") or f"/run/user/{os.getuid()}"
REQUEST = os.path.join(RUNTIME, "sichos-recording-share.json")
MAX_AGE = 5  # s: gsr asks within ~0.3 s; a stale request must never answer a later app


def workspace_ids():
    """{workspace name: tracker id}. V3 entries (xdph's buildWorkspaceList):
    "<id>[HN>]<len>:<name>[HM>]<n>:<len>:<output>...[HE>]" -- names are
    length-prefixed because they may contain the delimiters."""
    out = {}
    for entry in os.environ.get("XDPH_WORKSPACE_SHARING_LIST_V3", "").split("[HE>]"):
        if "[HN>]" not in entry:
            continue
        tid, rest = entry.split("[HN>]", 1)
        length, rest = rest.split(":", 1)
        out[rest[:int(length)]] = tid
    return out


def ours():
    try:
        with open(REQUEST) as f:
            req = json.load(f)
        os.unlink(REQUEST)
    except (OSError, ValueError):
        return None
    if time.time() - req.get("at", 0) > MAX_AGE:
        return None
    tid = workspace_ids().get(str(req.get("workspace")))
    return f"[SELECTION]/workspace-id:{tid}" if tid else None


def main():
    sel = ours()
    if sel:
        print(sel, flush=True)
        return 0
    os.execvp("hyprland-share-picker", ["hyprland-share-picker"] + sys.argv[1:])


if __name__ == "__main__":
    sys.exit(main())
