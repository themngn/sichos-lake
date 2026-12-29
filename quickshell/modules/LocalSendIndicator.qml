import QtQuick

// The LocalSend shelf's place in the bar (right of the clock) while it's
// active on this screen: the send glyph plus what's going on -- files ready,
// "42%" while sending, a check when sent. The shelf folds into it
// (LocalSend.collapsed) and hovering it unfolds the card again; a click
// toggles. Zero width when there's no shelf, so the bar doesn't change.
Item {
    id: root

    property string screenName: ""
    readonly property bool active: LocalSend.visibleNow && LocalSend.screenName === root.screenName

    implicitWidth: root.active ? row.implicitWidth + 12 : 0
    implicitHeight: Theme.barHeight
    width: implicitWidth
    height: implicitHeight
    visible: root.active
    clip: true

    readonly property string label: {
        switch (LocalSend.phase) {
        case "waiting": return "…"
        case "sending": return (LocalSend.total > 0 ? Math.round(100 * LocalSend.sent / LocalSend.total) : 0) + "%"
        case "done": return "Sent"
        case "error": return "Failed"
        case "staged": return String(LocalSend.files.length)
        default: return ""
        }
    }

    Rectangle {
        anchors.fill: parent
        anchors.topMargin: 4
        anchors.bottomMargin: 4
        radius: height / 2
        color: area.containsMouse || !LocalSend.collapsed ? Theme.barItemHover : "transparent"
    }

    Row {
        id: row
        anchors.centerIn: parent
        spacing: 4
        BarIcon {
            anchors.verticalCenter: parent.verticalCenter
            glyph: LocalSend.phase === "done" ? "\u{f012c}" : "\u{f048a}" // check / send
            // Ink heights measured at 100px: send 52, check 46.
            pixelSize: Theme.barIconInkHeight * 100 / (LocalSend.phase === "done" ? 46 : 52)
            color: LocalSend.busy || LocalSend.phase === "done" ? Theme.accent
                : LocalSend.phase === "error" ? Theme.critical : Theme.text
        }
        Text {
            visible: text !== ""
            anchors.verticalCenter: parent.verticalCenter
            text: root.label
            font.family: Theme.fontFamily
            font.pixelSize: Theme.fontSize - 1
            color: Theme.text
        }
    }

    MouseArea {
        id: area
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onContainsMouseChanged: LocalSend.barHover = containsMouse
        onClicked: LocalSend.toggleCollapsed()
    }
}
