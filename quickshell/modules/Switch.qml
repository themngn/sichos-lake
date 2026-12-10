import QtQuick

// On/off switch for popup headers (Wi-Fi, Bluetooth power).
Rectangle {
    id: root
    property bool checked: false
    signal toggled()
    // SettingsRow looks for this to make its whole row toggle the switch
    readonly property bool isSwitch: true
    // Named by whoever places it (the row's title) where it matters.
    property string name: ""
    Accessible.role: Accessible.CheckBox
    Accessible.name: root.name
    Accessible.checkable: true
    Accessible.checked: root.checked
    Accessible.onToggleAction: root.toggled()
    Accessible.onPressAction: root.toggled()

    implicitWidth: 36
    implicitHeight: 20
    radius: height / 2
    color: root.checked ? Theme.accent : Theme.track
    anchors.verticalCenter: parent ? parent.verticalCenter : undefined
    Behavior on color { ColorAnimation { duration: 120 } }

    Rectangle {
        width: parent.height - 4
        height: width
        radius: width / 2
        y: 2
        x: root.checked ? parent.width - width - 2 : 2
        // Dark knob on the light accent track while on (Pro look).
        color: root.checked ? Theme.textOnLight : Theme.text
        Behavior on color { ColorAnimation { duration: 120 } }
        Behavior on x { NumberAnimation { duration: Theme.dur(120); easing.type: Easing.OutCubic } }
    }
    MouseArea {
        anchors.fill: parent
        anchors.margins: -4
        cursorShape: Qt.PointingHandCursor
        onClicked: root.toggled()
    }
}
