pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

// Screen Recording: the shell's view of scripts/screen-record.py, which does
// all the work (slurp, gpu-screen-recorder, the "saved" notification) in a
// detached process of its own -- the shell hot-reloads on every deploy, and a
// recorder owned by a QML Process would die with it, leaving an unplayable
// mp4. This only watches the script's state file and calls it: the
// keybinding (SUPER+SHIFT+R), the Control Center tile "record", the
// launcher's Controls and the bar's RecordingIndicator.
QtObject {
    id: root

    readonly property string script: Quickshell.env("HOME") + "/.config/quickshell/scripts/screen-record.py"

    // {pid (the script's supervisor), started (ms), file, target,
    // kind: "monitor"|"region", capture: "portal"|"kms", audio,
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
            property string format: "mp4"      // mp4 (H.264) | mkv (HEVC) | webm (AV1)
            property string quality: "very_high"
            property int fps: 60
            property bool cursor: true
            property string folder: ""         // "" = ~/Videos/Recordings
        }
    }
}
