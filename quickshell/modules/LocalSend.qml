pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland

// Drop-to-send over LocalSend. Dragging a file onto the bar (Bar.qml's
// DropArea) opens the drop shelf (LocalSendDrop.qml) under it on that monitor
// and starts looking for devices right away; drop files there (or on the
// bar), pick a device, and scripts/localsend.py sends them with the
// LocalSend protocol -- the LocalSend app doesn't have to run (it's only
// needed to *receive*). Wayland tells no one else that a drag started, so a
// drag reaching the bar is the earliest moment the shell can know.
//
// IPC: `quickshell ipc call localsend open|close` (open = the shelf on the
// focused monitor, for dropping into without the bar first).
QtObject {
    id: root

    // "" (closed), "drag" (a drag is over the bar/shelf, nothing dropped yet),
    // "staged" (files picked, choose a device), "waiting" (the other end
    // hasn't accepted yet), "sending", "done", "error".
    property string phase: ""
    property string screenName: ""
    // [{ path, name }]
    property var files: []
    // [{ id, ip, port, protocol, alias, model, type }] -- the last list is
    // kept between openings so the shelf isn't empty while it searches again.
    property var devices: []
    property bool discovering: false
    property var target: null
    property double sent: 0
    property double total: 0
    property string error: ""
    // A drag is over the bar or the shelf on some screen (enter/leave counts
    // from both, so moving bar -> shelf doesn't look like leaving).
    property int _dragOver: 0

    readonly property bool shown: phase !== ""
    readonly property bool busy: phase === "waiting" || phase === "sending"

    function _script() { return Quickshell.env("HOME") + "/.config/quickshell/scripts/localsend.py" }

    // Collapsed: the card is folded into its bar indicator
    // (LocalSendIndicator.qml, right of the clock), which shows the state;
    // hovering or clicking that opens the card again, as does a new drag.
    // It folds by itself 300 ms after the pointer (or a drag) leaves it.
    property bool collapsed: false
    property bool barHover: false
    // Only once the pointer (or a drag) has been on it: opened from the
    // tile or IPC with the pointer elsewhere, it would fold at once.
    property bool _armed: false
    onHoverChanged: if (root.hover) root._armed = true
    // A hidden card gets no hover-leave of its own.
    onCollapsedChanged: if (root.collapsed) root.hover = false
    onBarHoverChanged: if (root.barHover && root.visibleNow && root.phase !== "done") root.collapsed = false
    // Just dropped: the pointer is back over the card, but its hover only
    // registers once the compositor hands the pointer back after the drag.
    property bool _settling: false
    property Timer _settle: Timer { interval: 600; onTriggered: root._settling = false }
    property Timer _autoCollapse: Timer {
        interval: 300
        running: root.visibleNow && !root.collapsed && !root.hover && !root.barHover
            && root._dragOver === 0 && !root._settling && root._armed
        onTriggered: root.collapsed = true
    }

    // --- drag tracking ------------------------------------------------------
    // Once open, the shelf stays until a send starts or its close button:
    // no hiding when the drag leaves or on a click elsewhere, so files can
    // be gathered from several places.
    function dragEnter(screen) {
        root._dragOver++
        root._armed = true
        root.collapsed = root.busy  // a running transfer stays folded
        if (root.phase === "" || root.phase === "done" || root.phase === "error") {
            root.files = []
            root.phase = "drag"
            root.error = ""
            root._closed = false
            root.screenName = screen
            root.discover()
        } else if (!root.busy) {
            root.screenName = screen
        }
    }
    function dragExit() { root._dragOver = Math.max(0, root._dragOver - 1) }
    // Dropped files (url strings). Only local files: a link dragged from a
    // browser has no path to send.
    function addUrls(urls) {
        root._dragOver = 0
        root._settling = true
        _settle.restart()
        const have = root.files.map(f => f.path)
        const add = []
        for (const u of urls) {
            const s = String(u)
            if (!s.startsWith("file://")) continue
            const path = decodeURIComponent(s.slice(7))
            if (have.indexOf(path) >= 0) continue
            add.push({ path: path, name: path.slice(path.lastIndexOf("/") + 1) })
        }
        if (add.length) root.files = root.files.concat(add)
        if (root.busy) return
        if (root.files.length) root.phase = "staged"
    }

    function removeFile(path) {
        root.files = root.files.filter(f => f.path !== path)
        if (!root.files.length && root.phase === "staged") root.phase = "drag"
    }

    function open() {
        root.screenName = Hyprland.focusedMonitor ? Hyprland.focusedMonitor.name : ""
        root._closed = false
        root.collapsed = false
        root._armed = false
        if (root.phase === "") root.phase = root.files.length ? "staged" : "drag"
        root.discover()
    }
    function toggleCollapsed() { root.collapsed = !root.collapsed }
    // Close the shelf. A transfer keeps going in the background and ends in
    // a notification instead.
    function close() {
        root.collapsed = false
        root._dragOver = 0
        if (root.busy) { root._closed = true; return }
        root.phase = ""
        root.files = []
        root.error = ""
    }
    property bool _closed: false
    readonly property bool visibleNow: root.shown && !root._closed

    // --- discovery ----------------------------------------------------------
    function discover() {
        if (_disc.running) return
        root.discovering = true
        root._found = []
        _disc.running = true
    }
    property var _found: []
    property var _seen: ({})
    property Process _disc: Process {
        command: [root._script(), "discover", "4"]
        stdout: SplitParser {
            onRead: line => {
                let d
                try { d = JSON.parse(line) } catch (e) { return }
                if (d.done) return
                root._found = root._found.concat([d])
                // Merge as they come: new ones show at once, known ones update.
                const list = root.devices.filter(x => x.id !== d.id)
                list.push(d)
                list.sort((a, b) => a.alias.localeCompare(b.alias))
                root.devices = list
            }
        }
        onExited: {
            root.discovering = false
            // A device stays listed until it has been missing for a while:
            // one missed round (a phone's Wi-Fi napping) shouldn't make the
            // row jump away under the pointer.
            const now = Date.now()
            for (const d of root._found) root._seen[d.id] = now
            root.devices = root.devices.filter(d => now - (root._seen[d.id] || 0) < 20000)
        }
    }
    // Keep looking while the shelf is open and idle: phones that open
    // LocalSend a bit later still show up.
    property Timer _rescan: Timer {
        interval: 6000
        repeat: true
        running: root.visibleNow && (root.phase === "drag" || root.phase === "staged")
        onTriggered: root.discover()
    }

    // --- sending ------------------------------------------------------------
    function send(dev) {
        if (root.busy || !root.files.length) return
        root.target = dev
        root.error = ""
        root.sent = 0
        root.total = 0
        root.phase = "waiting"
        root._closed = false
        root.collapsed = true  // out of the way; the bar indicator shows progress
        _send.command = [root._script(), "send", dev.ip, String(dev.port), dev.protocol].concat(root.files.map(f => f.path))
        _send.running = true
    }
    function cancel() {
        if (_send.running) _send.signal(15)
    }
    property string _lastResult: ""
    property Process _send: Process {
        stdout: SplitParser {
            onRead: line => {
                let d
                try { d = JSON.parse(line) } catch (e) { return }
                if (d.error) {
                    root.error = d.error
                    root._lastResult = "error"
                } else if (d.status === "waiting") {
                    root.total = d.total || 0
                    root.phase = "waiting"
                } else if (d.status === "sending") {
                    root.phase = "sending"
                    root.sent = d.sent
                    root.total = d.total
                } else if (d.status === "done") {
                    root.sent = root.total
                    root._lastResult = "done"
                }
            }
        }
        onExited: {
            const ok = root._lastResult === "done"
            const cancelled = root.error === "cancelled"
            root._lastResult = ""
            if (root._closed) {
                // Shelf was closed mid-transfer: say how it ended.
                root._closed = false
                if (!cancelled)
                    Quickshell.execDetached(["notify-send", "-a", "LocalSend", "-i", ok ? "document-send" : "dialog-error",
                        ok ? "Sent to " + root.target.alias : "Couldn't send to " + root.target.alias,
                        ok ? root._filesText() : root.error])
                root.phase = ""
                root.files = []
                return
            }
            // Cancelled: nothing left to show.
            if (cancelled) { root.error = ""; root.phase = ""; root.close(); return }
            root.phase = ok ? "done" : "error"
            // Sent: the card stays folded, the bar indicator shows a check
            // for a moment (_doneClose). Failed: open, to say what went wrong.
            root.collapsed = ok
        }
    }
    function _filesText() {
        return root.files.length === 1 ? root.files[0].name : root.files.length + " files"
    }
    property bool hover: false
    property Timer _doneClose: Timer {
        interval: 1500
        running: root.phase === "done"
        onTriggered: root.close()
    }


    // --- receiving ----------------------------------------------------------
    // While on, `localsend.py serve` runs: this PC shows up in other devices'
    // LocalSend as hostname, and what they send asks first (the request card,
    // LocalSendDrop.qml), then lands in Downloads. The LocalSend app can't run
    // at the same time (one port); if it holds it, `receiveError` = "port".
    readonly property bool receiveEnabled: _cfg.receive
    function setReceive(on) { _cfg.receive = on; root.receiveError = "" }
    property bool receiving: false   // server up
    readonly property bool _wantSrv: root.receiveEnabled && root.receiveError === ""
    on_WantSrvChanged: _srv.running = root._wantSrv
    Component.onCompleted: _srv.running = root._wantSrv
    property string receiveError: ""
    property string alias: ""
    readonly property string folder: _cfg.folder || (Quickshell.env("HOME") + "/Downloads")

    // The incoming transfer: rphase "" | "request" | "receiving" | "done" |
    // "text" | "failed". `incoming` = {id, alias, type, files, total} or, for
    // a text message, {alias, type, text}.
    property string rphase: ""
    property var incoming: null
    property double rreceived: 0
    property var rpaths: []
    property string rscreen: ""
    property string rerror: ""
    property bool rhover: false

    function accept() { if (root.rphase === "request") { _srv.write("accept " + root.incoming.id + "\n"); root.rphase = "receiving"; root.rreceived = 0 } }
    function decline() { if (root.rphase === "request") _srv.write("decline " + root.incoming.id + "\n"); root.rphase = "" }
    function cancelReceive() { if (root.rphase === "receiving") _srv.write("cancel " + root.incoming.id + "\n"); root.rphase = "" }
    function dismissIncoming() { root.rphase = "" }
    function openReceived() {
        if (root.rpaths.length === 1) Quickshell.execDetached(["xdg-open", root.rpaths[0]])
        else root.showReceived()
        root.rphase = ""
    }
    // Opens the folder with the file selected (Nautilus' ShowItems over
    // D-Bus -- `inode/directory`'s default handler can be anything).
    function showReceived() {
        const uris = root.rpaths.map(p => "file://" + p)
        if (!uris.length) uris.push("file://" + root.folder)
        Quickshell.execDetached(["gdbus", "call", "--session", "--dest", "org.freedesktop.FileManager1",
            "--object-path", "/org/freedesktop/FileManager1", "--method", "org.freedesktop.FileManager1.ShowItems",
            "[" + uris.map(u => "'" + u.replace(/'/g, "\\'") + "'").join(",") + "]", ""])
        root.rphase = ""
    }
    function copyText() {
        if (root.incoming && root.incoming.text) Quickshell.execDetached(["wl-copy", "--", root.incoming.text])
        root.rphase = ""
    }
    // --- trusted devices ------------------------------------------------------
    readonly property var trusted: _cfg.trusted
    function isTrusted(id) { return !!id && root.trusted.some(t => t.id === id) }
    function trust(id, alias) {
        if (!id || root.isTrusted(id)) return
        _cfg.trusted = root.trusted.concat([{ id: id, alias: alias }])
    }
    function untrust(id) { _cfg.trusted = root.trusted.filter(t => t.id !== id) }
    function toggleTrust(id, alias) { root.isTrusted(id) ? root.untrust(id) : root.trust(id, alias) }
    // Accept this one and every later one from the same device.
    function acceptAlways() {
        if (root.rphase !== "request" || !root.incoming.fp) return
        root.trust(root.incoming.fp, root.incoming.alias)
        root.accept()
    }
    // The device list plus trusted devices that aren't nearby right now
    // (offline: true), so trust can still be taken back.
    readonly property var deviceRows: {
        const ids = root.devices.map(d => d.id)
        return root.devices.concat(root.trusted.filter(t => ids.indexOf(t.id) < 0)
            .map(t => ({ id: t.id, alias: t.alias, type: "desktop", model: "", ip: "", offline: true })))
    }

    function _focusedName() { return Hyprland.focusedMonitor ? Hyprland.focusedMonitor.name : "" }

    // A device heard by the server (it announced itself, or registered with
    // us) goes into the device list right away, shelf open or not.
    function _peer(d) {
        const list = root.devices.filter(x => x.id !== d.id)
        list.push({ id: d.id, ip: d.ip, port: d.port, protocol: d.protocol, alias: d.alias, model: d.model, type: d.type })
        list.sort((a, b) => a.alias.localeCompare(b.alias))
        root._seen[d.id] = Date.now()
        root.devices = list
    }

    property Process _srv: Process {
        command: [root._script(), "serve", root.folder]
        // Started/stopped from _wantSrv (not bound: the retry timer sets it).
        stdinEnabled: true
        stdout: SplitParser {
            onRead: line => {
                let e
                try { e = JSON.parse(line) } catch (x) { return }
                switch (e.event) {
                case "ready": root.receiving = true; root.alias = e.alias; break
                case "error": root.receiveError = e.error; break
                case "peer": root._peer(e); break
                case "request":
                    root.incoming = e
                    root.rreceived = 0
                    root.rpaths = []
                    root.rerror = ""
                    root.rscreen = root._focusedName()
                    // A trusted sender was already accepted by the server.
                    root.rphase = e.trusted ? "receiving" : "request"
                    break
                case "text":
                    root.incoming = e
                    root.rscreen = root._focusedName()
                    root.rphase = "text"
                    break
                case "progress":
                    if (root.incoming && e.id === root.incoming.id) { root.rreceived = e.received; if (root.rphase !== "") root.rphase = "receiving" }
                    break
                case "done":
                    if (!root.incoming || e.id !== root.incoming.id) break
                    root.rpaths = e.paths
                    root.rreceived = root.incoming.total
                    // Card dismissed while it ran: a notification says it's there.
                    if (root.rphase === "") Quickshell.execDetached(["notify-send", "-a", "LocalSend", "-i", "document-save",
                        "Received from " + root.incoming.alias,
                        e.paths.length === 1 ? e.paths[0].slice(e.paths[0].lastIndexOf("/") + 1) : e.paths.length + " files in Downloads"])
                    else root.rphase = "done"
                    break
                case "cancelled":
                    if (root.incoming && e.id === root.incoming.id && root.rphase !== "") { root.rerror = root.incoming.alias + " cancelled"; root.rphase = "failed" }
                    break
                case "expired":
                    if (root.incoming && e.id === root.incoming.id && root.rphase === "request") root.rphase = ""
                    break
                }
            }
        }
        onExited: {
            root.receiving = false
            if (root._wantSrv) _srvRetry.restart()
        }
    }
    // Crashed / port busy: try again now and then (the LocalSend app may
    // have been closed since).
    property Timer _srvRetry: Timer {
        interval: 5000
        onTriggered: _srv.running = root._wantSrv
    }
    property Timer _portRetry: Timer {
        interval: 30000
        repeat: true
        running: root.receiveEnabled && root.receiveError === "port"
        onTriggered: root.receiveError = ""
    }
    // Received / failed / a message: the card goes after a while unless hovered.
    property Timer _rclose: Timer {
        interval: root.rphase === "text" ? 20000 : 8000
        running: (root.rphase === "done" || root.rphase === "failed" || root.rphase === "text") && !root.rhover
        onTriggered: root.rphase = ""
    }

    property FileView _cfgFile: FileView {
        path: Quickshell.env("HOME") + "/.config/quickshell/localsend.json"
        printErrors: false
        onAdapterUpdated: writeAdapter()
        adapter: JsonAdapter {
            id: _cfg
            property bool receive: true
            property string folder: ""
            // [{id, alias}]: senders accepted without asking. `id` is the
            // SHA-256 of the device's certificate; localsend.py checks it
            // against the certificate the sender actually connects with.
            property var trusted: []
        }
    }

    property IpcHandler _ipc: IpcHandler {
        target: "localsend"
        function open(): void { root.open() }
        function close(): void { root.close() }
        function collapse(): void { root.toggleCollapsed() }
        function receive(on: bool): void { root.setReceive(on) }
        function accept(): void { root.accept() }
        function decline(): void { root.decline() }
        // For checking from a terminal: phase, screen, devices.
        function state(): string { return JSON.stringify({ phase: root.phase, screen: root.screenName, shown: root.visibleNow, files: root.files.length, devices: root.devices, receiving: root.receiving, receiveError: root.receiveError, rphase: root.rphase }) }
    }
}
