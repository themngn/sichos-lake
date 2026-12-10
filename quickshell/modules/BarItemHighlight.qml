import QtQuick

// The hover outline behind a hub card's bar item (clock, weather, bell, track),
// held while its card is open so the card reads as hanging from it. Assign it
// to a property with `parent:` the Pill -- as a plain child, Pill's default
// property would lay it out next to the item's text.
Rectangle {
    // Whether the item's card is open.
    property bool held: false

    z: -1
    anchors.fill: parent
    anchors.topMargin: 2
    anchors.bottomMargin: 2
    radius: Theme.barItemRadius
    color: Theme.barItemHover
    opacity: (parent && parent.hovered) || held ? 1 : 0
    Behavior on opacity { NumberAnimation { duration: 120; easing.type: Easing.OutQuad } }
}
