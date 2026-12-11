#!/usr/bin/env python3
"""Read-mostly system status for the Settings app's System pages.

  system-status.py security               JSON: firewalld / sshd / fail2ban running
  system-status.py firewall               JSON: the default zone and what it lets in (asks polkit!)
  system-status.py permissions            JSON: [{table, id, app, perms, label}] from the portal permission store
  system-status.py revoke <table> <id> <app>
  system-status.py firmware               JSON: {devices: [...], updates: [...]} from fwupd
  system-status.py storage                JSON: {mounts: [...], removable: [...]}
  system-status.py snapshots              JSON: snapper's root config, its timeline settings and snapshots

Nothing here needs root: systemctl is-active,
`flatpak permissions` (the user's own permission store) and fwupdmgr's
listings all work as the user. Changes that do need root (sshd, firewall
rules, firmware updates) are the callers' business, through pkexec or a
terminal.
"""
import json
import os
import re
import subprocess
import sys


def run(cmd, timeout=10):
    try:
        r = subprocess.run(cmd, capture_output=True, text=True, timeout=timeout)
        return r.returncode, r.stdout.strip()
    except (OSError, subprocess.TimeoutExpired):
        return 127, ""


def active(unit):
    return run(["systemctl", "is-active", unit])[1] == "active"


def enabled(unit):
    return run(["systemctl", "is-enabled", unit])[1] == "enabled"


def security():
    return {
        "firewall": active("firewalld"),
        "sshd": active("sshd"), "sshdEnabled": enabled("sshd"),
        "fail2ban": active("fail2ban"),
    }


# Tables worth showing, and what they mean. "documents" (files an app was
# handed through the file chooser) is left out: hundreds of one-off grants.
TABLES = {
    "devices": "Device",
    "location": "Location",
    "notifications": "Notifications",
    "background": "Run in background",
    "screenshot": "Screenshots",
    "screencast": "Remembered screen sharing",
    "remote-desktop": "Remembered remote control",
    "camera": "Camera",
    "realtime": "Realtime",
    "wallpaper": "Set the wallpaper",
}


def firewall():
    # firewalld's D-Bus queries are polkit-gated (org.fedoraproject.FirewallD1.info):
    # from the session they bring up a password prompt, and /etc/firewalld is
    # root-only -- so this runs only when asked for ("Show rules"), never on
    # page load
    zone = run(["firewall-cmd", "--get-default-zone"], timeout=60)[1]
    services = run(["firewall-cmd", "--list-services"], timeout=60)[1].split()
    ports = run(["firewall-cmd", "--list-ports"], timeout=60)[1].split()
    return {"zone": zone, "services": services, "ports": ports}


def permissions():
    code, out = run(["flatpak", "permissions"])
    rows = []
    for line in out.splitlines():
        parts = line.split("\t")
        if len(parts) < 4 or parts[0] not in TABLES:
            continue
        table, pid, app, perms = parts[0], parts[1], parts[2], parts[3]
        label = TABLES[table]
        if table == "devices":
            label = {"camera": "Camera", "microphone": "Microphone", "speakers": "Speakers"}.get(pid, pid)
        rows.append({"table": table, "id": pid, "app": app, "perms": perms, "label": label})
    return rows


def revoke(table, pid, app):
    if table not in TABLES or not re.fullmatch(r"[\w.\-]+", app) or not re.fullmatch(r"[\w.\-]+", pid):
        sys.exit("bad arguments")
    run(["flatpak", "permission-remove", table, pid, app])


def firmware():
    _, devs = run(["fwupdmgr", "get-devices", "--json"], timeout=20)
    _, ups = run(["fwupdmgr", "get-updates", "--json"], timeout=30)
    def load(t):
        try:
            return json.loads(t).get("Devices", [])
        except ValueError:
            return []
    devices = [{"name": d.get("Name", ""), "vendor": d.get("Vendor", ""), "version": d.get("Version", ""),
                "updatable": "updatable" in d.get("Flags", [])} for d in load(devs) if d.get("Name")]
    updates = []
    for d in load(ups):
        rel = (d.get("Releases") or [{}])[0]
        updates.append({"name": d.get("Name", ""), "from": d.get("Version", ""), "to": rel.get("Version", ""),
                        "summary": rel.get("Summary", "")})
    return {"devices": devices, "updates": updates}


