import QtQuick
import Quickshell
import Quickshell.Widgets

// Music Search page of the Control Center (QuickSettings.qml, popupId
// "qs-music"; the Music Search tile's chevron opens it): listen now, pick
// what to listen to (what the PC plays / the microphone), and the history of
// everything Shazam recognised (Shazam.qml keeps the last 30). A row opens
// the song (Spotify, else Shazam's page); the copy button puts
// "Artist - Title" on the clipboard and ✕ removes that one entry.
MorphContent {
    id: page
    property real contentWidth: 360
    signal back()

    implicitWidth: page.contentWidth + 2 * Theme.surfacePadding
    implicitHeight: column.implicitHeight + 2 * Theme.surfacePadding

    function ago(ms) {
        const m = Math.floor((Date.now() - ms) / 60000)
        if (m < 1) return "Just now"
        if (m < 60) return m + " min ago"
        const h = Math.floor(m / 60)
        if (h < 24) return h + " h ago"
        const d = Math.floor(h / 24)
        return d === 1 ? "Yesterday" : Qt.formatDate(new Date(ms), "d MMM")
    }
    // Re-read "x min ago" whenever the page opens.
    property int _tick: 0
    onShownChanged: if (page.shown) page._tick++

    Column {
        id: column
        anchors.centerIn: parent
        width: page.contentWidth
        spacing: Theme.sectionSpacing

        PageHeader {
            title: "Music Search"
            onBack: page.back()
            Text {
                visible: Shazam.history.length > 0
                text: "Clear"
                font.family: Theme.uiFontFamily
                font.pixelSize: Theme.fontSize - 1
                color: clearArea.containsMouse ? Theme.text : Theme.textMuted
                MouseArea {
                    id: clearArea
                    anchors.fill: parent
                    anchors.margins: -4
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: Shazam.clearHistory()
                }
            }
        }

        PageRow {
            glyph: "\u{f036c}" // nf-md-microphone
            active: Shazam.listening
            busy: Shazam.listening
            title: Shazam.listening ? "Listening…" : "Listen now"
            subtitle: Shazam.listening ? "Tap to stop" : "Find the song that's playing"
            onClicked: Shazam.listening ? Shazam.cancel() : Shazam.identify()
        }

        PageRow {
            glyph: "\u{f0386}" // nf-md-music
            active: Shazam.auto
            title: "Auto Music Search"
            subtitle: !Shazam.auto ? "Off" : Shazam.autoBusy ? "Listening quietly…"
                : Shazam.playerPlaying ? "Paused while a player is playing" : "Recognising songs as they play"
            onClicked: Shazam.setAuto(!Shazam.auto)
            Switch {
                checked: Shazam.auto
                onToggled: Shazam.setAuto(!Shazam.auto)
            }
        }

        Column {
            width: parent.width
            spacing: 6
            SectionLabel { text: "Listen to" }
            Segmented {
                width: parent.width
                options: [{ value: "system", label: "This PC" }, { value: "mic", label: "Microphone" }]
                current: Shazam.source
                onPicked: (v) => Shazam.setSource(v)
            }
        }

        Column {
            width: parent.width
            spacing: 6
            SectionLabel { text: "History" }

            Text {
                visible: Shazam.history.length === 0
                width: parent.width
                topPadding: 6
                bottomPadding: 6
                horizontalAlignment: Text.AlignHCenter
                text: "Nothing yet -- songs you identify show up here"
                color: Theme.textDim
                font.family: Theme.uiFontFamily
                font.pixelSize: Theme.fontSize - 2
            }

            Flickable {
                id: list
                visible: Shazam.history.length > 0
                width: parent.width
                height: Math.min(listColumn.implicitHeight, 5 * 50)
                contentHeight: listColumn.implicitHeight
                clip: true
                boundsBehavior: Flickable.StopAtBounds

                Column {
                    id: listColumn
                    width: list.width
                    spacing: 6
                    Repeater {
                        model: Shazam.history
                        PageRow {
                            required property var modelData
                            compact: true
                            glyph: "\u{f036c}"
                            title: modelData.title
                            subtitle: modelData.artist + " · " + (void page._tick, page.ago(modelData.at))
                            onClicked: Shazam.open(modelData)
                            badge: ClippingRectangle {
                                visible: !!modelData.cover
                                width: 28; height: 28
                                radius: 7
                                color: Theme.surfaceRaised
                                Image {
                                    anchors.fill: parent
                                    source: modelData.cover || ""
                                    sourceSize.width: 56; sourceSize.height: 56
                                    fillMode: Image.PreserveAspectCrop
                                    asynchronous: true
                                }
                            }
                            Rectangle {
                                width: 28; height: 28; radius: 14
                                color: removeArea.containsMouse ? Theme.hoverFill : "transparent"
                                border.color: Theme.controlBorder
                                border.width: 1
                                Text {
                                    anchors.centerIn: parent
                                    text: "\u{f0156}" // nf-md-close
                                    font.family: Theme.fontFamily
                                    font.pixelSize: 13
                                    color: Theme.text
                                }
                                MouseArea {
                                    id: removeArea
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: Shazam.removeFromHistory(modelData.at)
                                }
                            }
                            Rectangle {
                                width: 28; height: 28; radius: 14
                                color: copyArea.containsMouse ? Theme.hoverFill : "transparent"
                                border.color: Theme.controlBorder
                                border.width: 1
                                Text {
                                    anchors.centerIn: parent
                                    text: "\u{f018f}" // nf-md-content_copy
                                    font.family: Theme.fontFamily
                                    font.pixelSize: 13
                                    color: Theme.text
                                }
                                MouseArea {
                                    id: copyArea
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: Shazam.copy(modelData)
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
