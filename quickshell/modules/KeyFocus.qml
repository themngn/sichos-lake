import QtQuick

// Makes its parent control reachable from the keyboard (KeyNav) and names
// it for assistive technology: fills the parent, draws a focus ring around
// it while it's the keyboard's current control, and says what Enter
// (`activate`), Shift+Enter / Menu (`openPage`) and Left/Right (`adjust`,
// with -1 / +1) do -- the same calls as the control's own mouse handlers.
Item {
    id: kf
    property QtObject nav: null
    property string name: ""
    property string description: ""
    property int role: Accessible.Button
    property bool checkable: false
    property bool checked: false
    property bool keyEnabled: true
    property var activate: null
    property var openPage: null
    property var adjust: null
    property real ringRadius: parent && parent.radius !== undefined ? parent.radius : Theme.controlRadius
    readonly property bool focused: !!kf.nav && kf.nav.active && kf.nav.current === kf

    anchors.fill: parent
    z: 100

    Accessible.role: kf.role
    Accessible.name: kf.name
    Accessible.description: kf.description
    Accessible.checkable: kf.checkable
    Accessible.checked: kf.checked
    Accessible.focusable: true
    Accessible.focused: kf.focused
    Accessible.onPressAction: if (kf.activate) kf.activate()
    Accessible.onToggleAction: if (kf.activate) kf.activate()
    Accessible.onIncreaseAction: if (kf.adjust) kf.adjust(1)
    Accessible.onDecreaseAction: if (kf.adjust) kf.adjust(-1)

    Rectangle {
        visible: kf.focused
        anchors.fill: parent
        anchors.margins: -Theme.focusRingGap - Theme.focusRingWidth
        radius: kf.ringRadius + Theme.focusRingGap + Theme.focusRingWidth
        color: "transparent"
        border.color: Theme.focusRing
        border.width: Theme.focusRingWidth
    }

    Component.onCompleted: if (kf.nav) kf.nav.register(kf)
    Component.onDestruction: if (kf.nav) kf.nav.unregister(kf)
}
