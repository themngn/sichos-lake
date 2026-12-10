import QtQuick

// A text button for the Settings app's rows (PageRow trailing controls) and
// page footers -- the same look as PhonePage's inline PageButton, shared
// here so every Settings page doesn't define its own.
Rectangle {
    id: btn
    property string label: ""
    property bool accent: false
    property bool busy: false
    // Off inside a Flow, which can't lay out anchored children
    property bool centered: true
    signal clicked()

    implicitWidth: btnLabel.implicitWidth + 24
    implicitHeight: Theme.controlHeight + 4
    radius: Theme.controlRadius
    anchors.verticalCenter: btn.centered && parent ? parent.verticalCenter : undefined
    opacity: btn.busy ? 0.6 : 1
    color: btn.accent ? (area.containsMouse ? Theme.accentHover : Theme.accent)
        : Theme.settingsTint(area.containsMouse ? Theme.hoverFill : Qt.rgba(1, 1, 1, 0.08))
    scale: area.pressed ? 0.97 : 1
    Behavior on scale { NumberAnimation { duration: Theme.dur(100) } }

    Text {
        id: btnLabel
        anchors.centerIn: parent
        text: btn.label
        color: btn.accent ? Theme.textOnLight : Theme.text
        font.family: Theme.uiFontFamily
        font.pixelSize: Theme.fontSize - 1
        font.bold: true
    }
    MouseArea {
        id: area
        anchors.fill: parent
        enabled: !btn.busy
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: btn.clicked()
    }
}
