import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Hyprland
import Quickshell.Widgets

Rectangle {
    id: sb
    property string label: ""
    property bool selected: false
    // Dimmed and inert when false (phone offline).
    property bool available: true
    signal clicked()
    Accessible.role: Accessible.Button
    Accessible.name: sb.label
    Accessible.onPressAction: sb.clicked()
    opacity: sb.available ? 1 : 0.4
    width: sbText.implicitWidth + 16
    height: Theme.controlHeight - 2
    radius: Theme.controlRadius
    // Pro look: outlined while off, selectedFill while on.
    color: sb.selected ? Theme.selectedFill : sbArea.containsMouse ? Theme.hoverFill : "transparent"
    border.color: Theme.controlBorder
    border.width: sb.selected ? 0 : 1
    Text {
        id: sbText
        anchors.centerIn: parent
        text: sb.label
        font.family: Theme.uiFontFamily
        font.pixelSize: Theme.fontSize - 2
        color: sb.selected ? Theme.text : Theme.textMuted
    }
    MouseArea {
        id: sbArea
        anchors.fill: parent
        enabled: sb.available
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: sb.clicked()
    }
}
