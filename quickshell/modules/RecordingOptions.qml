import QtQuick
import Quickshell
import Quickshell.Wayland
import Quickshell.Io

// SUPER+SHIFT+R: Screen Recording's settings card, then Record (SUPER+R
// skips it and records the pointer's screen with the same settings).
// screen-record.py `options` opens it through IPC "recordoptions" on the
// monitor under the pointer -- or stops a running recording instead, or
// records at once when the shell is down.
// Like the capture toolbars of other systems (macOS's Options menu, GNOME's
// screenshot UI, Game Bar) it *is* the settings: the rows are
// RecordingSettingsRows, the same ones the recording pill's gear opens while
// a recording runs, and every change is saved at once (screen-recording.json,
// also the Settings page's). Rarely changed rows sit under "More options",
// which stays as it was left.
// Keys: Up/Down (Tab) move between rows, Left/Right change the row's value
// (or open/close "More options"), Enter records -- on the folder row it edits
// the path instead (Enter saves, Esc reverts) -- and Esc (or a click outside)
// closes. The card closes before the recorder starts, so it's never in the
// video -- and it is NOT in the no_screen_share "sichos-recording"
// namespace: this window covers the whole monitor, and a screenshot of it
// would be one black box.
PanelWindow {
    id: menu
    WlrLayershell.namespace: "sichos-recording-options"
    WlrLayershell.layer: WlrLayer.Overlay
    screen: Quickshell.screens[0]
    visible: false
    focusable: true
    exclusionMode: ExclusionMode.Ignore
    anchors { top: true; left: true; right: true; bottom: true }
    color: "transparent"

    property int selected: 0

    function open(screenName) {
        menu.screen = Quickshell.screens.find(s => s.name === screenName) ?? Quickshell.screens[0]
        menu.selected = 0
        ScreenRecord.refreshMics()
        menu.visible = true
        keys.forceActiveFocus()
    }
    function record() {
        // Closed first, and the recorder started a moment later: the
        // card's surface is gone before the first frame (and slurp's
        // overlay doesn't come up over it for "Choose").
        menu.visible = false
        startTimer.where = rows.cur.area === "ask" ? ["--choose"] : ["--output", menu.screen.name]
        startTimer.opts = rows.cur
        startTimer.restart()
    }
    Timer {
        id: startTimer
        property var where: []
        property var opts: ({})
        interval: 120
        onTriggered: ScreenRecord.startWith(startTimer.where, startTimer.opts)
    }

    IpcHandler {
        target: "recordoptions"
        function open(screen: string): void {
            if (ScreenRecord.recording) ScreenRecord.stop()
            else menu.open(screen)
        }
        function close(): void { menu.visible = false }
    }

    Item {
        id: keys
        focus: true
        Keys.onPressed: event => {
            const n = rows.rows.length
            const row = rows.rows[menu.selected]
            if (event.key === Qt.Key_Escape) menu.visible = false
            else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) { if (rows.enter() === "record") menu.record() }
            else if (event.key === Qt.Key_Down || event.key === Qt.Key_Tab) menu.selected = (menu.selected + 1) % n
            else if (event.key === Qt.Key_Up || event.key === Qt.Key_Backtab) menu.selected = (menu.selected - 1 + n) % n
            else if (event.key === Qt.Key_Right) rows.stepValue(row, 1)
            else if (event.key === Qt.Key_Left) rows.stepValue(row, -1)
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
        width: 500
        height: col.implicitHeight + 2 * Theme.surfacePadding
        radius: Theme.surfaceSquircleRadius
        // Solid: this namespace gets none of sichos-glass's blur.
        color: Theme.surface
        borderColor: Theme.surfaceBorder
        borderWidth: Theme.surfaceBorderWidth

        MouseArea { anchors.fill: parent }

        Column {
            id: col
            x: Theme.surfacePadding
            y: Theme.surfacePadding
            width: parent.width - 2 * Theme.surfacePadding
            spacing: 4

            Row {
                spacing: 8
                bottomPadding: Theme.sectionSpacing - 4
                HeaderIcon { anchors.verticalCenter: parent.verticalCenter; glyph: "\u{f044a}" }
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: "Screen Recording"
                    color: Theme.text
                    font.family: Theme.uiFontFamily
                    font.pixelSize: Theme.fontSize
                    font.bold: true
                }
            }

            RecordingSettingsRows {
                id: rows
                width: col.width
                selected: menu.selected
                onSelectedRow: i => menu.selected = i
                onFolderOpened: menu.visible = false
                onEditDone: keys.forceActiveFocus()
            }

            Item {
                width: col.width
                height: Theme.controlHeight + 12 + Theme.sectionSpacing - 4

                Text {
                    anchors.left: parent.left
                    anchors.leftMargin: 10
                    anchors.bottom: parent.bottom
                    anchors.bottomMargin: 8
                    text: "Saved for next time · SUPER+R records with these"
                    color: Theme.textDim
                    font.family: Theme.uiFontFamily
                    font.pixelSize: Theme.fontSize - 3
                }
                Row {
                    anchors.right: parent.right
                    anchors.bottom: parent.bottom
                    spacing: 8
                    Rectangle {
                        width: recRow.implicitWidth + 28
                        height: Theme.controlHeight + 6
                        radius: Theme.controlRadius
                        color: Theme.danger
                        opacity: recArea.containsMouse ? 0.85 : 1
                        Row {
                            id: recRow
                            anchors.centerIn: parent
                            spacing: 6
                            Rectangle { anchors.verticalCenter: parent.verticalCenter; width: 8; height: 8; radius: 4; color: "white" }
                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                text: "Record"
                                color: "white"
                                font.family: Theme.uiFontFamily
                                font.pixelSize: Theme.fontSize - 1
                                font.bold: true
                            }
                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                text: "⏎"
                                color: Qt.rgba(1, 1, 1, 0.7)
                                font.family: Theme.uiFontFamily
                                font.pixelSize: Theme.fontSize - 2
                            }
                        }
                        MouseArea {
                            id: recArea
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: menu.record()
                        }
                    }
                }
            }
        }
    }
}
