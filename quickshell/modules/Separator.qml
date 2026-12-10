import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Hyprland
import Quickshell.Widgets

Item {
    property bool trailingPad: true
    width: (trailingPad ? 2 : 1) * Theme.surfacePadding + 1
    height: parent ? parent.height : 0
    Rectangle {
        x: Theme.surfacePadding
        y: Theme.surfacePadding
        width: 1
        height: parent.height - 2 * Theme.surfacePadding
        color: Theme.separator
    }
}
