import QtQuick

// The bar's clock. A click opens the split hub's Today card (TodayCard --
// month calendar and agenda) hanging from here, or closes it; while another
// hub card is open, hovering it moves the card here (ShellState.hoverHubCard).
// The weather that used to ride along after the time is its own bar item
// now (WeatherButton, with its own card).
Pill {
    id: root
    property date now: new Date()
    property string screenName: ""

    readonly property bool cardOpen: ShellState.activePopup === "hub-today" && ShellState.activePopupScreen === root.screenName

    Timer {
        interval: 1000
        running: true
        repeat: true
        onTriggered: root.now = new Date()
    }

    onClicked: ShellState.toggleHubCard("hub-today", root.screenName)
    onHoveredChanged: if (root.hovered) ShellState.hoverHubCard("hub-today", root.screenName)

    // The full date (the bar shows "Sat 31").
    tooltipText: Qt.formatDate(root.now, "dddd, d MMMM yyyy")

    Text {
        anchors.verticalCenter: parent ? parent.verticalCenter : undefined
        text: Qt.formatDateTime(root.now, TimeRegion.use24Hour ? "ddd dd  HH:mm" : "ddd dd  h:mm AP")
        font.family: Theme.fontFamily
        font.pixelSize: Theme.fontSize
        color: Theme.text
    }

    // Hover outline, and held while its card is open, so the card reads as
    // hanging from the clock. An explicit parent rather than a child --
    // Pill's default property would lay it out next to the text.
    readonly property Item _highlight: BarItemHighlight { parent: root; held: root.cardOpen }
}
