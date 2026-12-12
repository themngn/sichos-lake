import QtQuick
import Quickshell
import Quickshell.Wayland
import Quickshell.Io

// SUPER+SHIFT+R: Screen Recording's quick options before it starts (SUPER+R
// skips this and records the pointer's screen with the saved settings).
// screen-record.py `options` opens it through IPC "recordoptions" on the
// monitor under the pointer -- or stops a running recording instead, or
// records at once when the shell is down.
// Choices start at the saved settings and apply to *this* recording only
// (passed as screen-record.py start flags): SUPER+R means "my usual", and a
// one-off "AV1 + mic" shouldn't quietly change it. Defaults are edited in
// Settings > Apps > Screen Recording ("Settings…" here opens it).
// Keys: Up/Down (Tab) move between rows, Left/Right change the row's value,
// Enter records, Esc (or a click outside) cancels. The card closes before
// the recorder starts, so it's never in the video -- and it is NOT in the
// no_screen_share "sichos-recording" namespace: this window covers the whole
// monitor, and a screenshot of it would be one black box.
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

    // This recording's choices: area (here | choose) + screen-record.py's
    // override keys.
    property var opts: ({})
    property int selected: 0

    function open(screenName) {
        menu.screen = Quickshell.screens.find(s => s.name === screenName) ?? Quickshell.screens[0]
        const s = ScreenRecord.settings
        menu.opts = ScreenRecord.fixed({
            area: s.area === "ask" ? "choose" : "here",
            audio: s.audio, mic: s.mic, format: s.format, codec: s.codec,
            encoder: s.encoder, quality: s.quality, fps: s.fps
        }, "")
        menu.selected = 0
        ScreenRecord.refreshMics()
        menu.visible = true
        keys.forceActiveFocus()
    }
    function set(key, value) {
        const o = Object.assign({}, menu.opts)
        o[key] = value
        menu.opts = ScreenRecord.fixed(o, key)
    }
    function stepValue(row, d) {
        const vals = row.options.map(o => o.value)
        const i = vals.indexOf(menu.opts[row.key])
        const n = vals.length
        menu.set(row.key, vals[((i < 0 ? 0 : i) + d + n) % n])
    }
    function record() {
        // Closed first, and the recorder started a moment later: the
        // card's surface is gone before the first frame (and slurp's
        // overlay doesn't come up over it for "Choose").
        menu.visible = false
        startTimer.where = menu.opts.area === "choose" ? ["--choose"] : ["--output", menu.screen.name]
        startTimer.restart()
    }
    Timer {
        id: startTimer
        property var where: []
        interval: 120
        onTriggered: ScreenRecord.startWith(startTimer.where, menu.opts)
    }

    // The Microphone row comes and goes with the audio choice.
    onRowsChanged: menu.selected = Math.min(menu.selected, menu.rows.length - 1)
    readonly property bool micUsed: menu.opts.audio === "mic" || menu.opts.audio === "both"
    readonly property var rows: [
        { key: "area", label: "Area", options: [{ value: "here", label: "This screen" }, { value: "choose", label: "Choose…" }],
          note: menu.opts.area === "choose" ? "Click a screen or drag an area next" : "" },
        { key: "audio", label: "Audio", options: [{ value: "none", label: "None" }, { value: "desktop", label: "Desktop" },
            { value: "mic", label: "Mic" }, { value: "both", label: "Both" }] },
        // A stepper, not a segmented: device names are long.
        { key: "mic", label: "Microphone", stepper: true, hidden: !menu.micUsed,
          options: [{ value: "", label: "Default" }].concat(ScreenRecord.mics) },
        { key: "format", label: "Format", options: [{ value: "mp4", label: "MP4" }, { value: "mkv", label: "MKV" }, { value: "webm", label: "WebM" }] },
        { key: "codec", label: "Codec", options: [{ value: "h264", label: "H.264" }, { value: "hevc", label: "HEVC" }, { value: "av1", label: "AV1" }],
          note: menu.opts.format === "webm" ? "WebM is AV1 only" : "" },
        { key: "encoder", label: "Encoder", options: [{ value: "gpu", label: "GPU" }, { value: "cpu", label: "CPU" }],
          note: menu.opts.encoder === "cpu" ? "CPU encodes H.264 only, and works the processor hard" : "" },
        { key: "quality", label: "Quality", options: [{ value: "medium", label: "Medium" }, { value: "high", label: "High" },
            { value: "very_high", label: "Very high" }, { value: "ultra", label: "Ultra" }] },
        { key: "fps", label: "Frame rate", options: [{ value: 30, label: "30 fps" }, { value: 60, label: "60 fps" }] }
        // Webcam (later): a "Camera" row here (Off / a v4l2 device, plus a
        // corner). gsr records one video source, so picture-in-picture has
        // to be a quickshell camera surface on the recorded screen that
        // the workspace capture draws -- i.e. NOT in the "sichos-recording"
        // namespace (that one's no_screen_share, so it would be left out).
        // The supervisor would show it with the border/pill; a region
        // recording would have to place it inside the region.
    ].filter(r => !r.hidden)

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
            const n = menu.rows.length
            if (event.key === Qt.Key_Escape) menu.visible = false
            else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) menu.record()
            else if (event.key === Qt.Key_Down || event.key === Qt.Key_Tab) menu.selected = (menu.selected + 1) % n
            else if (event.key === Qt.Key_Up || event.key === Qt.Key_Backtab) menu.selected = (menu.selected - 1 + n) % n
            else if (event.key === Qt.Key_Right) menu.stepValue(menu.rows[menu.selected], 1)
            else if (event.key === Qt.Key_Left) menu.stepValue(menu.rows[menu.selected], -1)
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
        width: 480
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

            Repeater {
                model: menu.rows
                delegate: Rectangle {
                    id: rowItem
                    required property var modelData
                    required property int index
                    readonly property bool isSel: menu.selected === rowItem.index
                    width: col.width
                    height: rowCol.implicitHeight + 10
                    radius: Theme.controlRadius
                    color: rowItem.isSel ? Theme.selectedFill : "transparent"

                    MouseArea {
                        anchors.fill: parent
                        onPressed: menu.selected = rowItem.index
                    }
                    Column {
                        id: rowCol
                        x: 10
                        width: parent.width - 20
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 2
                        Item {
                            width: parent.width
                            height: Theme.controlHeight + 4
                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                text: rowItem.modelData.label
                                color: Theme.text
                                font.family: Theme.uiFontFamily
                                font.pixelSize: Theme.fontSize - 1
                                font.bold: rowItem.isSel
                            }
                            Segmented {
                                visible: !rowItem.modelData.stepper
                                anchors.right: parent.right
                                anchors.verticalCenter: parent.verticalCenter
                                width: 300
                                options: rowItem.modelData.options
                                current: menu.opts[rowItem.modelData.key]
                                onPicked: v => { menu.selected = rowItem.index; menu.set(rowItem.modelData.key, v) }
                            }
                            Row {
                                visible: !!rowItem.modelData.stepper
                                anchors.right: parent.right
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: 6
                                StepButton { glyph: "\u{f0141}"; name: "Previous microphone"; onClicked: menu.stepValue(rowItem.modelData, -1) }
                                Text {
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: 300 - 2 * (Theme.controlHeight + 2) - 12
                                    horizontalAlignment: Text.AlignHCenter
                                    elide: Text.ElideRight
                                    text: ScreenRecord.micLabel(menu.opts.mic)
                                    color: Theme.text
                                    font.family: Theme.uiFontFamily
                                    font.pixelSize: Theme.fontSize - 2
                                }
                                StepButton { glyph: "\u{f0142}"; name: "Next microphone"; onClicked: menu.stepValue(rowItem.modelData, 1) }
                            }
                        }
                        Text {
                            visible: !!rowItem.modelData.note
                            width: parent.width
                            horizontalAlignment: Text.AlignRight
                            text: rowItem.modelData.note || ""
                            color: Theme.textDim
                            font.family: Theme.uiFontFamily
                            font.pixelSize: Theme.fontSize - 3
                        }
                    }
                }
            }

            Item {
                width: col.width
                height: Theme.controlHeight + 12 + Theme.sectionSpacing - 4

                Text {
                    anchors.left: parent.left
                    anchors.leftMargin: 10
                    anchors.bottom: parent.bottom
                    anchors.bottomMargin: 8
                    text: "Settings…"
                    color: setArea.containsMouse ? Theme.text : Theme.textMuted
                    font.family: Theme.uiFontFamily
                    font.pixelSize: Theme.fontSize - 2
                    font.underline: setArea.containsMouse
                    MouseArea {
                        id: setArea
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            menu.visible = false
                            Quickshell.execDetached(["quickshell", "ipc", "call", "settings", "open", "screen-recording"])
                        }
                    }
                }
                Row {
                    anchors.right: parent.right
                    anchors.bottom: parent.bottom
                    spacing: 8
                    Rectangle {
                        width: cancelText.implicitWidth + 28
                        height: Theme.controlHeight + 6
                        radius: Theme.controlRadius
                        color: cancelArea.containsMouse ? Theme.hoverFill : "transparent"
                        border.color: Theme.controlBorder
                        border.width: 1
                        Text {
                            id: cancelText
                            anchors.centerIn: parent
                            text: "Cancel"
                            color: Theme.text
                            font.family: Theme.uiFontFamily
                            font.pixelSize: Theme.fontSize - 1
                        }
                        MouseArea {
                            id: cancelArea
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: menu.visible = false
                        }
                    }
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
