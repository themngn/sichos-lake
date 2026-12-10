import QtQuick

// The split hub's Weather card, dropping from the weather after the clock
// (WeatherButton): current conditions, the next hours and the week, from the
// bar's hidden Weather pill (weather.py's data). Opens with its details out,
// and is sized for them either way, so folding them doesn't resize it.
MorphContent {
    id: root

    property string screenName: ""
    // The bar's Weather pill (Bar.qml), the data source.
    property var weather: null
    readonly property int contentWidth: 292

    shown: ShellState.activePopup === "hub-weather" && ShellState.activePopupScreen === root.screenName
    onShownChanged: if (root.shown) ws.expanded = true

    implicitWidth: root.contentWidth + 2 * Theme.surfacePadding
    implicitHeight: (ws.ready ? ws.expandedHeight : ws.implicitHeight) + 2 * Theme.surfacePadding

    // Swallows clicks on the card's empty areas.
    MouseArea { anchors.fill: parent }

    WeatherSection {
        id: ws
        x: Theme.surfacePadding
        y: Theme.surfacePadding
        width: root.contentWidth
        weather: root.weather
        expanded: true
    }
}
