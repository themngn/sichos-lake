pragma Singleton
import QtQuick
import Quickshell

// The lead's current lyrics line on the bar (LyricsSettings.ticker, off by
// default; NowPlayingButton draws it), in the Spotify song name's look
// (NowPlaying.qml / NowPlayingState), after the lead's icon -- which goes to
// the end of the row while the line is up, so a line's width changing moves
// nothing else. Unlike the song name it isn't backspaced and typed in: with a
// line every couple of seconds that kept the eye on the bar all song. The old
// line and the new one crossfade instead, at once, so the text never dims in
// between. One state for every screen, like NowPlayingState: per-bar position
// timers switched lines up to a tick apart, out of step across monitors.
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
    // Looked up a little ahead so the crossfade is half done by the time the
    // new line is sung; +0.15 is LyricsView's own lead.
    readonly property int _line: Lyrics.lineAt(root.entry, root._pos + 0.15 + 0.1)
    // LRC's empty lines (instrumental breaks) are "", which fades out and closes.
    readonly property string target: root.on && root._line >= 0 ? root.entry.lines[root._line].text : ""
    // The line coming in and the one going out; fade 0..1 is how far between.
    property string shown: ""
    property string previous: ""
    property real fade: 1
    // Out while there's text, text on its way or a line still fading out --
    // not shut between two lines.
    readonly property bool open: root.shown !== "" || root.target !== ""
        || (root.previous !== "" && root.fade < 1)
    // Whether the lead's track has a line to show at all: NowPlayingButton
    // moves the lead's icon last on this, not on open, so the icons don't
    // swap places at every instrumental break or pause.
    readonly property bool synced: !!root.entry && root.entry.status === "synced"

    onTargetChanged: {
        // A quick flip back to the line going out just carries on.
        root.previous = root.fade < 0.5 ? root.previous : root.shown
        root.shown = root.target
        root.fade = 0
        _fade.restart()
    }

    // A fade, not motion, so it keeps its timing under Reduce motion.
    property NumberAnimation _fade: NumberAnimation {
        target: root; property: "fade"; from: 0; to: 1; duration: 260; easing.type: Easing.InOutQuad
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
