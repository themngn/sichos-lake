pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

// Folder Sync (Syncthing) for the Control Center's Folder Sync tile, its page
// (FolderSyncPage.qml, "qs-sync") and Settings > Folder Sync; the work is
// scripts/folder-sync.py (its REST API calls, the user unit). Syncthing keeps
// all of its own state -- folders, devices, the default-folder template --
// so nothing here is persisted; this only mirrors `folder-sync.py status`.
// Polled only while one of those surfaces is open: Syncthing syncs either way.
QtObject {
    id: root

    readonly property string _script: Quickshell.env("HOME") + "/.config/quickshell/scripts/folder-sync.py"
    readonly property bool watching: ShellState.activePopup === "quicksettings" || ShellState.activePopup === "qs-sync"
        || ShellState.launcherControlsShown || root.settingsShown
    // Settings > Folder Sync binds this while it's up.
    property bool settingsShown: false
    onWatchingChanged: if (root.watching) root.refresh()

    // From `folder-sync.py status`.
    property bool loaded: false
    property bool installed: true
    property bool running: false
    property bool enabled: false
    property string service: ""
    property string myID: ""
    property string myName: ""
    property string guiUrl: ""
    property var devices: []
    property var folders: []
    property var pendingDevices: []
    property var pendingFolders: []
    property string statusError: ""

    // A call in flight ("on", "off", "add-folder", ...) and the last one's failure.
    property string pending: ""
    property string error: ""
    readonly property bool busy: root.pending === "on" || root.pending === "off" || root.service === "activating"

    readonly property int connectedCount: root.devices.filter(d => d.connected).length
    readonly property var syncingFolders: root.folders.filter(f => !f.paused && (f.state === "syncing" || f.state === "sync-preparing" || f.state === "scanning" || f.completion < 100))
    readonly property var problemFolders: root.folders.filter(f => f.error !== "" || f.state === "error")
    readonly property int requests: root.pendingDevices.length + root.pendingFolders.length
    // Overall: everything this device has, against what the others have.
    readonly property real completion: {
        let need = 0, total = 0
        for (const f of root.folders) {
            if (f.paused) continue
            need += f.needBytes
            total += f.globalBytes
        }
        return total > 0 ? Math.max(0, Math.min(100, 100 * (1 - need / total))) : 100
    }

    // One line for the tile and the page's status row.
    readonly property string summary: {
        if (!root.installed) return "Not installed"
        if (root.pending === "on" || root.service === "activating") return "Starting…"
        if (root.pending === "off") return "Stopping…"
        if (!root.running) return "Off"
        if (root.requests > 0) return root.requests === 1 ? "1 request" : root.requests + " requests"
        if (root.problemFolders.length > 0) return root.problemFolders.length === 1 ? root.problemFolders[0].label + " has a problem" : root.problemFolders.length + " folders have problems"
        if (root.syncingFolders.length > 0) return "Syncing " + Math.floor(root.completion) + "%"
        if (root.folders.length === 0) return "No folders yet"
        if (root.devices.length > 0 && root.connectedCount === 0) return "No devices online"
        return "Up to date"
    }
    function devicesText() {
        if (!root.running) return ""
        const n = root.devices.length
        if (n === 0) return "No devices"
        if (root.connectedCount === n) return n === 1 ? root.devices[0].name + " online" : "All " + n + " devices online"
        return root.connectedCount + " of " + n + " devices online"
    }
    function foldersText() {
        const n = root.folders.length
        return n === 0 ? "No folders" : n === 1 ? "1 folder" : n + " folders"
    }
    function folderState(f) {
        if (f.paused) return "Paused"
        if (f.error) return f.error
        switch (f.state) {
        case "scanning": return "Scanning…"
        case "sync-preparing": return "Preparing…"
        case "syncing": return "Syncing " + Math.floor(f.completion) + "%"
        case "sync-waiting": case "scan-waiting": return "Waiting…"
        case "error": return "Error"
        }
        if (f.devices.length === 0) return "Not shared with any device"
        if (f.completion < 100) return "Out of sync " + Math.floor(f.completion) + "%"
        return "Up to date"
    }
    function deviceName(id) {
        const d = root.devices.find(x => x.id === id)
        return d ? d.name : id.slice(0, 7)
    }
    // "3 min ago"-style, from Syncthing's RFC 3339 lastSeen (year 1 = never).
    function lastSeenText(d) {
        if (d.connected) return "Online"
        const t = Date.parse(d.lastSeen)
        if (!t || new Date(t).getFullYear() < 2000) return "Never connected"
        const s = (Date.now() - t) / 1000
        return "Seen " + (s < 90 ? "just now" : s < 5400 ? Math.round(s / 60) + " min ago"
            : s < 129600 ? Math.round(s / 3600) + " h ago" : Math.round(s / 86400) + " days ago")
    }
    function shortId(id) { return id ? id.slice(0, 7) : "" }
    // The default path for a folder another device offers: in the home folder,
    // named after its label. The fields that accept it start from this.
    function suggestPath(label) {
        const clean = (label || "Sync").replace(/[\/\\]/g, "-").replace(/^\.+/, "")
        return "~/" + (clean || "Sync")
    }

    function toggle() {
        if (root.pending === "on" || root.pending === "off") return
        if (root.running || root.service === "activating") root.stop()
        else root.start()
    }
    function start() { root._run("on", ["on"]) }
    function stop() { root._run("off", ["off"]) }
    // devices: "all", "none" or ids joined with ","
    function addFolder(path, label, devices) { root._run("add-folder", ["add-folder", path, label || "", devices || "all"]) }
    function removeFolder(id) { root._run("remove-folder", ["remove-folder", id]) }
    function setFolderPaused(id, paused) { root._run("pause", [paused ? "pause-folder" : "resume-folder", id]) }
    function rescan(id) { root._run("rescan", ["rescan", id]) }
    function setShared(folder, device, on) { root._run("share", [on ? "share" : "unshare", folder, device]) }
    function addDevice(id, name, address) { root._run("add-device", ["add-device", id, name || "", address || ""]) }
    function removeDevice(id) { root._run("remove-device", ["remove-device", id]) }
    function setDevice(id, key, value) { root._run("set-device", ["set-device", id, key, value ? "true" : "false"]) }
    function acceptDevice(id) { root._run("accept-device", ["accept-device", id]) }
    function dismissDevice(id) { root._run("dismiss", ["dismiss-device", id]) }
    function acceptFolder(id, path) { root._run("accept-folder", ["accept-folder", id, path]) }
    function dismissFolder(id) { root._run("dismiss", ["dismiss-folder", id]) }
    function rename(name) { if (name.trim() !== "" && name.trim() !== root.myName) root._run("rename", ["rename", name.trim()]) }
    function openFirewall() { root._run("firewall", ["firewall"]) }
    function openWebUi() { if (root.guiUrl) Quickshell.execDetached(["xdg-open", root.guiUrl]) }
    function openFolder(path) { Quickshell.execDetached(["xdg-open", path.replace(/^~/, Quickshell.env("HOME"))]) }
    function copyId() {
        if (!root.myID) return
        root._copy.running = true
    }
    property Process _copy: Process {
        command: ["wl-copy", root.myID]
    }

    // This device's ID as a QR code (what Syncthing's Android apps scan to
    // add a device), under $XDG_RUNTIME_DIR; `qrRev` busts the Image cache.
    readonly property string qrPath: Quickshell.env("XDG_RUNTIME_DIR") + "/sichos-sync-qr.png"
    property int qrRev: 0
    property string qrError: ""
    function makeQr() {
        root.qrError = ""
        root._qr.running = true
    }
    property Process _qr: Process {
        command: [root._script, "qr", root.qrPath]
        stderr: StdioCollector { id: qrErr }
        onExited: (code) => {
            if (code === 0) root.qrRev++
            else root.qrError = qrErr.text.trim().split("\n").pop() || "Couldn't make the QR code"
        }
    }
    onMyIDChanged: root.qrRev = 0

    function refresh() { if (!root._status.running) root._status.running = true }
    property Timer _poll: Timer {
        interval: 2000
        repeat: true
        running: root.watching || root.pending !== ""
        onTriggered: root.refresh()
    }
    property Process _status: Process {
        command: [root._script, "status"]
        stdout: StdioCollector {
            onStreamFinished: {
                let s
                try { s = JSON.parse(this.text) } catch (e) { return }
                root.installed = s.installed
                root.running = s.running
                root.enabled = s.enabled
                root.service = s.service
                root.myID = s.myID
                root.myName = s.myName
                root.guiUrl = s.guiUrl
                root.devices = s.devices
                root.folders = s.folders
                root.pendingDevices = s.pendingDevices
                root.pendingFolders = s.pendingFolders
                root.statusError = s.error
                root.loaded = true
            }
        }
    }
    // One call at a time; a second while one runs is dropped (the buttons
    // show `busy`). Errors stay until the next call.
    property Process _action: Process {
        stderr: StdioCollector { id: actionErr }
        onExited: (code) => {
            if (code !== 0) root.error = actionErr.text.trim().split("\n").pop() || "Failed"
            root.pending = ""
            root.refresh()
        }
    }
    function _run(what, args) {
        if (root._action.running) return
        root.error = ""
        root.pending = what
        root._action.command = [root._script].concat(args)
        root._action.running = true
    }
}
