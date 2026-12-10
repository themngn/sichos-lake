import QtQuick

// The current weather right after the clock (glyph + temperature), opening
// the split hub's Weather card (WeatherCard). Its data is the bar's hidden
// Weather pill (weather.py). Hidden until there's data.
Pill {
    id: root
    property string screenName: ""
    // The bar's Weather pill (Bar.qml).
    property var weather: null

    readonly property bool _haveWeather: !!root.weather && root.weather.haveData
    readonly property bool cardOpen: ShellState.activePopup === "hub-weather" && ShellState.activePopupScreen === root.screenName

    visible: root._haveWeather
    tooltipText: root._haveWeather ? root.weather.textFor(root.weather.code) : ""

    onClicked: ShellState.toggleHubCard("hub-weather", root.screenName)
    onHoveredChanged: if (root.hovered) ShellState.hoverHubCard("hub-weather", root.screenName)

    Text {
        // Centred, not top-aligned: the glyph's large font makes the Row
        // taller than the bar, and an unanchored Text sits at its top.
        anchors.verticalCenter: parent ? parent.verticalCenter : undefined
        text: root._haveWeather ? root.weather.iconFor(root.weather.code, root.weather.isDay) : ""
        font.family: Theme.fontFamily
        // Same size the Weather pill gave it (barIconScale like every bar icon).
        font.pixelSize: Theme.fontSize * 2 * Theme.barIconScale
        color: Theme.text
    }
    Text {
        anchors.verticalCenter: parent ? parent.verticalCenter : undefined
        text: root._haveWeather ? Math.round(root.weather.tempC) + "°C" : ""
        font.family: Theme.fontFamily
        font.pixelSize: Theme.fontSize
        color: Theme.text
    }

    readonly property Item _highlight: BarItemHighlight { parent: root; held: root.cardOpen }
}
