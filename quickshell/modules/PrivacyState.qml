pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.Pipewire

// What's using the microphone, a camera or the screen right now, for the
// bar's privacy indicator (PrivacyIndicator.qml). One instance for every
// bar: one PipeWire tracker, one camera watcher. Each list holds one entry
// per app, {name, icon, detail, nodes}, `nodes` being that app's PipeWire
// streams (the mic ones carry per-app mute; empty for a camera holder seen
// only in /proc).
//
// All event-driven: PipeWire nodes and links come and go through
// Quickshell.Services.Pipewire, cameras through scripts/camera-users.py
// (inotify on /dev/video*). Nothing polls.
QtObject {
    id: root

    readonly property var micApps: root._micApps()
    readonly property var cameraApps: root._cameraApps()
    readonly property var screenApps: root._screenApps()
    readonly property bool micInUse: root.micApps.length > 0
    readonly property bool cameraInUse: root.cameraApps.length > 0
    readonly property bool screenInUse: root.screenApps.length > 0
    readonly property bool anyInUse: root.micInUse || root.cameraInUse || root.screenInUse

    // ── PipeWire ──
    // Capture streams and every video node (cameras, xdph's screencast
    // streams, apps reading either), plus the links touching them. Only
    // these are tracked, always: a handful of objects, not AudioInfo's
    // everything-while-the-card-is-open. Without a tracker a node's
    // properties stay empty and a link group reads Unlinked forever (seen
    // live: every link Unlinked, a playing VLC's too).
    readonly property var _audioIn: Pipewire.nodes.values.filter(n => n.isStream
        && (n.type & PwNodeType.AudioInStream) === PwNodeType.AudioInStream)
    readonly property var _video: Pipewire.nodes.values.filter(n =>
        (n.type & PwNodeType.Video) === PwNodeType.Video)
    readonly property var _links: Pipewire.linkGroups.values.filter(g =>
        root._audioIn.includes(g.target) || root._video.includes(g.source) || root._video.includes(g.target))
    property PwObjectTracker _tracker: PwObjectTracker {
        // The links' far ends too: a mic's description and bus (for its
        // short name) are properties as well, and an app reading a camera
        // or screencast is a Stream/Input/Video node, which Quickshell types
        // as Untracked (seen live), so only its links find it.
        objects: root._audioIn.concat(root._video, root._links,
            root._links.map(g => g.source).filter(n => n && !root._video.includes(n)),
            root._links.map(g => g.target).filter(n => n && !root._video.includes(n) && !root._audioIn.includes(n)))
    }

    function _props(n) { return (n && n.properties) || {} }

    // EasyEffects runs its own capture streams on the real mic all session
    // when it processes input; apps then record from its virtual source,
    // and those count. Excluded by name -- EasyEffects isn't installed here,
    // so these keys come from its source (node names "ee_soe_*"/"ee_sie_*",
    // application.id com.github.wwmm.easyeffects), not a live check.
    // Loopbacks (module-loopback, filter-chain) are plumbing, not apps.
    function _isHelper(n) {
        const p = root._props(n)
        const name = (n.name || "").toLowerCase()
        const app = (p["application.id"] || p["application.name"] || "").toLowerCase()
        const bin = (p["application.process.binary"] || "").toLowerCase()
        return name.startsWith("ee_") || name.startsWith("easyeffects") || app.indexOf("easyeffects") !== -1
            || bin === "easyeffects" || name.indexOf("loopback") !== -1 || p["node.group"] === "filter-chain"
            || AudioInfo._isOwn(n)
    }

    // A capture stream is mic use only when what feeds it is a real source:
    // gpu-screen-recorder's "gsr-default_output" records the headset's
    // *monitor* (seen live), i.e. desktop audio, and its link group's
    // source is the sink. A stream recording another app's stream (OBS
    // application capture) isn't the mic either. Not yet linked counts, so
    // a just-started recording shows at once; linked but never Active is a
    // corked/paused stream.
    function _isMicCapture(n) {
        const p = root._props(n)
        if (p["stream.capture.sink"] === "true" || (p["target.object"] || "").endsWith(".monitor")) return false
        if (p["pulse.corked"] === "true") return false
        const groups = root._links.filter(g => g.target === n)
        if (groups.some(g => !g.source || g.source.isSink || g.source.isStream)) return false
        return groups.length === 0 || groups.some(g => g.state === PwLinkState.Active)
    }

    function _micApps() {
        const nodes = root._audioIn.filter(n => !root._isHelper(n) && root._isMicCapture(n))
        return root._group(nodes, n => {
            const src = root._links.find(g => g.target === n)
            return src && src.source ? AudioInfo.shortName(src.source) : ""
        })
    }

    // One entry per app name; `detail` from the app's first node.
    function _group(nodes, detailFn) {
        const out = []
        for (const n of nodes) {
            const name = AudioInfo._appName(n)
            const e = out.find(o => o.name === name)
            if (e) { e.nodes.push(n); continue }
            out.push({ name: name, icon: AudioInfo._appIcon(n), detail: detailFn ? detailFn(n) : "", nodes: [n] })
        }
        return out
    }

    // A screencast is a Video/Source node of xdg-desktop-portal-hyprland's,
    // named after it (seen live with a portal share running; the
    // "xdph-streaming-" in the binary's strings is the stream's name, not
    // the node's). It exists for the whole session; the apps reading it are
    // its links' targets.
    function _isScreencast(n) {
        const name = n.name || ""
        return name === "xdg-desktop-portal-hyprland" || name.startsWith("xdph-streaming")
            || root._props(n)["application.process.binary"] === "xdg-desktop-portal-hyprland"
    }
    readonly property var _screencasts: root._video.filter(n => root._isScreencast(n))
    // A camera as PipeWire sees it: a v4l2/libcamera device node.
    function _isCameraNode(n) {
        const api = root._props(n)["device.api"] || ""
        const name = n.name || ""
        return !root._isScreencast(n) && (api === "v4l2" || api === "libcamera"
            || name.startsWith("v4l2_input") || name.startsWith("libcamera_input"))
    }

    function _consumers(src) {
        return root._links.filter(g => g.source === src && g.target && !AudioInfo._isOwn(g.target))
            .map(g => g.target)
    }

    function _screenApps() {
        const out = []
        // Screen Recording's own workspace capture (ScreenRecord.qml, the
        // portal path): gpu-screen-recorder reading xdph. The recorded bar is
        // in that video and the recording has its own red frame and pill, so
        // it isn't a share to flag; any other reader still is. Its segments
        // restart on every workspace switch -- the reader-less "Starting"
        // moment in between is ours too.
        const ownRec = ScreenRecord.recording && ScreenRecord.state.capture === "portal"
        for (const s of root._screencasts) {
            // By the name the pill would show (AudioInfo._appName: its
            // application.name, else the node's name): checked live, the
            // reader's application.* keys weren't there when it showed up.
            const readers = root._consumers(s).filter(r =>
                !(ownRec && AudioInfo._appName(r) === "gpu-screen-recorder"))
            if (readers.length === 0) {
                if (ownRec) continue
                // Picked but nobody's reading yet (or a reader we can't
                // see): still a live share.
                if (!out.some(o => o.nodes.length === 0))
                    out.push({ name: "Screen share", icon: "", detail: "Starting", nodes: [] })
                continue
            }
            for (const e of root._group(readers, () => "Sharing your screen"))
                if (!out.some(o => o.name === e.name)) out.push(e)
        }
        return out
    }

    function _cameraApps() {
        const out = []
        // Apps reading a camera through PipeWire: the stream names the app.
        for (const cam of root._video.filter(n => root._isCameraNode(n))) {
            const readers = root._consumers(cam).filter(r =>
                root._links.some(g => g.source === cam && g.target === r && g.state === PwLinkState.Active))
            for (const e of root._group(readers, () => cam.description || "Camera"))
                if (!out.some(o => o.name === e.name)) out.push(e)
        }
        // Apps with the device itself open. PipeWire/WirePlumber holding it
        // is the case above; listed on their own only when no stream
        // explains it.
        for (const h of root._holders) {
            const viaPw = h.comm === "pipewire" || h.comm === "wireplumber"
            if (viaPw && out.length > 0) continue
            const cls = viaPw ? "" : (h.exe || h.comm)
            const name = viaPw ? "Camera" : DesktopIcons.nameForClass(cls)
            if (out.some(o => o.name === name)) continue
            // "USB2.0 FHD UVC WebCam: USB2.0 F": the part before the colon.
            out.push({ name: name, icon: root._iconFor(cls), detail: (h.card || "").split(": ")[0],
                nodes: [], pid: h.pid })
        }
        return out
    }

    // A process's icon, "" for none: iconPathForClass falls back to
    // application-x-executable, which this icon theme lacks -- it drew the
    // missing-icon checkerboard for ffmpeg. PageRow shows its glyph instead.
    function _iconFor(cls) {
        if (!cls) return ""
        const name = DesktopIcons.iconNameForClass(cls)
        if (name.startsWith("/")) return "file://" + name
        return Quickshell.iconPath(name, true) || ""
    }

    // ── Cameras opened directly (/dev/video*) ──
    property var _holders: []
    property Process _cameraWatch: Process {
        running: true
        command: ["python3", Quickshell.env("HOME") + "/.config/quickshell/scripts/camera-users.py"]
        stdout: SplitParser {
            onRead: (line) => {
                try { root._holders = JSON.parse(line).holders || [] } catch (e) {}
            }
        }
        // It only exits if something's badly wrong (no inotify); retry
        // slowly rather than spin.
        onExited: _cameraRestart.start()
    }
    property Timer _cameraRestart: Timer {
        interval: 30000
        onTriggered: root._cameraWatch.running = true
    }

    // ── Actions ──
    readonly property var micSource: Pipewire.defaultAudioSource
    readonly property bool micMuted: !!(root.micSource && root.micSource.audio && root.micSource.audio.muted)
    // The same PipeWire object MicMuteToggle and the XF86AudioMicMute key
    // drive, so all three always agree.
    function toggleMicMute() {
        if (root.micSource && root.micSource.audio) root.micSource.audio.muted = !root.micSource.audio.muted
    }
    function appMuted(app) {
        return app.nodes.length > 0 && app.nodes.every(n => n.audio && n.audio.muted)
    }
    function setAppMuted(app, muted) {
        for (const n of app.nodes) if (n.audio) n.audio.muted = muted
    }

    // Ends every screencast. Restarting xdg-desktop-portal-hyprland drops
    // its PipeWire streams and the portal sessions with them; apps see the
    // share end exactly as if they'd stopped it (browsers drop their
    // "sharing" bar). The unit is D-Bus activated, so the next share starts
    // it again. A per-app stop doesn't exist: the portal only lets the app
    // that opened a session close it, and nothing outside PipeWire's own
    // tools (pw-cli, not installed) can destroy another client's node.
    function stopScreenSharing() {
        Quickshell.execDetached(["systemctl", "--user", "restart", "xdg-desktop-portal-hyprland.service"])
    }
}
