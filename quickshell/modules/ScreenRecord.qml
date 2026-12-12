pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

// Screen Recording: the shell's view of scripts/screen-record.py, which does
// all the work (slurp, gpu-screen-recorder, the "saved" notification) in a
// detached process of its own -- the shell hot-reloads on every deploy, and a
// recorder owned by a QML Process would die with it, leaving an unplayable
// mp4. This only watches the script's state file and calls it: the
// keybindings (SUPER+R records at once, SUPER+SHIFT+R opens the
// RecordingOptions card first), the Control Center tile "record", the
// launcher's Controls and the bar's RecordingIndicator.
QtObject {
    id: root

    readonly property string script: Quickshell.env("HOME") + "/.config/quickshell/scripts/screen-record.py"

    // {pid (the script's supervisor), started (ms), file, target,
    // kind: "monitor"|"region", capture: "portal"|"kms", audio, mic ("" =
    // the default source, else its node name),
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
    // One recording with `opts` ({audio, mic, format, codec, encoder,
    // quality, fps} -- the card's choices) over the saved settings; `where`
    // is ["--output", name] or ["--choose"].
    function startWith(where, opts) {
        const args = [root.script, "start"].concat(where)
        for (const k of ["audio", "mic", "format", "codec", "encoder", "quality", "fps"])
            if (opts[k] !== undefined) args.push("--" + k, String(opts[k]))
        Quickshell.execDetached(args)
    }

    // What gsr will take (screen-record.py's normalized(), checked live):
    // the CPU encoder is H.264 only, WebM is AV1 only. `changed` is the key
    // just picked, which wins; the others give way. Returns a new object.
    function fixed(o, changed) {
        const r = Object.assign({}, o)
        if (!r.codec) r.codec = ({ mp4: "h264", mkv: "hevc", webm: "av1" })[r.format] || "h264"
        if (changed === "encoder" && r.encoder === "cpu") r.codec = "h264"
        if (changed === "codec" && r.codec !== "h264") r.encoder = "gpu"
        if (changed === "format" && r.format === "webm") { r.codec = "av1"; r.encoder = "gpu" }
        if (r.encoder === "cpu") r.codec = "h264"
        if (r.format === "webm" && r.codec !== "av1") r.format = "mp4"
        return r
    }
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
            property string quality: "very_high"
            property int fps: 60
            property bool cursor: true
            property string folder: ""         // "" = ~/Videos/Recordings
        }
    }
}
