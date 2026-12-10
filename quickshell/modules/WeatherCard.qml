import QtQuick

// The split hub's Weather card, dropping from the weather after the clock
// (WeatherButton): current conditions, the next hours and the week, from the
// Weather singleton (weather.py's data).
MorphContent {
    id: root

    property string screenName: ""
    readonly property int contentWidth: 292

    shown: ShellState.activePopup === "hub-weather" && ShellState.activePopupScreen === root.screenName

    implicitWidth: root.contentWidth + 2 * Theme.surfacePadding
    implicitHeight: ws.implicitHeight + 2 * Theme.surfacePadding

    // Swallows clicks on the card's empty areas.
    MouseArea { anchors.fill: parent }

    WeatherSection {
        id: ws
        x: Theme.surfacePadding
        y: Theme.surfacePadding
        width: root.contentWidth
    }
}
