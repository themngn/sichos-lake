pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

// Lyrics in the Now playing card (Lyrics.qml, LyricsView.qml): shown or
// hidden from the card's own "Lyrics" link and Settings > Sound >
// Applications, plus the current line as a ticker beside the lead's icon on
// the bar (NowPlayingButton), off by default.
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
