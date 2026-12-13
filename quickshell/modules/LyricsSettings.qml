pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

// Lyrics in the Now playing card (Lyrics.qml, LyricsView.qml): shown or
// hidden from the card's own "Lyrics" link and Settings > Sound >
// Applications, plus the current line on the bar, typed out of the lead's
// icon like the Spotify song name (LyricsBar, "Lyrics on the bar"), off by
// default. Its key is still "ticker", from when it was a fixed-width ticker.
QtObject {
    id: root

    readonly property bool shown: _adapter.shown
    readonly property bool ticker: _adapter.ticker

    function setShown(on) { _adapter.shown = on }
    function setTicker(on) { _adapter.ticker = on }

    property FileView _file: FileView {
        path: Quickshell.env("HOME") + "/.config/quickshell/lyrics.json"
        printErrors: false
        onAdapterUpdated: writeAdapter()

        adapter: JsonAdapter {
            id: _adapter
            property bool shown: true
            property bool ticker: false
        }
    }
}
