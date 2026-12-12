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

    // {pid, started (ms), file, target, kind: "monitor"|"region", audio}
    // while recording, else null.
    property var state: null
    readonly property bool recording: root.state !== null
    property double _now: Date.now()
    readonly property int elapsed: root.recording ? Math.max(0, Math.floor((root._now - root.state.started) / 1000)) : 0
    readonly property string elapsedText: {
        const s = root.elapsed
        const h = Math.floor(s / 3600), m = Math.floor(s / 60) % 60, sec = s % 60
        return (h > 0 ? h + ":" + String(m).padStart(2, "0") : m) + ":" + String(sec).padStart(2, "0")
    }

    // Callers close their own popup first: slurp's overlay would come up
    // over the Control Center / launcher, and they'd be in the recording.
    function toggle() { Quickshell.execDetached([root.script, "toggle"]) }
    function stop() { Quickshell.execDetached([root.script, "stop"]) }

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
        running: root.recording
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
            // "ask": slurp (click a monitor or drag a region); "screen": the focused monitor.
            property string area: "ask"
            property string audio: "desktop"   // none | desktop | mic | both
            property string format: "mp4"      // mp4 (H.264) | mkv (HEVC) | webm (AV1)
            property string quality: "very_high"
            property int fps: 60
            property bool cursor: true
            property string folder: ""         // "" = ~/Videos/Recordings
        }
    }
}
