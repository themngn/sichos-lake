pragma Singleton
import QtQuick
import Quickshell

// The lead's current lyrics line on the bar (LyricsSettings.ticker, off by
// default; NowPlayingButton draws it), shown the way the Spotify song name
// is (NowPlaying.qml / NowPlayingState): it slides out of the lead's icon and
// each new line is typed in over the old one being backspaced. One state for
// every screen, like NowPlayingState: per-bar position timers switched lines
// up to a tick apart, so the typing ran out of step across monitors.
QtObject {
    id: root

    // Set by every NowPlayingButton to its controlCenter.players[0] -- the
    // same object on each screen (QuickSettings.players sorts global state).
    property var lead: null

    readonly property var entry: LyricsSettings.ticker ? Lyrics.entry(Lyrics.keyFor(root.lead)) : null
    // Synced lyrics only, while the lead plays. The song name wins: while
    // NowPlayingState's line is out (a Spotify track change or resume) this
    // one erases and waits, and types back in after it's gone.
    readonly property bool on: !!root.entry && root.entry.status === "synced"
        && !!root.lead && root.lead.isPlaying && !NowPlayingState.visible

    property real _pos: 0
    // Looked up a little ahead so the old line's erase is done by the time
    // the new one is sung; +0.15 is LyricsView's own lead.
    readonly property int _line: Lyrics.lineAt(root.entry, root._pos + 0.15 + 0.17)
    // LRC's empty lines (instrumental breaks) are "", which erases and closes.
    readonly property string target: root.on && root._line >= 0 ? root.entry.lines[root._line].text : ""
    property string shown: ""
    // Out while there's text or text on its way -- not shut between two lines.
    readonly property bool open: root.shown !== "" || root.target !== ""

    onTargetChanged: _type.start()

    // NowPlayingState.typeTimer's 14 ms a character, but a long line is
    // erased in ~12 ticks and typed in ~28 (several characters a tick), or
    // lines a couple of seconds apart spent all their time mid-animation and
    // lagged the singing by a second. Short lines go exactly like a title.
    property Timer _type: Timer {
        id: _type
        interval: 14
        repeat: true
        onTriggered: {
            const s = root.shown, t = root.target
            if (s !== "" && !t.startsWith(s)) {
                root.shown = s.slice(0, Math.max(0, s.length - Math.max(1, Math.ceil(s.length / 12))))
            } else if (s.length < t.length) {
                root.shown = t.slice(0, s.length + Math.max(1, Math.ceil(t.length / 28)))
            } else {
                stop()
            }
        }
    }

    // MprisPlayer.position is worked out on every read, so a read is enough.
    property Timer _tick: Timer {
        interval: 100
        repeat: true
        running: root.on
        triggeredOnStart: true
        onTriggered: root._pos = root.lead ? root.lead.position : 0
    }

    // With the line on, the lead's lyrics are looked up on every track
    // change, card open or not.
    readonly property string _key: LyricsSettings.ticker ? Lyrics.keyFor(root.lead) : ""
    on_KeyChanged: _ask.restart()
    property Timer _ask: Timer {
        id: _ask
        interval: 400
        onTriggered: if (root._key !== "") Lyrics.request(root.lead)
    }
}
