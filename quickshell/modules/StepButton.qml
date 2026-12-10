import QtQuick

// − / + button beside a page row's value (Stay Awake timers, Night
// Light schedule times).
Rectangle {
    id: sb
    property string glyph: ""
    // For assistive technology: the glyph says it only visually. Set it
    // where "Decrease"/"Increase" isn't specific enough.
    property string name: ({ "\u{f0374}": "Decrease", "\u{f0415}": "Increase",
        "\u{f0140}": "Decrease", "\u{f0143}": "Increase" })[sb.glyph] || ""
    signal clicked()
    Accessible.role: Accessible.Button
    Accessible.name: sb.name
    Accessible.onPressAction: if (sb.enabled) sb.clicked()
    anchors.verticalCenter: parent ? parent.verticalCenter : undefined
    width: Theme.controlHeight + 2
    height: Theme.controlHeight + 2
    radius: Theme.controlRadius
    opacity: sb.enabled ? 1 : 0.35
    // Outlined, like every off control in the Pro look.
    color: sbArea.containsMouse && sb.enabled ? Theme.hoverFill : "transparent"
    border.color: Theme.controlBorder
    border.width: 1
    Text {
        anchors.centerIn: parent
        text: sb.glyph
        color: Theme.text
        font.family: Theme.fontFamily
        font.pixelSize: Theme.fontSize + 2
    }
    MouseArea {
        id: sbArea
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: sb.enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
        onClicked: if (sb.enabled) sb.clicked()
    }
}
