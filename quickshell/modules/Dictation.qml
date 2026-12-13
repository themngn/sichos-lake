pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

// Dictation: the shell's view of scripts/dictation.py, which does all the
// work (recording, Whisper, typing) in a detached daemon of its own -- the
// shell hot-reloads on every deploy, and the model takes a second or two to
// load. This only watches the daemon's state file and calls the script: the
// keybinding (SUPER+H, hold or tap), Settings > Apps > Dictation, the
// launcher's Controls and the overlay (DictationOSD.qml).
QtObject {
    id: root

    readonly property string script: Quickshell.env("HOME") + "/.config/quickshell/scripts/dictation.py"

    // dictation.py's STATE: {pid, phase: idle|listening|transcribing|done|
    // error|setup, level 0..1, started (ms), latched, text, lang, message,
    // progress (0..1, -1 = unknown), model}, or null with no daemon.
    property var state: null
    readonly property string phase: root.state ? root.state.phase || "idle" : "idle"
    readonly property bool listening: root.phase === "listening"
    readonly property bool busy: root.phase === "listening" || root.phase === "transcribing" || root.phase === "setup"
    readonly property real level: root.listening ? root.state.level || 0 : 0

    function toggle() { Quickshell.execDetached([root.script, "toggle"]) }
    function cancel() { Quickshell.execDetached([root.script, "cancel"]) }
    function setup(model) { Quickshell.execDetached([root.script, "setup", model || root.settings.model]) }
    function remove(model) {
        root._removeProc.command = [root.script, "remove", model]
        root._removeProc.running = true
    }

    // `dictation.py info`: {engine, python, setup, models: {name: bytes on
    // disk, 0 = not downloaded}}. Read by refreshInfo() (the Settings page,
    // on showing and after setup / remove).
    property var info: null
    function refreshInfo() { if (!root._infoProc.running) root._infoProc.running = true }
    readonly property bool ready: !!(root.info && root.info.engine && root.info.models[root.settings.model] > 0)
    property Process _infoProc: Process {
        command: [root.script, "info"]
        stdout: StdioCollector { onStreamFinished: { try { root.info = JSON.parse(text) } catch (e) {} } }
    }
    property Process _removeProc: Process { onExited: root.refreshInfo() }
    onPhaseChanged: if (root.phase === "done" || root.phase === "idle") root.refreshInfo()

    // Model sizes, as offered (measured on the 780M laptop's CPU, int8,
    // 7-11 s of real speech: see dictation.py's header).
    readonly property var models: [
        { value: "base", label: "Base", note: "150 MB · fastest, weak on Ukrainian" },
        { value: "small", label: "Small", note: "480 MB · about 2 s · default" },
        { value: "medium", label: "Medium", note: "1.5 GB · most accurate, several seconds" }
    ]
    readonly property var languages: [
        { value: "auto", label: "English or Ukrainian", note: "Detected each time" },
        { value: "en", label: "English" },
        { value: "uk", label: "Ukrainian" },
        { value: "any", label: "Any language", note: "Whisper's own detection: misfires on short phrases" }
    ]
    function sizeText(bytes) {
        return bytes >= 1e9 ? (bytes / 1e9).toFixed(1) + " GB" : Math.round(bytes / 1e6) + " MB"
    }

    // Microphones, by PulseAudio source name (what parecord --device takes),
    // minus the outputs' monitors. Read on refreshMics() (the Settings page).
    property var mics: []
    function refreshMics() { if (!root._micProc.running) root._micProc.running = true }
    property Process _micProc: Process {
        command: ["pactl", "-f", "json", "list", "sources"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    // pactl's JSON has no monitor_of_sink here (checked: null
                    // on every source), so monitors go by their name.
                    root.mics = JSON.parse(text).filter(s => !(s.name || "").endsWith(".monitor"))
                        .map(s => ({ value: s.name, label: s.description || s.name }))
                } catch (e) {}
            }
        }
    }

    property FileView _state: FileView {
        path: (Quickshell.env("XDG_RUNTIME_DIR") || "/run/user/1000") + "/sichos-dictation.json"
        watchChanges: true
        printErrors: false
        // Rewritten with a rename (~15x a second while listening, for the
        // level) and removed when the daemon exits; FileView follows both.
        onFileChanged: reload()
        onLoaded: { try { root.state = JSON.parse(text()) } catch (e) { root.state = null } }
        onLoadFailed: root.state = null
    }

    readonly property alias settings: _adapter
    property FileView _file: FileView {
        path: Quickshell.env("HOME") + "/.config/quickshell/dictation.json"
        printErrors: false
        onAdapterUpdated: writeAdapter()
        // Same keys and defaults as dictation.py's DEFAULTS, which reads
        // this file on every press.
        adapter: JsonAdapter {
            id: _adapter
            property string model: "small"
            property string language: "auto"
            property string mode: "auto"      // auto | hold | toggle
            property string output: "type"    // type | paste | clipboard
            property string mic: ""           // "" = the default source
        }
    }
}
