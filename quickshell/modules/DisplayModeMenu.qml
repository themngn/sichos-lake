import QtQuick
import Quickshell
import Quickshell.Wayland
import Quickshell.Io
import Quickshell.Hyprland

// SUPER+P: the four ways to use a laptop panel with external monitors
// (DisplayMode), as Windows' Win+P offers them. Opens on the focused monitor
// with the current mode highlighted; SUPER+P again or the arrows move on,
// and the highlighted mode applies once they've been left alone for a second
// (as Win+P does) -- each step restarts that, so stepping past "Built-in
// only" doesn't blank a screen. Enter or a click applies at once, Esc or a
// click outside closes without changing anything.
PanelWindow {
    id: menu
    // Blurred behind by the "sichos-glass" layer rule (hypr/window_rules.lua).
    WlrLayershell.namespace: "sichos-glass"
    WlrLayershell.layer: WlrLayer.Overlay

    screen: Quickshell.screens[0]
    visible: false
    focusable: true
    anchors { top: true; left: true; right: true; bottom: true }
    color: "transparent"

    property int selected: 0

    function open() {
        const mon = Hyprland.focusedMonitor
        menu.screen = Quickshell.screens.find(s => s.name === mon?.name) ?? Quickshell.screens[0]
        menu.selected = Math.max(0, DisplayMode.modes.findIndex(m => m.value === DisplayMode.mode))
        menu.visible = true
        keys.forceActiveFocus()
    }
    function step(d) {
        const n = DisplayMode.modes.length
        menu.selected = (menu.selected + d + n) % n
        settle.restart()
    }
    function apply(i) {
        // Closed first: the screen it's on may be about to switch off
        menu.visible = false
        DisplayMode.set(DisplayMode.modes[i].value)
    }
    // Opening alone starts nothing -- only a step does, so SUPER+P to look
    // and then Esc stays harmless
    onVisibleChanged: if (!menu.visible) settle.stop()
    Timer {
        id: settle
        interval: 1000
        onTriggered: {
            if (!menu.visible) return
            // Stepped all the way round back to the mode it's in: just
            // close, re-applying it would flicker the outputs for nothing
            if (DisplayMode.modes[menu.selected].value === DisplayMode.mode) menu.visible = false
            else menu.apply(menu.selected)
        }
    }

    IpcHandler {
        target: "displaymenu"
        function toggle(): void {
            if (menu.visible) menu.step(1)
            // Nothing to pick between: say so rather than offer dead choices
            else if (!DisplayMode.available)
                Quickshell.execDetached(["quickshell", "ipc", "call", "displaymode", "pop", "nomonitor"])
            else menu.open()
        }
        function close(): void { menu.visible = false }
    }
    // The list of outputs is kept by DisplayConfig; creating it at startup
    // means it's there by the first SUPER+P
    Component.onCompleted: DisplayConfig.refresh()

    Item {
        id: keys
        focus: true
        Keys.onPressed: event => {
            if (event.key === Qt.Key_Escape) menu.visible = false
            else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Space) menu.apply(menu.selected)
            else if (event.key === Qt.Key_Down || event.key === Qt.Key_Right || event.key === Qt.Key_Tab) menu.step(1)
            else if (event.key === Qt.Key_Up || event.key === Qt.Key_Left || event.key === Qt.Key_Backtab) menu.step(-1)
            else if (event.key >= Qt.Key_1 && event.key < Qt.Key_1 + DisplayMode.modes.length) menu.apply(event.key - Qt.Key_1)
            else return
            event.accepted = true
        }
    }

    MouseArea {
        anchors.fill: parent
        onClicked: menu.visible = false
    }

    Squircle {
        id: card
        SurfaceAppear { target: card; shown: menu.visible; origin: Item.Center }
        anchors.centerIn: parent
        width: 360
        height: col.implicitHeight + 2 * Theme.surfacePadding
        radius: Theme.surfaceSquircleRadius
        color: Theme.surfaceFor(menu.screen)
        borderColor: Theme.surfaceBorder
        borderWidth: Theme.surfaceBorderWidth

        MouseArea { anchors.fill: parent }

        Column {
            id: col
            x: Theme.surfacePadding
            y: Theme.surfacePadding
            width: parent.width - 2 * Theme.surfacePadding
            spacing: 6

            Row {
                spacing: 8
                bottomPadding: Theme.sectionSpacing - 6
                HeaderIcon { anchors.verticalCenter: parent.verticalCenter; glyph: "\u{f0379}" }
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: "Multiple displays"
                    color: Theme.text
                    font.family: Theme.uiFontFamily
                    font.pixelSize: Theme.fontSize
                    font.bold: true
                }
            }
            Repeater {
                model: DisplayMode.modes
                delegate: PageRow {
                    required property var modelData
                    required property int index
                    width: col.width
                    glyph: modelData.value === "internal" ? "\u{f0322}" : "\u{f0379}"
                    title: modelData.label
                    subtitle: modelData.note
                    active: DisplayMode.mode === modelData.value
                    selected: menu.selected === index
                    onClicked: menu.apply(index)
                }
            }
        }
    }
}
