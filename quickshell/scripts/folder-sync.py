#!/usr/bin/env python3
"""Folder Sync (Syncthing) for the Control Center's Folder Sync tile, its page
(modules/FolderSyncPage.qml) and Settings > Folder Sync -- all through
modules/FolderSync.qml.

  folder-sync.py status                    one JSON line (see status())
  folder-sync.py on | off                  enable --now / disable --now the user unit
  folder-sync.py add-folder <path> [label] [device,...|all|none]
  folder-sync.py remove-folder <folder>    stops syncing it; the files stay
  folder-sync.py pause-folder | resume-folder | rescan <folder>
  folder-sync.py share | unshare <folder> <device>
  folder-sync.py add-device <device-id> [name] [address]
  folder-sync.py remove-device <device>
  folder-sync.py set-device <device> introducer|autoAccept|paused true|false
  folder-sync.py accept-device | dismiss-device <device>
  folder-sync.py accept-folder <folder> <path>
  folder-sync.py dismiss-folder <folder>
  folder-sync.py rename <name>             this device's name
  folder-sync.py qr <png>                  this device's ID as a QR code
  folder-sync.py firewall                  open firewalld's stock "syncthing" service (pkexec)

Syncthing runs as its packaged user unit (syncthing.service, WantedBy
default.target -- not the graphical session, so it syncs while logged out
too); everything else is its REST API on the GUI address, with the API key
read from its own config.xml each call. Syncthing keeps its own state (folders,
devices, the default-folder template); nothing is mirrored into a quickshell
JSON. Config changes go through /rest/config, which applies them live.

Where config.xml lives moved over the versions: 2.x uses
~/.local/state/syncthing (`syncthing paths`), 1.x ~/.config/syncthing; the
same STHOMEDIR / STCONFDIR overrides syncthing itself honours pick a sandbox.
Errors go to stderr, exit 1.
"""
import json, os, re, secrets, shutil, subprocess, sys, urllib.error, urllib.parse, urllib.request
import xml.etree.ElementTree as ET

UNIT = "syncthing.service"
HOME = os.path.expanduser("~")


def fail(msg):
    print(msg, file=sys.stderr)
    sys.exit(1)


def config_path():
    for var in ("STCONFDIR", "STHOMEDIR"):
        if os.environ.get(var):
            return os.path.join(os.environ[var], "config.xml")
    state = os.environ.get("XDG_STATE_HOME") or os.path.join(HOME, ".local/state")
    for d in (os.path.join(state, "syncthing"),
              os.path.join(os.environ.get("XDG_CONFIG_HOME") or os.path.join(HOME, ".config"), "syncthing")):
        if os.path.exists(os.path.join(d, "config.xml")):
            return os.path.join(d, "config.xml")
    return None


def gui():
    """(base url, api key) from config.xml, or (None, None) before the first run."""
    p = config_path()
    if not p:
        return None, None
    try:
        g = ET.parse(p).getroot().find("gui")
    except (OSError, ET.ParseError):
        return None, None
    if g is None:
        return None, None
    addr = (g.findtext("address") or "127.0.0.1:8384").strip()
    key = (g.findtext("apikey") or "").strip()
    # 0.0.0.0 / [::] listen everywhere: talk to it on loopback.
    addr = re.sub(r"^(0\.0\.0\.0|\[::\])", "127.0.0.1", addr)
    if addr.startswith("unix"):
        return None, None
    scheme = "https" if g.get("tls") == "true" else "http"
    return f"{scheme}://{addr}", key


class Api:
    def __init__(self):
        self.base, self.key = gui()

    def call(self, method, path, body=None, query=None):
        if not self.base:
            raise ConnectionError("Syncthing hasn't been set up yet")
        url = self.base + path + ("?" + urllib.parse.urlencode(query) if query else "")
        data = json.dumps(body).encode() if body is not None else None
        req = urllib.request.Request(url, data=data, method=method,
                                     headers={"X-API-Key": self.key, "Content-Type": "application/json"})
        ctx = None
        if url.startswith("https"):
            # Its own self-signed GUI certificate, on loopback.
            import ssl
            ctx = ssl._create_unverified_context()
        try:
            with urllib.request.urlopen(req, timeout=4, context=ctx) as r:
                raw = r.read()
        except urllib.error.HTTPError as e:
            msg = e.read().decode(errors="replace").strip()
            raise RuntimeError(msg or f"HTTP {e.code}") from None
        except (urllib.error.URLError, OSError) as e:
            raise ConnectionError(str(e)) from None
        return json.loads(raw) if raw.strip() else None

    def get(self, path, **q):
        return self.call("GET", path, query=q or None)


