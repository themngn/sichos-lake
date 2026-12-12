pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.Pipewire

// Screen Recording: the shell's view of scripts/screen-record.py, which does
// all the work (slurp, gpu-screen-recorder, the "saved" notification) in a
// detached process of its own -- the shell hot-reloads on every deploy, and a
// recorder owned by a QML Process would die with it, leaving an unplayable
// mp4. This only watches the script's state file and calls it: the
// keybindings (SUPER+R records at once, SUPER+SHIFT+R brings the
// recording bar up idle first), the Control Center tile "record", the
// launcher's Controls and the bar's RecordingIndicator.
QtObject {
    id: root

    readonly property string script: Quickshell.env("HOME") + "/.config/quickshell/scripts/screen-record.py"

    // {pid (the script's supervisor), started (ms), file, target,
    // kind: "monitor"|"region", capture: "portal"|"kms", audio, mic ("" =
    // the default source, else its node name), cursor, parts (the segment
    // folder),
    // rect: [x, y, w, h] (layout coords), controls: {monitor, x, y} | null,
    // border: {monitor, x, y, w, h} | null, paused, pausedAt, pausedTotal (ms)}
    // while recording, else null.
    property var state: null
    readonly property bool recording: root.state !== null
    readonly property bool paused: root.recording && !!root.state.paused
    property double _now: Date.now()
    readonly property int elapsed: {
        if (!root.recording) return 0
        const st = root.state
        const end = st.paused ? st.pausedAt : root._now
        return Math.max(0, Math.floor((end - st.started - (st.pausedTotal || 0)) / 1000))
    }
    // Nothing in the video may show it's recording. The border and pill
    // manage that themselves (no_screen_share + where the script puts them);
    // the bar can't carry the rule, so its dot hides on any bar inside the
    // recorded area. Whether a box -- a bar, in layout coordinates --
    // overlaps it:
    function covers(x, y, w, h) {
        const r = root.recording ? root.state.rect : null
        if (!r) return root.recording // unknown area: assume it's seen
        return x < r[0] + r[2] && r[0] < x + w && y < r[1] + r[3] && r[1] < y + h
    }
    readonly property var controls: root.recording ? root.state.controls || null : null
    readonly property var border: root.recording ? root.state.border || null : null
    readonly property bool micInRecording: root.recording && (root.state.audio === "mic" || root.state.audio === "both")
    readonly property string elapsedText: {
        const s = root.elapsed
        const h = Math.floor(s / 3600), m = Math.floor(s / 60) % 60, sec = s % 60
        return (h > 0 ? h + ":" + String(m).padStart(2, "0") : m) + ":" + String(sec).padStart(2, "0")
    }

    // Callers close their own popup first: slurp's overlay would come up
    // over the Control Center / launcher, and they'd be in the recording.
    function toggle() { Quickshell.execDetached([root.script, "toggle"]) }
    // Starts a recording on `where` (["--output", name] or ["--choose"]).
    // The card saves its choices into `settings` as they change; they're
    // passed as flags as well, so a start right after a change can't read a
    // screen-recording.json the JsonAdapter hasn't written yet.
    function startWith(where, opts) {
        const args = [root.script, "start"].concat(where)
        for (const k of ["audio", "mic", "format", "codec", "encoder", "quality", "bitrate", "fps", "cursor", "folder"])
            if (opts[k] !== undefined) args.push("--" + k, String(opts[k]))
        Quickshell.execDetached(args)
    }

    // What gsr will take (screen-record.py's normalized(), checked live):
    // the CPU encoder is H.264 only, WebM is AV1 only, a custom bitrate
    // isn't AV1. `changed` is the key
    // just picked, which wins; the others give way. Returns a new object.
    function fixed(o, changed) {
        const r = Object.assign({}, o)
        if (!r.codec) r.codec = ({ mp4: "h264", mkv: "hevc", webm: "av1" })[r.format] || "h264"
        if (changed === "encoder" && r.encoder === "cpu") r.codec = "h264"
        if (changed === "codec" && r.codec !== "h264") r.encoder = "gpu"
        if (changed === "format" && r.format === "webm") { r.codec = "av1"; r.encoder = "gpu" }
        // A set bitrate with AV1 isn't kept to on this GPU (VAAPI, 780M:
        // -bm cbr -q 4000/16000 both came out at ~2 Mbit/s, 40000 aborted
        // gsr with no moov); H.264/HEVC land at 95% of it. So Custom takes
        // HEVC, and AV1 goes back to a quality preset.
        if (changed === "quality" && r.quality === "custom" && r.codec === "av1") r.codec = "hevc"
        if (r.quality === "custom" && r.codec === "av1") r.quality = "very_high"
        if (r.encoder === "cpu") r.codec = "h264"
        if (r.format === "webm" && r.codec !== "av1") r.format = "mp4"
        return r
    }
    // Size of a custom (constant) bitrate: exact for the video, plus the
    // audio track's (gsr's defaults: AAC 160 kbps in MP4, Opus 128). Only
    // "custom" gets a number -- the presets are constant quality, their
    // rate follows what's on screen (screen-record.py's recorder_cmd).
    function audioKbps(audio, format) { return audio === "none" ? 0 : format === "mp4" ? 160 : 128 }
    function mbPerMin(kbps) { return kbps * 60 / 8 / 1000 }
    function rateText(kbps) {
        return (kbps >= 1000 ? (kbps / 1000).toFixed(kbps % 1000 ? 1 : 0) + " Mbit/s" : kbps + " kbit/s")
    }
    function sizeText(bytes) {
        return bytes >= 1e9 ? (bytes / 1e9).toFixed(2) + " GB" : bytes >= 1e6 ? (bytes / 1e6).toFixed(bytes >= 1e8 ? 0 : 1) + " MB"
            : Math.round(bytes / 1e3) + " KB"
    }
    readonly property var bitrateSteps: [2000, 4000, 6000, 8000, 12000, 16000, 20000, 30000, 40000, 60000]
    readonly property var codecLabels: ({ h264: "H.264", hevc: "HEVC", av1: "AV1" })

    // Microphones gsr can record, by the device names it takes for -a
    // (`--list-audio-devices`, minus the outputs' .monitor sources). Read
    // once and again on refreshMics() (the card does on opening).
    property var mics: []
    function refreshMics() { if (!root._micProc.running) root._micProc.running = true }
    property Process _micProc: Process {
        command: ["gpu-screen-recorder", "--list-audio-devices"]
        stdout: StdioCollector {
            onStreamFinished: root.mics = text.split("\n").map(l => {
                const i = l.indexOf("|")
                return i < 0 ? null : { value: l.slice(0, i), label: l.slice(i + 1) }
            }).filter(m => m && !m.value.startsWith("default_") && !m.value.endsWith(".monitor"))
        }
    }
    function micLabel(name) {
        if (!name) return "Default"
        const m = root.mics.find(x => x.value === name)
        return m ? m.label : name
    }
    function stop() { Quickshell.execDetached([root.script, "stop"]) }
    // The pill's live rows: a running portal recording takes the new
    // pointer / audio source / mic in a new segment (screen-record.py live).
    // Over KMS (regions) they only apply from the next recording.
    readonly property bool liveChanges: root.recording && root.state.capture === "portal"
    // `extra`: more keys in the same request (one request file: two calls
    // in a row would overwrite each other).
    function live(key, value, extra) {
        if (!root.liveChanges) return
        const args = [root.script, "live", "--" + key, String(value)]
        for (const k in (extra || {})) args.push("--" + k, String(extra[k]))
        Quickshell.execDetached(args)
    }
    // While a screenshot tool runs (screen-record.py without-ui, the Print
    // keys): the pill, frame and card are no_screen_share, which a
    // screencopy paints as black boxes, so they're hidden for it instead.
    property bool uiHidden: false
    property IpcHandler _ipc: IpcHandler {
        target: "screenrecord"
        // Whether anything was showing: without-ui only waits for the
        // layers to unmap when there were some.
        function hideUi(): bool {
            const shown = (root.recording || root.armed !== "") && !root.uiHidden
            root.uiHidden = true
            return shown
        }
        function showUi(): void { root.uiHidden = false }
    }

    // SUPER+SHIFT+R: the recording bar (RecordingControls.qml) comes up idle
    // on this monitor -- Record, the audio/camera buttons and the settings --
    // and the same bar turns into the status once the recording runs.
    // screen-record.py `options` calls this; while recording it stops instead.
    property string armed: ""
    property IpcHandler _optIpc: IpcHandler {
        target: "recordoptions"
        function open(screen: string): void {
            if (root.recording) root.stop()
            else { root.refreshMics(); root.armed = screen || (Quickshell.screens[0] ? Quickshell.screens[0].name : "") }
        }
        function close(): void { root.armed = "" }
    }
    // Record from the idle bar. "Choose" hides it first (slurp's overlay,
    // and a dragged region is recorded over KMS, which would see it); a
    // monitor recording keeps it up -- the same bar becomes the status.
    function recordFromBar(monitor) {
        if (_adapter.area === "ask") {
            root.armed = ""
            _choose.restart()
        } else {
            root.starting = true
            _startGuard.restart()
            root.startWith(["--output", monitor], root._optsNow())
        }
    }
    function _optsNow() {
        const s = _adapter
        return root.fixed({ audio: s.audio, mic: s.mic, format: s.format, codec: s.codec, encoder: s.encoder,
            quality: s.quality, bitrate: s.bitrate, fps: s.fps, cursor: s.cursor, folder: s.folder }, "")
    }
    property bool starting: false
    property Timer _choose: Timer { interval: 120; onTriggered: root.startWith(["--choose"], root._optsNow()) }
    // A start that never turned into a recording (an error): drop the bar.
    property Timer _startGuard: Timer { interval: 12000; onTriggered: { root.starting = false; if (!root.recording) root.armed = "" } }
    onRecordingChanged: {
        root.starting = false
        root.armed = ""
        root.muteDesktop = false
        root.muteMic = false
    }

    // The bar's Desktop / Mic buttons while recording: mute gsr's own capture
    // streams ("gsr-default_output" = desktop, the other "gsr-*" = the mic;
    // seen in wpctl status), so only the recording goes quiet -- the
    // speakers and the mic stay as they are for everything else. Works over
    // KMS too, and needs no new segment. A portal segment restart makes new
    // streams; the check below mutes those again.
    property bool muteDesktop: false
    property bool muteMic: false
    readonly property var gsrStreams: Pipewire.nodes.values.filter(n => n.isStream && (n.name || "").startsWith("gsr-"))
    property PwObjectTracker _gsrTracker: PwObjectTracker { objects: root.recording ? root.gsrStreams : [] }
    function _applyMutes() {
        for (const n of root.gsrStreams) {
            if (!n.audio) continue
            const want = n.name === "gsr-default_output" ? root.muteDesktop : root.muteMic
            if (n.audio.muted !== want) n.audio.muted = want
        }
    }
    onMuteDesktopChanged: root._applyMutes()
    onMuteMicChanged: root._applyMutes()
    onGsrStreamsChanged: root._applyMutes()
    property Timer _muteTick: Timer {
        interval: 1000
        repeat: true
        running: root.recording && (root.muteDesktop || root.muteMic)
        onTriggered: root._applyMutes()
    }
    readonly property bool desktopInRecording: root.recording && (root.state.audio === "desktop" || root.state.audio === "both")
    function pause() { Quickshell.execDetached([root.script, "pause"]) }

    // Settings, read by the script too (~/.config/quickshell/screen-recording.json).
    readonly property alias settings: _adapter
    readonly property string defaultFolder: (Quickshell.env("XDG_VIDEOS_DIR") || Quickshell.env("HOME") + "/Videos") + "/Recordings"
    // The folder actually written to: the setting, ~ expanded the way the
    // script does it, or the default.
    readonly property string folder: (_adapter.folder || root.defaultFolder).replace(/^~(?=\/|$)/, Quickshell.env("HOME"))
    readonly property var audioLabels: ({ none: "No audio", desktop: "Desktop audio", mic: "Microphone", both: "Desktop + mic" })

    property Timer _tick: Timer {
        interval: 1000
        repeat: true
        running: root.recording && !root.paused
        onTriggered: root._now = Date.now()
    }

    property FileView _state: FileView {
        path: (Quickshell.env("XDG_RUNTIME_DIR") || "/run/user/1000") + "/sichos-recording.json"
        watchChanges: true
        printErrors: false
        // The script writes it with a rename and removes it when the
        // recorder exits; FileView follows both (checked in a throwaway
        // instance: create, delete and re-create all fire).
        onFileChanged: reload()
        onLoaded: {
            try {
                const s = JSON.parse(text())
                root._now = Date.now()
                root.state = s && s.started ? s : null
            } catch (e) { root.state = null }
        }
        onLoadFailed: root.state = null
    }

    property FileView _file: FileView {
        path: Quickshell.env("HOME") + "/.config/quickshell/screen-recording.json"
        printErrors: false
        onAdapterUpdated: writeAdapter()
        adapter: JsonAdapter {
            id: _adapter
            // "screen": the monitor under the pointer, at once; "ask": slurp
            // (click a monitor or drag a region).
            property string area: "screen"
            property string audio: "desktop"   // none | desktop | mic | both
            property string format: "mp4"      // mp4 | mkv | webm
            // "" = the format's own (mp4 H.264, mkv HEVC, webm AV1)
            property string codec: ""          // h264 | hevc | av1
            property string encoder: "gpu"     // gpu (VAAPI) | cpu (H.264 only)
            property string mic: ""            // "" = default source, else a gsr device name
            property string quality: "very_high" // medium | high | very_high | ultra | custom (= bitrate)
            property int bitrate: 12000          // kbps, constant bitrate, for "custom"
            property bool showOptions: false     // the bar's "More options" open
            // The webcam overlay (RecordingCamera.qml) in the corner of what's
            // recorded; the bar's camera button.
            property bool camera: false
            // Where it jumps when the pointer reaches it: between the two
            // corners of an edge ("bottom", "top", "left", "right") or a
            // diagonal ("diag1" top-left/bottom-right, "diag2" top-right/
            // bottom-left); the camera button's hover menu.
            property string cameraJump: "bottom"
            // The bar at the bottom of the screen instead of the top (its
            // up/down button). Only where it sits on the recorded monitor.
            property bool barBottom: false
            property int fps: 60
            property bool cursor: true
            property string folder: ""         // "" = ~/Videos/Recordings
        }
    }
}
