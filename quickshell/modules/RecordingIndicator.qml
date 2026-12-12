import QtQuick

// Screen Recording's place in the bar (right of the clock, beside the
// LocalSend shelf's): a red dot and the elapsed time while ScreenRecord is
// recording, on every screen; a click stops it (the script then sends the
// "saved" notification). Zero width otherwise, so the bar doesn't change.
// A plain dot, not a glyph: nothing to ink-measure, and it reads as "REC"
// at bar size better than any icon.
Item {
    id: root

    readonly property bool active: ScreenRecord.recording

    implicitWidth: root.active ? row.implicitWidth + 16 : 0
    implicitHeight: Theme.barHeight
    width: implicitWidth
    height: implicitHeight
    visible: root.active
    clip: true

    Rectangle {
        anchors.fill: parent
        anchors.topMargin: 4
        anchors.bottomMargin: 4
        radius: height / 2
        color: area.containsMouse ? Theme.barItemHover : "transparent"
    }

    Row {
        id: row
        anchors.centerIn: parent
        spacing: 6
        Rectangle {
            id: dot
            anchors.verticalCenter: parent.verticalCenter
            width: 9
            height: 9
            radius: width / 2
            color: Theme.danger
            // A slow blink, the camcorder REC cue. Opacity only, but a
            // decorative loop, so it stops under Reduce motion.
            SequentialAnimation on opacity {
                running: root.active && !Theme.reduceMotion
                loops: Animation.Infinite
                onRunningChanged: if (!running) dot.opacity = 1
                NumberAnimation { to: 0.35; duration: 900; easing.type: Easing.InOutSine }
                NumberAnimation { to: 1; duration: 900; easing.type: Easing.InOutSine }
            }
        }
        Text {
            anchors.verticalCenter: parent.verticalCenter
            // Hover says what a click does, the time otherwise.
            text: area.containsMouse ? "Stop" : ScreenRecord.elapsedText
            font.family: Theme.fontFamily
            font.pixelSize: Theme.fontSize - 1
            font.features: { "tnum": 1 }
            color: Theme.text
        }
    }

    MouseArea {
        id: area
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: ScreenRecord.stop()
    }
}