def q(v):
    return urllib.parse.quote(v, safe="")


def unit_state():
    act = subprocess.run(["systemctl", "--user", "is-active", UNIT], capture_output=True, text=True).stdout.strip()
    en = subprocess.run(["systemctl", "--user", "is-enabled", UNIT], capture_output=True, text=True).stdout.strip()
    return act, en


def installed():
    # The packaged binary first: the shell's own PATH isn't always the
    # login shell's.
    return os.access("/usr/bin/syncthing", os.X_OK) or shutil.which("syncthing") is not None


def tilde(path):
    return "~" + path[len(HOME):] if path == HOME or path.startswith(HOME + "/") else path


def expand(path):
    return os.path.abspath(os.path.expanduser(path.strip()))


def status():
    out = {"installed": installed(), "service": "", "enabled": False, "running": False,
           "myID": "", "myName": "", "guiUrl": "", "devices": [], "folders": [],
           "pendingDevices": [], "pendingFolders": [], "error": ""}
    act, en = unit_state()
    out["service"] = act
    out["enabled"] = en == "enabled"
    api = Api()
    out["guiUrl"] = api.base or ""
    try:
        me = api.get("/rest/system/status")["myID"]
    except (ConnectionError, RuntimeError) as e:
        # Not running is the normal "off", not an error.
        # Just after `on` the unit is active a moment before the API
        # answers (connection refused): that's still starting, not an error.
        if act == "activating" or (act == "active" and "refused" in str(e).lower()):
            out["service"] = "activating"
        elif act == "active":
            out["error"] = str(e)
        print(json.dumps(out))
        return
    out["running"] = True
    # Answering, so it's there, wherever it was started from.
    out["installed"] = True
    out["myID"] = me
    cfg = api.get("/rest/config")
    conns = (api.get("/rest/system/connections") or {}).get("connections", {})
    stats = api.get("/rest/stats/device") or {}
    names = {d["deviceID"]: d.get("name") or d["deviceID"][:7] for d in cfg.get("devices", [])}
    for d in cfg.get("devices", []):
        did = d["deviceID"]
        if did == me:
            out["myName"] = d.get("name", "")
            continue
        c = conns.get(did, {})
        comp = {}
        if c.get("connected"):
            try:
                comp = api.get("/rest/db/completion", device=did) or {}
            except RuntimeError:
                pass
        out["devices"].append({
            "id": did, "name": names[did], "connected": bool(c.get("connected")),
            "address": c.get("address", ""), "paused": d.get("paused", False),
            "introducer": d.get("introducer", False), "autoAccept": d.get("autoAcceptFolders", False),
            "lastSeen": (stats.get(did) or {}).get("lastSeen", ""),
            "addresses": [a for a in d.get("addresses", []) if a != "dynamic"],
            # Of what's shared with it, how much it has; -1 while offline.
            "completion": round(comp.get("completion", 100), 1) if comp else -1,
        })
    for f in cfg.get("folders", []):
        fid = f["id"]
        st, comp = {}, {}
        if not f.get("paused"):
            try:
                st = api.get("/rest/db/status", folder=fid) or {}
                comp = api.get("/rest/db/completion", folder=fid) or {}
            except RuntimeError:
                pass
        shared = [x["deviceID"] for x in f.get("devices", []) if x["deviceID"] != me]
        out["folders"].append({
            "id": fid, "label": f.get("label") or fid, "path": tilde(f.get("path", "")),
            "paused": f.get("paused", False), "type": f.get("type", "sendreceive"),
            "state": "paused" if f.get("paused") else st.get("state", "unknown"),
            "error": st.get("error", "") or (f"{st.get('pullErrors')} files couldn't sync" if st.get("pullErrors") else ""),
            # This device's copy, against the newest everyone has.
            "completion": round(comp.get("completion", 100), 1),
            "needBytes": comp.get("needBytes", 0), "globalBytes": st.get("globalBytes", 0),
            "globalFiles": st.get("globalFiles", 0),
            "devices": shared,
            "deviceNames": [names.get(x, x[:7]) for x in shared],
        })
    pend = api.get("/rest/cluster/pending/devices") or {}
    out["pendingDevices"] = [{"id": k, "name": v.get("name", ""), "address": v.get("address", "")}
                             for k, v in pend.items()]
    pf = api.get("/rest/cluster/pending/folders") or {}
    for fid, v in pf.items():
        offers = v.get("offeredBy", {})
        label = next((o.get("label") for o in offers.values() if o.get("label")), fid)
        out["pendingFolders"].append({"id": fid, "label": label,
                                      "from": [{"id": k, "name": names.get(k, k[:7])} for k in offers]})
    print(json.dumps(out))


