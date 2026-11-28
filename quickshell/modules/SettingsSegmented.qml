import QtQuick

// Segmented for the Settings app: on a row or card (Theme.settingsFill), so
// its track is a shade lighter; as wide as its labels need unless a page
// sets a width (a card's full width).
Segmented {
    fill: Theme.settingsTint(Qt.rgba(1, 1, 1, 0.07))
    labelSize: Theme.fontSize - 1
    height: 30
    width: implicitWidth
}
