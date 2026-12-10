import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Hyprland
import Quickshell.Widgets

// Small text button in a column header ("Clear all", "Silence").
Item {
    id: tb
    property string label: ""
    property string glyph: ""
    property bool active: false
    signal clicked()
    Accessible.role: Accessible.Button
    Accessible.name: tb.label
    Accessible.onPressAction: tb.clicked()
    implicitWidth: tbRow.implicitWidth
    implicitHeight: tbRow.implicitHeight
    Row {
        id: tbRow
        spacing: 4
        Text {
            visible: tb.glyph !== ""
            anchors.verticalCenter: parent.verticalCenter
            text: tb.glyph
            font.family: Theme.fontFamily
            font.pixelSize: Theme.fontSize - 1
            color: tbLabel.color
        }
        Text {
            id: tbLabel
            text: tb.label
            font.family: Theme.uiFontFamily
            font.pixelSize: Theme.fontSize - 2
            color: tbArea.containsMouse ? Theme.text : tb.active ? Theme.accentHover : Theme.textMuted
        }
    }
    MouseArea {
        id: tbArea
        anchors.fill: parent
        anchors.margins: -4
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: tb.clicked()
    }
}