def systemctl(*args):
    p = subprocess.run(["systemctl", "--user", *args], capture_output=True, text=True)
    if p.returncode != 0:
        fail((p.stderr or p.stdout).strip().splitlines()[-1] if (p.stderr or p.stdout).strip() else "systemctl failed")


def new_folder_id():
    # Syncthing's own format (xxxxx-xxxxx, lowercase letters and digits).
    a = "abcdefghijklmnopqrstuvwxyz0123456789"
    return "-".join("".join(secrets.choice(a) for _ in range(5)) for _ in range(2))


def device_list(api, spec):
    me = api.get("/rest/system/status")["myID"]
    known = [d["deviceID"] for d in api.get("/rest/config/devices") if d["deviceID"] != me]
    if spec in ("", "all"):
        return known
    if spec == "none":
        return []
    want = [s for s in spec.split(",") if s]
    bad = [w for w in want if w not in known]
    if bad:
        fail("Unknown device " + bad[0][:7])
    return want


def folder_body(api, fid, label, path, devices):
    f = api.get("/rest/config/defaults/folder")
    f.update({"id": fid, "label": label, "path": path,
              "devices": [{"deviceID": d, "introducedBy": "", "encryptionPassword": ""} for d in devices]})
    return f


def add_folder(path, label="", devices=""):
    api = Api()
    path = expand(path)
    if path == HOME or path == "/":
        fail("Pick a folder inside your home, not all of it")
    for f in api.get("/rest/config/folders"):
        p = os.path.abspath(f.get("path", ""))
        if p == path:
            fail("Already syncing as " + (f.get("label") or f["id"]))
        if path.startswith(p + "/") or p.startswith(path + "/"):
            # Syncthing allows it, but both would sync the same files.
            fail("Overlaps " + (f.get("label") or f["id"]) + " (" + tilde(p) + ")")
    os.makedirs(path, exist_ok=True)
    label = label.strip() or os.path.basename(path.rstrip("/")) or "Folder"
    api.call("POST", "/rest/config/folders", folder_body(api, new_folder_id(), label, path, device_list(api, devices)))


def patch_folder(fid, body):
    Api().call("PATCH", "/rest/config/folders/" + q(fid), body)


def share(fid, dev, on):
    api = Api()
    f = api.get("/rest/config/folders/" + q(fid))
    devs = [d for d in f.get("devices", []) if d["deviceID"] != dev]
    if on:
        devs.append({"deviceID": dev, "introducedBy": "", "encryptionPassword": ""})
    api.call("PATCH", "/rest/config/folders/" + q(fid), {"devices": devs})


def add_device(did, name="", address=""):
    api = Api()
    did = did.strip().upper()
    chk = api.get("/rest/svc/deviceid", id=did)
    if "error" in chk:
        fail("That's not a Syncthing device ID")
    did = chk["id"]
    if did == api.get("/rest/system/status")["myID"]:
        fail("That's this device's own ID")
    if any(d["deviceID"] == did for d in api.get("/rest/config/devices")):
        fail("Already added")
    d = api.get("/rest/config/defaults/device")
    addrs = ["dynamic"]
    if address.strip():
        a = address.strip()
        # A bare host or host:port means Syncthing's TCP on 22000.
        if "://" not in a:
            a = "tcp://" + (a if re.search(r":\d+$", a) else a + ":22000")
        addrs = [a, "dynamic"]
    d.update({"deviceID": did, "name": name.strip(), "addresses": addrs})
    api.call("POST", "/rest/config/devices", d)


