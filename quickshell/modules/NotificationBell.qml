import QtQuick

// The bell between the toggle row and the clock: opens the
// split hub's Notifications card (NotificationsCard). Shows how many are in
// the history, and the crossed-out bell while Do Not Disturb is on.
Pill {
    id: root
    property string screenName: ""

    readonly property int count: NotificationHistory.entries.length
    readonly property bool cardOpen: ShellState.activePopup === "hub-notifications" && ShellState.activePopupScreen === root.screenName

    tooltipText: ShellState.notificationsMuted ? "Notifications · Do Not Disturb" : "Notifications"
    accessibleName: root.tooltipText + (root.count > 0 ? ", " + root.count : "")

    onClicked: ShellState.toggleHubCard("hub-notifications", root.screenName)
    onHoveredChanged: if (root.hovered) ShellState.hoverHubCard("hub-notifications", root.screenName)

    BarIcon {
        anchors.verticalCenter: parent ? parent.verticalCenter : undefined
        glyph: ShellState.notificationsMuted ? "\u{f009b}" : "\u{f009a}" // bell_off / bell
        // Ink heights per 1000 units, from HeaderIcon's measured table (70 / 61 at 100px).
        pixelSize: Theme.barIconInkHeight * 1000 / (ShellState.notificationsMuted ? 610 : 700)
    }
    Text {
        visible: root.count > 0
        anchors.verticalCenter: parent ? parent.verticalCenter : undefined
        text: "" + root.count
        font.family: Theme.fontFamily
        font.pixelSize: Theme.fontSize - 2
        color: Theme.textMuted
    }

    readonly property Item _highlight: BarItemHighlight { parent: root; held: root.cardOpen }
}
