import QtQuick
import Quickshell
import Quickshell.Wayland
import Quickshell.Widgets

// Result card for Music Search (Shazam.qml), in the same surface style as the
// OSDs: a card at the top of the focused monitor, sits compact with a live
// waveform while listening, then grows into the song card (cover, title,
// artist, Open / Copy) and shrinks away after a few seconds -- hovering it
// holds it open. The window is a fixed transparent strip; only the pill takes
// input (`mask`), so the rest of the screen stays click-through.
PanelWindow {
    id: win

    readonly property string phase: Shazam.phase
    readonly property var r: Shazam.last

    // One per monitor (shell.qml's Variants): all show the same state.
    required property var modelData
    screen: modelData
    // Blurred behind by the "sichos-glass" layer rule, like the OSDs.
    WlrLayershell.namespace: "sichos-glass"
    WlrLayershell.layer: WlrLayer.Overlay
    color: "transparent"
    exclusiveZone: 0
    visible: pill.opacity > 0.01

    anchors { top: true }
    // Layer-shell already lays this out under the bar's exclusive zone; the
    // margin is the gap below it.
    margins.top: 8
    implicitWidth: 460
    implicitHeight: 130
    mask: Region { item: pill }

    onPhaseChanged: hold.restart()

    // Result and "no match" leave on their own; listening stays until done.
    Timer {
        id: hold
        interval: win.phase === "fail" ? 3500 : 9000
        running: (win.phase === "result" || win.phase === "fail") && !Shazam.islandHover
        onTriggered: Shazam.dismiss()
    }

    readonly property bool expanded: phase === "result"
    readonly property bool shown: phase !== ""

    Item {
        id: pill
        // Grows from the top-center.
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        // The compact pill hugs its content (even padding either side).
        width: win.expanded ? 420 : compact.implicitWidth + 2 * Theme.surfacePadding + 8
        height: win.expanded ? 112 : pill.compactH
        // Fades in at once as the compact pill, and out only after it has shrunk back to it.
        opacity: win.shown ? 1 : 0
        readonly property real compactH: 46

        // Springs, not easing curves: size follows with a little give, and
        // the corner radius and both contents key off the live size, so
        // listening -> result -> gone is one continuous morph.
        Behavior on width { enabled: !Theme.reduceMotion; SpringAnimation { spring: 5.5; damping: 0.42; epsilon: 0.25 } }
        Behavior on height { enabled: !Theme.reduceMotion; SpringAnimation { spring: 5.5; damping: 0.42; epsilon: 0.25 } }
        Behavior on opacity {
            SequentialAnimation {
                PauseAnimation { duration: win.shown ? 0 : 220 }
                NumberAnimation { duration: win.shown ? 80 : 120 }
            }
        }

        // Hovering the card on any monitor holds every copy open.
        HoverHandler { onHoveredChanged: Shazam.islandHover = hovered }

        Squircle {
            anchors.fill: parent
            color: Theme.surfaceFor(win.screen)
            radius: Math.min(height / 2, Theme.surfaceSquircleRadius + 2)
            borderColor: Theme.surfaceBorder
            borderWidth: Theme.surfaceBorderWidth
        }

        // --- compact: listening / no match -------------------------------
        Row {
            id: compact
            // Pinned to the top row, not the (growing) card's middle.
            anchors.horizontalCenter: parent.horizontalCenter
            y: (pill.compactH - height) / 2
            spacing: 14
            opacity: Math.max(0, Math.min(1, 1 - (pill.height - pill.compactH) / 30))
            visible: opacity > 0.01

            Row {
                id: wave
                spacing: 4
                height: 24
                anchors.verticalCenter: parent.verticalCenter
                visible: win.phase === "listening"
                Repeater {
                    model: 5
                    Rectangle {
                        required property int index
                        width: 4; radius: 2
                        color: Shazam.stage === "identifying" ? Theme.textDim : Theme.accent
                        anchors.verticalCenter: parent.verticalCenter
                        height: 6
                        SequentialAnimation on height {
                            running: win.phase === "listening" && !Theme.reduceMotion
                            loops: Animation.Infinite
                            NumberAnimation { to: 10 + ((index * 7) % 5) * 3.4; duration: 260 + index * 70; easing.type: Easing.InOutSine }
                            NumberAnimation { to: 6; duration: 300 + index * 55; easing.type: Easing.InOutSine }
                        }
                    }
                }
            }
            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: win.phase === "fail" ? (Shazam.error === "nomatch" ? "No match" : "Couldn't listen")
                    : Shazam.stage === "identifying" ? "Identifying…"
                    : "Listening…"
                font.family: Theme.uiFontFamily
                font.pixelSize: Theme.fontSize + 1
                font.weight: Font.Medium
                color: Theme.text
            }

            // Cancel (listening) / dismiss (no match).
            Rectangle {
                anchors.verticalCenter: parent.verticalCenter
                width: 22; height: 22; radius: 11
                color: closeArea.containsMouse ? Theme.hoverFill : "transparent"
                border.color: Theme.controlBorder
                border.width: 1
                Text {
                    anchors.centerIn: parent
                    text: "\u{f0156}" // nf-md-close
                    font.family: Theme.fontFamily
                    font.pixelSize: 12
                    color: Theme.text
                }
                MouseArea {
                    id: closeArea
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: win.phase === "listening" ? Shazam.cancel() : Shazam.dismiss()
                }
            }
        }

        // --- expanded: the song ------------------------------------------
        Item {
            anchors.fill: parent
            anchors.margins: 14
            // Appears as the card opens past the compact pill, goes as it closes.
            opacity: Math.max(0, Math.min(1, (pill.height - 66) / 40))
            visible: opacity > 0.01

            ClippingRectangle {
                id: coverBox
                width: 68; height: 68
                radius: 14
                color: Theme.surfaceRaised
                anchors.verticalCenter: parent.verticalCenter
                Image {
                    id: cover
                    anchors.fill: parent
                    source: win.r && win.r.cover ? win.r.cover : ""
                    sourceSize.width: 136; sourceSize.height: 136
                    fillMode: Image.PreserveAspectCrop
                    asynchronous: true
                }
                Text {
                    anchors.centerIn: parent
                    visible: cover.status !== Image.Ready
                    text: "\u{f036c}"
                    font.family: Theme.fontFamily
                    font.pixelSize: 26
                    color: Theme.textDim
                }
            }

            Column {
                anchors.left: coverBox.right
                anchors.leftMargin: 14
                anchors.right: actions.left
                anchors.rightMargin: 10
                anchors.verticalCenter: parent.verticalCenter
                spacing: 2
                Text {
                    width: parent.width
                    text: win.r ? win.r.title : ""
                    elide: Text.ElideRight
                    font.family: Theme.uiFontFamily
                    font.pixelSize: Theme.fontSize + 1
                    font.weight: Font.Bold
                    color: Theme.text
                }
                Text {
                    width: parent.width
                    text: win.r ? win.r.artist : ""
                    elide: Text.ElideRight
                    font.family: Theme.uiFontFamily
                    font.pixelSize: Theme.fontSize - 1
                    color: Theme.textDim
                }
                Text {
                    width: parent.width
                    visible: text !== ""
                    text: win.r ? win.r.album : ""
                    elide: Text.ElideRight
                    font.family: Theme.uiFontFamily
                    font.pixelSize: Theme.fontSize - 3
                    color: Theme.textDim
                }
            }

            Column {
                id: actions
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                spacing: 6
                Repeater {
                    model: [
                        { glyph: "\u{f03cc}", tip: "open" },   // open_in_new
                        { glyph: "\u{f018f}", tip: "copy" }    // content_copy
                    ]
                    Rectangle {
                        required property var modelData
                        width: 34; height: 34; radius: 17
                        color: btnMouse.containsMouse ? Theme.hoverFill : "transparent"
                        border.color: Theme.controlBorder
                        border.width: 1
                        Text {
                            anchors.centerIn: parent
                            text: modelData.glyph
                            font.family: Theme.fontFamily
                            font.pixelSize: 15
                            color: Theme.text
                        }
                        MouseArea {
                            id: btnMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: modelData.tip === "open" ? Shazam.open(win.r) : Shazam.copy(win.r)
                        }
                    }
                }
            }
        }
    }
}
