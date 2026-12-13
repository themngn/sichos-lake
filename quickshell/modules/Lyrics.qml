pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

// Lyrics for MPRIS tracks, from scripts/lyrics.py (LRCLIB, cached on disk
// under ~/.cache/sichos/lyrics). One place for every screen: QuickSettings
// (and with it each source slot) exists once per bar, so a fetch started
// from a slot would run once per monitor. Results are kept in memory by
// track key; LyricsView and the bar ticker read entry(keyFor(player)).
QtObject {
    id: root

    // key -> { status: "synced"|"plain"|"instrumental"|"none"|"error"|"loading",
    //          lines: [{t, text}] (synced), text: string (plain) }
    // Replaced, never mutated, so bindings on it re-run.
    property var results: ({})

    // Artist + title + album: what the lookup goes by. Not the length --
    // Firefox drops mpris:length mid-video and brings it back (see
    // MediaSource), which would make a new key for the same song.
    function keyFor(p) {
        if (!p || !p.trackTitle) return ""
        return (p.trackArtist || "") + "\n" + p.trackTitle + "\n" + (p.trackAlbum || "")
    }
    function entry(key) {
        return key !== "" ? (root.results[key] || null) : null
    }
    function hasLyrics(e) {
        return !!e && (e.status === "synced" || e.status === "plain")
    }
    // Line on at `pos` seconds in a synced entry, -1 before the first.
    function lineAt(e, pos) {
        if (!e || e.status !== "synced") return -1
        const lines = e.lines
        let lo = 0, hi = lines.length - 1, at = -1
        while (lo <= hi) {
            const mid = (lo + hi) >> 1
            if (lines[mid].t <= pos) { at = mid; lo = mid + 1 } else hi = mid - 1
        }
        return at
    }

    // Look the player's current track up, once: a key that has an answer
    // (or one on its way) isn't asked again, except an "error" (offline)
    // after a minute.
    function request(p) {
        const key = root.keyFor(p)
        if (key === "") return
        const e = root.results[key]
        if (e && (e.status !== "error" || Date.now() - e.at < 60000)) return
        if (root._queue.some(q => q.key === key)) return
        root._set(key, { status: "loading" })
        root._queue = root._queue.concat([{
            key: key,
            // --opt=value: a value starting with "-" ("-M-") would read as an option.
            args: ["--artist=" + (p.trackArtist || ""), "--title=" + p.trackTitle,
                   "--album=" + (p.trackAlbum || ""),
                   "--length=" + String(p.lengthSupported && p.length > 0 ? p.length : 0)]
        }])
        root._next()
    }

    function _set(key, value) {
        const r = Object.assign({}, root.results)
        r[key] = value
        root.results = r
    }

    property var _queue: []
    function _next() {
        if (_proc.running || root._queue.length === 0) return
        const q = root._queue[0]
        _proc.key = q.key
        _proc.command = ["python3", Quickshell.env("HOME") + "/.config/quickshell/scripts/lyrics.py"].concat(q.args)
        _proc.running = true
    }

    property Process _proc: Process {
        id: _proc
        property string key: ""
        stdout: StdioCollector {
            onStreamFinished: {
                let res = { status: "error" }
                try {
                    const parsed = JSON.parse(text.trim())
                    if (parsed && parsed.status) res = parsed
                } catch (e) {}
                res.at = Date.now()
                root._set(_proc.key, res)
            }
        }
        onExited: {
            const key = _proc.key
            // Died without printing (no python3, killed): don't leave it "loading".
            const e = root.results[key]
            if (e && e.status === "loading") root._set(key, { status: "error", at: Date.now() })
            root._queue = root._queue.filter(q => q.key !== key)
            Qt.callLater(root._next)
        }
    }
}