def set_device(did, key, val):
    keys = {"introducer": "introducer", "autoAccept": "autoAcceptFolders", "paused": "paused"}
    if key not in keys or val not in ("true", "false"):
        fail(__doc__)
    Api().call("PATCH", "/rest/config/devices/" + q(did), {keys[key]: val == "true"})


def accept_device(did):
    api = Api()
    p = (api.get("/rest/cluster/pending/devices") or {}).get(did)
    if p is None:
        fail("No longer waiting")
    # The address it came from ("192.168.1.5:22000") as a first guess, beside
    # discovery: on a LAN with multicast blocked that's what finds it again.
    add_device(did, p.get("name", ""), p.get("address", ""))


def accept_folder(fid, path):
    api = Api()
    v = (api.get("/rest/cluster/pending/folders") or {}).get(fid)
    if v is None:
        fail("No longer offered")
    offers = v.get("offeredBy", {})
    label = next((o.get("label") for o in offers.values() if o.get("label")), fid)
    path = expand(path)
    if any(os.path.abspath(f.get("path", "")) == path for f in api.get("/rest/config/folders")):
        fail("Another synced folder is already there")
    os.makedirs(path, exist_ok=True)
    api.call("POST", "/rest/config/folders", folder_body(api, fid, label, path, list(offers)))


def rename(name):
    api = Api()
    me = api.get("/rest/system/status")["myID"]
    api.call("PATCH", "/rest/config/devices/" + q(me), {"name": name.strip()})


def qr(path):
    me = Api().get("/rest/system/status")["myID"]
    try:
        p = subprocess.run(["qrencode", "-o", path, "-s", "10", "-m", "2", "-l", "M", me],
                           capture_output=True, text=True)
    except FileNotFoundError:
        fail("qrencode isn't installed")
    if p.returncode != 0:
        fail(p.stderr.strip() or "qrencode failed")


def firewall():
    # Fedora's stock firewalld service (22000/tcp+udp, 21027/udp discovery),
    # runtime and permanent in one prompt -- no reload needed for both.
    p = subprocess.run(["pkexec", "sh", "-c",
                        "firewall-cmd --add-service=syncthing >/dev/null && firewall-cmd --permanent --add-service=syncthing"],
                       capture_output=True, text=True)
    if p.returncode in (126, 127):
        fail("Cancelled")
    if p.returncode != 0:
        fail((p.stderr or p.stdout).strip() or "firewall-cmd failed")


def main(a):
    simple = {
        "remove-folder": lambda f: Api().call("DELETE", "/rest/config/folders/" + q(f)),
        "pause-folder": lambda f: patch_folder(f, {"paused": True}),
        "resume-folder": lambda f: patch_folder(f, {"paused": False}),
        "rescan": lambda f: Api().call("POST", "/rest/db/scan", query={"folder": f}),
        "remove-device": lambda d: Api().call("DELETE", "/rest/config/devices/" + q(d)),
        "accept-device": accept_device,
        "dismiss-device": lambda d: Api().call("DELETE", "/rest/cluster/pending/devices", query={"device": d}),
        "dismiss-folder": lambda f: Api().call("DELETE", "/rest/cluster/pending/folders", query={"folder": f}),
        "rename": rename,
        "qr": qr,
    }
    if a == ["status"]:
        return status()
    if a == ["on"]:
        if not installed():
            fail("Syncthing isn't installed")
        return systemctl("enable", "--now", UNIT)
    if a == ["off"]:
        return systemctl("disable", "--now", UNIT)
    if a == ["firewall"]:
        return firewall()
    if len(a) == 2 and a[0] in simple:
        return simple[a[0]](a[1])
    if 2 <= len(a) <= 4 and a[0] == "add-folder":
        return add_folder(*a[1:])
    if 2 <= len(a) <= 4 and a[0] == "add-device":
        return add_device(*a[1:])
    if len(a) == 3 and a[0] in ("share", "unshare"):
        return share(a[1], a[2], a[0] == "share")
    if len(a) == 4 and a[0] == "set-device":
        return set_device(*a[1:])
    if len(a) == 3 and a[0] == "accept-folder":
        return accept_folder(a[1], a[2])
    fail(__doc__)


if __name__ == "__main__":
    try:
        main(sys.argv[1:])
    except ConnectionError:
        fail("Syncthing isn't running")
    except RuntimeError as e:
        fail(str(e))