def storage():
    _, out = run(["df", "-B1", "--output=source,fstype,size,used,avail,target",
                  "-x", "tmpfs", "-x", "devtmpfs", "-x", "efivarfs", "-x", "overlay", "-x", "squashfs"])
    mounts, seen = [], set()
    for line in out.splitlines()[1:]:
        p = line.split(None, 5)
        if len(p) < 6 or p[1].startswith("fuse.") and not p[1] == "fuse.sshfs":
            continue  # AppImages and the like
        src, fstype, size, used, avail, target = p
        if target.startswith(("/boot", "/tmp", "/var/lib/snapd")):
            continue
        key = (src, fstype)
        if fstype == "btrfs" and key in seen:
            continue  # subvolumes of one filesystem
        seen.add(key)
        mounts.append({"source": src, "fstype": fstype, "size": int(size), "used": int(used),
                       "avail": int(avail), "target": target})
    _, lj = run(["lsblk", "-J", "-b", "-o", "NAME,PATH,LABEL,SIZE,RM,HOTPLUG,TYPE,MOUNTPOINTS,FSTYPE,MODEL"])
    removable = []
    try:
        for d in json.loads(lj).get("blockdevices", []):
            if not (d.get("rm") or d.get("hotplug")) or d.get("type") != "disk":
                continue
            parts = [c for c in (d.get("children") or []) if c.get("fstype")] or ([d] if d.get("fstype") else [])
            for c in parts:
                mps = [m for m in (c.get("mountpoints") or []) if m]
                removable.append({"path": c.get("path"), "disk": d.get("path"), "label": c.get("label") or "",
                                  "model": (d.get("model") or "").strip(), "size": int(c.get("size") or 0),
                                  "fstype": c.get("fstype") or "", "mount": mps[0] if mps else ""})
    except ValueError:
        pass
    return {"mounts": mounts, "removable": removable}


# What the Snapshots page shows of the root config's settings
SNAP_KEYS = ("TIMELINE_CREATE", "TIMELINE_CLEANUP", "TIMELINE_LIMIT_HOURLY", "TIMELINE_LIMIT_DAILY",
             "TIMELINE_LIMIT_WEEKLY", "TIMELINE_LIMIT_MONTHLY", "TIMELINE_LIMIT_YEARLY",
             "ALLOW_USERS", "ALLOW_GROUPS")


def snapshots():
    # snapperd answers a user only if the config's ALLOW_USERS/ALLOW_GROUPS
    # name them (install.sh sets ALLOW_GROUPS=wheel; the page offers the same
    # through pkexec on a machine installed before that) -- otherwise every
    # call, `--help` included, just prints "No permissions." and fails.
    # list-configs is the one call that answers anyone.
    out = {"btrfs": run(["findmnt", "-no", "FSTYPE", "/"])[1] == "btrfs",
           "installed": False, "configured": False, "allowed": False,
           "timer": enabled("snapper-timeline.timer"), "config": {}, "snapshots": []}
    code, lc = run(["snapper", "--jsonout", "list-configs"])
    if code == 127:
        return out
    out["installed"] = True
    try:
        configs = json.loads(lc).get("configs", [])
    except ValueError:
        configs = []
    out["configured"] = any(c.get("config") == "root" for c in configs)
    if not out["configured"]:
        return out
    # --columns leaves out used-space, which needs btrfs quotas (slow, and
    # off on a default Fedora install)
    code, ls = run(["snapper", "--jsonout", "-c", "root", "list", "--columns",
                    "number,type,pre-number,date,cleanup,description,userdata"], timeout=20)
    if code != 0:
        return out
    out["allowed"] = True
    try:
        rows = json.loads(ls).get("root", [])
    except ValueError:
        rows = []
    out["snapshots"] = [{"number": r.get("number"), "type": r.get("type", ""),
                         "pre": r.get("pre-number"), "date": r.get("date", ""),
                         "cleanup": r.get("cleanup", ""), "description": r.get("description", ""),
                         "userdata": r.get("userdata") or {}}
                        for r in rows if r.get("number")]  # 0 is "current", the live system
    _, gc = run(["snapper", "--jsonout", "-c", "root", "get-config"])
    try:
        cfg = json.loads(gc)
    except ValueError:
        cfg = {}
    out["config"] = {k: cfg.get(k, "") for k in SNAP_KEYS} if isinstance(cfg, dict) else {}
    return out


if __name__ == "__main__":
    a = sys.argv[1:]
    if a == ["security"]:
        print(json.dumps(security()))
    elif a == ["firewall"]:
        print(json.dumps(firewall()))
    elif a == ["permissions"]:
        print(json.dumps(permissions()))
    elif len(a) == 4 and a[0] == "revoke":
        revoke(a[1], a[2], a[3])
    elif a == ["firmware"]:
        print(json.dumps(firmware()))
    elif a == ["storage"]:
        print(json.dumps(storage()))
    elif a == ["snapshots"]:
        print(json.dumps(snapshots()))
    else:
        sys.exit(__doc__)
