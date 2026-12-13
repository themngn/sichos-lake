import QtQuick
import Quickshell.Widgets

// The lead source's lyrics, under its banner (or card) in the Now playing
// card: time-synced ones highlight the line being sung and keep it a third
// of the way down, plain ones just scroll. A click on a synced line seeks
// there. Data from the Lyrics singleton; the time from `source`
// (MediaSource), whose position covers Firefox's gaps and the post-pause
// settle, read once a second and counted on from here in between.
ClippingRectangle {
    id: view
    required property var source
    // The card is open and this source leads it: the only time it looks
    // lyrics up (Lyrics.request) or ticks.
    property bool active: false

    readonly property var player: view.source.player
    readonly property string key: Lyrics.keyFor(view.player)
    readonly property var entry: Lyrics.entry(view.key)
    readonly property bool synced: !!view.entry && view.entry.status === "synced"
    // Whether it takes room in the slot at all: lyrics off, none found,
    // an instrumental or offline all leave no trace.
    readonly property bool wanted: LyricsSettings.shown && Lyrics.hasLyrics(view.entry)
    readonly property int boxHeight: 156

    height: view.boxHeight
    radius: Theme.cardRadius
    color: view.source.hasTint ? view.source.tintDeep : Theme.cardFill
    border.color: Theme.controlBorder
    border.width: 1

    // Metadata comes in pieces on a track change (title, then artist and
    // album), so ask once it has settled, not for each half-filled key.
    onKeyChanged: _ask.restart()
    onActiveChanged: if (view.active) _ask.restart()
    Connections {
        target: LyricsSettings
        function onShownChanged() { _ask.restart() }
    }
    Timer {
        id: _ask
        interval: 400
        onTriggered: if (view.active && LyricsSettings.shown && view.player) Lyrics.request(view.player)
    }

    // Seconds into the track, now: the source's last read plus the time since.
    property real now: Date.now()
    readonly property real position: view.source.isPlaying
        // Not clamped to the source's length: a player's early length guess
        // can be short (VLC reported half an MP3's), and the last line just stays lit.
        ? view.source.position + Math.max(0, view.now - view.source._syncedAt) / 1000 * (view.player ? view.player.rate : 1)
        : view.source.position
    // Sung lines are stamped at their first syllable; lighting the line a
    // touch early reads as on time rather than late.
    readonly property int current: Lyrics.lineAt(view.entry, view.position + 0.15)
    // A seek in the app (MPRIS Seeked) moves MprisPlayer.position at once;
    // the source only reads it once a second, so read it now.
    Connections {
        target: view.active && view.wanted ? view.player : null
        function onPositionChanged() { view.source._sync(); view.now = Date.now() }
    }
    Timer {
        interval: 100
        repeat: true
        running: view.active && view.wanted && view.synced && view.source.isPlaying
        onTriggered: view.now = Date.now()
    }

    readonly property var lines: !view.entry ? []
        : view.synced ? view.entry.lines
        : view.entry.status === "plain" ? view.entry.text.split("\n").map(t => ({ t: -1, text: t.trim() }))
        : []

    Flickable {
        id: flick
        anchors.fill: parent
        anchors.topMargin: 1
        anchors.bottomMargin: 1
        contentHeight: column.height
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        // Moving it by hand stops the follow for a few seconds.
        property bool browsing: false
        onMovementStarted: { flick.browsing = true; _resume.stop() }
        onMovementEnded: _resume.restart()
        Timer {
            id: _resume
            interval: 4000
            onTriggered: { flick.browsing = false; view._follow(true) }
        }

        NumberAnimation {
            id: scrollAnim
            target: flick
            property: "contentY"
            duration: Theme.dur(450)
            easing.type: Easing.OutCubic
        }

        Column {
            id: column
            width: flick.width
            topPadding: view.synced ? flick.height * 0.32 : 12
            bottomPadding: view.synced ? flick.height * 0.55 : 12
            spacing: 4
            Repeater {
                id: rep
                model: view.lines
                delegate: Rectangle {
                    id: line
                    required property var modelData
                    required property int index
                    readonly property bool isCurrent: view.synced && line.index === view.current
                    readonly property bool canSeek: view.synced && view.source.canSeek
                    width: column.width - 16
                    x: 8
                    height: lineText.implicitHeight + 6
                    radius: Theme.controlRadius
                    color: lineArea.containsMouse && line.canSeek ? Theme.hoverFill : "transparent"
                    Text {
                        id: lineText
                        x: 6
                        y: 3
                        width: parent.width - 12
                        wrapMode: Text.Wrap
                        // A break between verses is an empty line in LRC.
                        text: line.modelData.text !== "" ? line.modelData.text : (view.synced ? "♪" : " ")
                        font.family: Theme.uiFontFamily
                        font.pixelSize: view.synced ? Theme.fontSize + 1 : Theme.fontSize - 1
                        font.bold: view.synced
                        color: !view.synced ? Theme.textMuted
                            : line.isCurrent ? Theme.text
                            : Qt.rgba(Theme.text.r, Theme.text.g, Theme.text.b, line.index < view.current ? 0.28 : 0.4)
                        Behavior on color { ColorAnimation { duration: 220 } }
                    }
                    MouseArea {
                        id: lineArea
                        anchors.fill: parent
                        hoverEnabled: true
                        enabled: line.canSeek
                        cursorShape: line.canSeek ? Qt.PointingHandCursor : Qt.ArrowCursor
                        onClicked: {
                            view.source.seekSeconds(line.modelData.t)
                            flick.browsing = false
                            _resume.stop()
                        }
                    }
                }
            }
        }
    }

    // Keeps the current line a third of the way down.
    function _follow(animate) {
        if (!view.synced || flick.browsing || !view.visible) return
        const item = view.current >= 0 ? rep.itemAt(view.current) : null
        const y = item ? item.y + item.height / 2 - flick.height * 0.38 : 0
        const target = Math.max(0, Math.min(y, flick.contentHeight - flick.height))
        scrollAnim.stop()
        if (animate && Math.abs(target - flick.contentY) < flick.height * 2) {
            scrollAnim.to = target
            scrollAnim.start()
        } else {
            flick.contentY = target
        }
    }
    onCurrentChanged: view._follow(true)
    // A new track or a reopened card starts in place, not scrolling in.
    onLinesChanged: { flick.browsing = false; Qt.callLater(view._follow, false) }
    onVisibleChanged: if (view.visible) Qt.callLater(view._follow, false)
    onSyncedChanged: if (!view.synced) flick.contentY = 0

    // Fade the lines out at the top and bottom edge, into the box's colour;
    // on Theme.cardFill (see-through) there's no colour to fade into.
    Rectangle {
        visible: view.source.hasTint && view.synced
        width: parent.width - 2
        x: 1
        y: 1
        height: 28
        gradient: Gradient {
            GradientStop { position: 0; color: view.color }
            GradientStop { position: 1; color: Qt.rgba(view.color.r, view.color.g, view.color.b, 0) }
        }
    }
    Rectangle {
        visible: view.source.hasTint && view.synced
        width: parent.width - 2
        x: 1
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 1
        height: 28
        gradient: Gradient {
            GradientStop { position: 0; color: Qt.rgba(view.color.r, view.color.g, view.color.b, 0) }
            GradientStop { position: 1; color: view.color }
        }
    }
    // The border on top, as on the banner.
    Rectangle {
        anchors.fill: parent
        radius: view.radius
        color: "transparent"
        border.color: Theme.surfaceBorder
        border.width: 1
    }
}
