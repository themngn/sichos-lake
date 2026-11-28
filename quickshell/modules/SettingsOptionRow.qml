import QtQuick

// Settings app: one choice of several, as a row with a radio mark -- for
// choices that need a line of explanation each (Private DNS), where a
// segmented control would have nowhere to put it. Clicking anywhere on
// the row picks it.
SettingsRow {
    id: o
    property bool checked: false
    active: o.checked
    selected: o.checked
    Rectangle {
        anchors.verticalCenter: parent ? parent.verticalCenter : undefined
        width: 18
        height: 18
        radius: 9
        color: "transparent"
        border.width: 2
        border.color: o.checked ? Theme.accent : Theme.textDim
        opacity: o.busy ? 0.5 : 1 // PageRow.busy
        Rectangle {
            anchors.centerIn: parent
            width: 8
            height: 8
            radius: 4
            visible: o.checked
            color: Theme.accent
        }
    }
}
