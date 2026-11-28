pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.Mpris

// Music Search: records a few seconds of what the PC is playing (or the mic)
// and asks Shazam through SongRec -- scripts/shazam.py does the work and
// prints one JSON line. IdentifyIsland.qml (a top card in the OSD style) shows
// listening / result, and the last 30 matches are kept in shazam.json. Control Center
// tile "shazam", launcher Controls, and `quickshell ipc call shazam toggle`
// (SUPER+SHIFT+S) all call identify().
QtObject {
    id: root

    // "system" = the default sink's monitor, "mic" = the default source.
    readonly property string source: _adapter.source
    function setSource(s) { _adapter.source = s }

    property bool listening: false
    // Background mode: every ~20 s, if the PC is playing something, listen
    // quietly and add a new song to the history (the result card shows for
    // a moment). Off by default; a manual search always wins over it.
    readonly property bool auto: !!_adapter.auto
    function setAuto(on) { _adapter.auto = on }
    property bool autoBusy: false
    // A media player (MPRIS) is playing: it already knows what it plays, so
    // the background mode stays quiet then. What it hears from elsewhere
    // (a video, a call) is what's left to recognise. Manual search ignores it.
    readonly property bool playerPlaying: Mpris.players.values.some(p => p.playbackState === MprisPlaybackState.Playing)
    property double _cooldownUntil: 0
    // Last outcome, for the tile's status line: a match, or an error text
    // ("" = none yet, "nomatch" = nothing recognised).
    property var last: null
    property string error: ""
    readonly property var history: _adapter.history
    readonly property int seconds: 20

    // What IdentifyIsland.qml shows: "" (nothing), "listening", "result", "fail".
    property string phase: ""
    // The pointer is over the card on some monitor: it stays open.
    property bool islandHover: false
    // While listening: "recording" (the first `seconds`), then "identifying".
    property string stage: "recording"
    property double startedAt: 0
    function dismiss() { if (!root.listening) root.phase = "" }
    function open(r) {
        Quickshell.execDetached(["xdg-open", r.spotify || r.url])
        root.dismiss()
    }
    function copy(r) {
        Quickshell.execDetached(["wl-copy", r.artist + " - " + r.title])
        root.dismiss()
    }

    function identify() {
        if (root.listening) return
        if (root.autoBusy) _autoRun.signal(15)  // yield to the manual one
        root.listening = true
        root.error = ""
        root.phase = "listening"
        root.stage = "recording"
        root.startedAt = Date.now()
        _run.command = [Quickshell.env("HOME") + "/.config/quickshell/scripts/shazam.py", root.source, String(root.seconds)]
        _run.running = true
    }
    function cancel() {
        if (!root.listening) return
        root.phase = ""
        _run.signal(15)
    }

    function clearHistory() { _adapter.history = [] }
    // One entry, by its `at` timestamp (its place in the list moves as others go).
    function removeFromHistory(at) { _adapter.history = _adapter.history.filter(e => e.at !== at) }

    property Process _run: Process {
        // One JSON object per line: {"status": ...} progress, then the result.
        stdout: SplitParser {
            onRead: line => {
                let r
                try { r = JSON.parse(line) } catch (e) { return }
                if (r.status) { root.stage = r.status; return }
                root._finish(r)
            }
        }
        onExited: {
            // Died without a result line (cancelled, or crashed).
            if (root.listening) root._finish({ ok: false, error: "No answer from the recogniser" })
        }
    }

    // A new song goes in the history; the same one again within 15 minutes
    // (auto mode keeps hearing the track it already found) doesn't.
    function _isRepeat(r) {
        const h = _adapter.history[0]
        return !!h && h.title === r.title && h.artist === r.artist && Date.now() - h.at < 15 * 60000
    }
    function _remember(r) {
        const h = _adapter.history.slice()
        h.unshift(Object.assign({ at: Date.now() }, r))
        _adapter.history = h.slice(0, 30)
    }

    property Process _autoRun: Process {
        stdout: SplitParser {
            onRead: line => {
                let r
                try { r = JSON.parse(line) } catch (e) { return }
                if (r.status) return
                root.autoBusy = false
                if (!r.ok || root.listening || root._isRepeat(r)) return
                root._cooldownUntil = Date.now() + 150000  // a song is a few minutes
                root.last = r
                root._remember(r)
                root.error = ""
                root.phase = "result"
            }
        }
        onExited: root.autoBusy = false
    }
    property Timer _autoTimer: Timer {
        interval: 20000
        repeat: true
        running: root.auto
        onTriggered: {
            if (root.listening || root.autoBusy || root.playerPlaying || Date.now() < root._cooldownUntil) return
            root.autoBusy = true
            root._autoRun.command = [Quickshell.env("HOME") + "/.config/quickshell/scripts/shazam.py", "system", String(root.seconds), "auto"]
            root._autoRun.running = true
        }
    }

    function _finish(r) {
        root.listening = false
        if (root.phase === "") return  // cancelled
        if (r.ok) {
            root.last = r
            root._remember(r)
            root.phase = "result"
        } else {
            root.error = r.error
            root.phase = "fail"
        }
    }

    property IpcHandler _ipc: IpcHandler {
        target: "shazam"
        function toggle(): void { root.listening ? root.cancel() : root.identify() }
        function identify(): void { root.identify() }
        // Shows the result card with a canned song, for checking the island's look.
        function demo(): void { root.last = { title: "Blinding Lights", artist: "The Weeknd", album: "After Hours", cover: "", url: "https://www.shazam.com", spotify: "" }; root.phase = "result" }
        function auto(on: bool): void { root.setAuto(on) }
        function source(s: string): void { if (s === "system" || s === "mic") root.setSource(s) }
    }

    property FileView _file: FileView {
        path: Quickshell.env("HOME") + "/.config/quickshell/shazam.json"
        printErrors: false
        onAdapterUpdated: writeAdapter()
        adapter: JsonAdapter {
            id: _adapter
            property string source: "system"
            property bool auto: false
            property var history: []
        }
    }
}
