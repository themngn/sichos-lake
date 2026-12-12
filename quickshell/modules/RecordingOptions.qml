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
// screenshot UI, Game Bar) it *is* the settings: every change is saved to
// screen-recording.json at once (ScreenRecord.settings, the same file
// Settings > Apps > Screen Recording edits) and is what SUPER+R uses next
// time. Rarely changed rows sit under "More options", which stays as it was
// left.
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

    readonly property var st: ScreenRecord.settings
    // The saved settings as gsr will take them (format/codec/encoder limit
    // each other: ScreenRecord.fixed).
    readonly property var cur: ScreenRecord.fixed({
        area: menu.st.area, audio: menu.st.audio, mic: menu.st.mic, format: menu.st.format,
        codec: menu.st.codec, encoder: menu.st.encoder, quality: menu.st.quality,
        bitrate: menu.st.bitrate, fps: menu.st.fps, cursor: menu.st.cursor, folder: menu.st.folder
    }, "")
    property int selected: 0

    function open(screenName) {
        menu.screen = Quickshell.screens.find(s => s.name === screenName) ?? Quickshell.screens[0]
        menu.selected = 0
        ScreenRecord.refreshMics()
        menu.visible = true
        keys.forceActiveFocus()
    }
    function set(key, value) {
        const o = Object.assign({}, menu.cur)
        o[key] = value
        const r = ScreenRecord.fixed(o, key)
        for (const k in r)
            if (menu.st[k] !== undefined && menu.st[k] !== r[k]) menu.st[k] = r[k]
    }
    function stepValue(row, d) {
        if (row.kind === "more") { menu.st.showOptions = !menu.st.showOptions; return }
        if (!row.options) return
        const vals = row.options.map(o => o.value)
        const i = vals.indexOf(menu.cur[row.key])
        const n = vals.length
        // Steppers stop at the ends (a bitrate shouldn't wrap 60 -> 2);
        // segmented rows wrap like the other cards.
        const j = row.kind === "stepper" ? Math.max(0, Math.min(n - 1, (i < 0 ? 0 : i) + d))
            : ((i < 0 ? 0 : i) + d + n) % n
        menu.set(row.key, vals[j])
    }
    function record() {
        // Closed first, and the recorder started a moment later: the
        // card's surface is gone before the first frame (and slurp's
        // overlay doesn't come up over it for "Choose").
        menu.visible = false
        startTimer.where = menu.cur.area === "ask" ? ["--choose"] : ["--output", menu.screen.name]
        startTimer.opts = menu.cur
        startTimer.restart()
    }
    Timer {
        id: startTimer
        property var where: []
        property var opts: ({})
        interval: 120
        onTriggered: ScreenRecord.startWith(startTimer.where, startTimer.opts)
    }

    readonly property bool micUsed: menu.cur.audio === "mic" || menu.cur.audio === "both"
    readonly property bool custom: menu.cur.quality === "custom"
    readonly property var bitrateOptions: {
        const steps = ScreenRecord.bitrateSteps.slice()
        if (!steps.includes(menu.cur.bitrate)) steps.push(menu.cur.bitrate)
        return steps.sort((a, b) => a - b).map(v => ({ value: v, label: ScreenRecord.rateText(v) }))
    }
    readonly property string sizeNote: {
        const total = menu.cur.bitrate + ScreenRecord.audioKbps(menu.cur.audio, menu.cur.format)
        return "Constant bitrate: about " + Math.round(ScreenRecord.mbPerMin(total)) + " MB a minute"
            + (menu.cur.audio === "none" ? "" : ", audio included")
    }
    // Rows: kind "seg" (Segmented, the default), "stepper" (‹ value ›, for
    // long or many values), "more" (the disclosure) and "folder".
    readonly property var rows: [
        { key: "area", label: "Area", options: [{ value: "screen", label: "This screen" }, { value: "ask", label: "Choose…" }],
          note: menu.cur.area === "ask" ? "Click a screen or drag an area next" : "" },
        { key: "audio", label: "Audio", options: [{ value: "none", label: "None" }, { value: "desktop", label: "Desktop" },
            { value: "mic", label: "Mic" }, { value: "both", label: "Both" }] },
        { key: "mic", label: "Microphone", kind: "stepper", hidden: !menu.micUsed,
          options: [{ value: "", label: "Default" }].concat(ScreenRecord.mics) },
        { key: "quality", label: "Quality", options: [{ value: "medium", label: "Medium" }, { value: "high", label: "High" },
            { value: "very_high", label: "Very high" }, { value: "ultra", label: "Ultra" }, { value: "custom", label: "Custom" }],
          // The presets are constant quality: what they take follows the
          // screen (measured 0.6-3.4 Mbit/s on a near-still desktop, in
          // no order), so no number is offered for them.
          note: menu.custom ? "" : "Constant quality: the size follows what's on screen; the controls show the real rate" },
        { key: "bitrate", label: "Bitrate", kind: "stepper", hidden: !menu.custom, options: menu.bitrateOptions,
          note: menu.sizeNote },
        { key: "cursor", label: "Pointer", options: [{ value: false, label: "Hidden" }, { value: true, label: "Shown" }] },
        // Webcam (later): a "Camera" row here (Off / a v4l2 device, plus a
        // corner). gsr records one video source, so picture-in-picture has
        // to be a quickshell camera surface on the recorded screen that
        // the workspace capture draws -- i.e. NOT in the "sichos-recording"
        // namespace (that one's no_screen_share, so it would be left out).
        // The supervisor would show it with the border/pill; a region
        // recording would have to place it inside the region.
        { key: "more", label: "More options", kind: "more" },
        { key: "format", label: "Format", hidden: !menu.st.showOptions,
          options: [{ value: "mp4", label: "MP4" }, { value: "mkv", label: "MKV" }, { value: "webm", label: "WebM" }] },
        { key: "codec", label: "Codec", hidden: !menu.st.showOptions,
          options: [{ value: "h264", label: "H.264" }, { value: "hevc", label: "HEVC" }, { value: "av1", label: "AV1" }],
          note: menu.cur.format === "webm" ? "WebM is AV1 only"
              : menu.custom ? "AV1 doesn't keep to a set bitrate here; picking it goes back to Very high" : "" },
        { key: "encoder", label: "Encoder", hidden: !menu.st.showOptions,
          options: [{ value: "gpu", label: "GPU" }, { value: "cpu", label: "CPU" }],
          note: menu.cur.encoder === "cpu" ? "CPU encodes H.264 only, and works the processor hard" : "" },
        { key: "fps", label: "Frame rate", hidden: !menu.st.showOptions,
          options: [{ value: 30, label: "30 fps" }, { value: 60, label: "60 fps" }] },
        { key: "folder", label: "Save to", kind: "folder", hidden: !menu.st.showOptions }
    ].filter(r => !r.hidden)
    // Rows come and go (Microphone, Bitrate, More options).
    onRowsChanged: menu.selected = Math.min(menu.selected, menu.rows.length - 1)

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
            const row = menu.rows[menu.selected]
            if (event.key === Qt.Key_Escape) menu.visible = false
            else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                if (row.kind === "folder") folderEdit.begin()
                else if (row.kind === "more") menu.stepValue(row, 1)
                else menu.record()
            }
            else if (event.key === Qt.Key_Down || event.key === Qt.Key_Tab) menu.selected = (menu.selected + 1) % n
            else if (event.key === Qt.Key_Up || event.key === Qt.Key_Backtab) menu.selected = (menu.selected - 1 + n) % n
            else if (event.key === Qt.Key_Right) menu.stepValue(row, 1)
            else if (event.key === Qt.Key_Left) menu.stepValue(row, -1)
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

            Repeater {
                model: menu.rows
                delegate: Rectangle {
                    id: rowItem
                    required property var modelData
                    required property int index
                    readonly property bool isSel: menu.selected === rowItem.index
                    readonly property string kind: rowItem.modelData.kind || "seg"
                    readonly property int ctlW: 320
                    width: col.width
                    height: rowCol.implicitHeight + 10
                    radius: Theme.controlRadius
                    color: rowItem.isSel ? Theme.selectedFill : "transparent"

                    MouseArea {
                        anchors.fill: parent
                        onPressed: menu.selected = rowItem.index
                        onClicked: if (rowItem.kind === "more") menu.stepValue(rowItem.modelData, 1)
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
                                color: rowItem.kind === "more" ? Theme.textMuted : Theme.text
                                font.family: Theme.uiFontFamily
                                font.pixelSize: Theme.fontSize - 1
                                font.bold: rowItem.isSel
                            }
                            Segmented {
                                visible: rowItem.kind === "seg"
                                anchors.right: parent.right
                                anchors.verticalCenter: parent.verticalCenter
                                width: rowItem.ctlW
                                options: rowItem.modelData.options || []
                                current: menu.cur[rowItem.modelData.key]
                                onPicked: v => { menu.selected = rowItem.index; menu.set(rowItem.modelData.key, v) }
                            }
                            Row {
                                visible: rowItem.kind === "stepper"
                                anchors.right: parent.right
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: 6
                                StepButton { glyph: "\u{f0141}"; name: "Previous"; onClicked: menu.stepValue(rowItem.modelData, -1) }
                                Text {
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: rowItem.ctlW - 2 * (Theme.controlHeight + 2) - 12
                                    horizontalAlignment: Text.AlignHCenter
                                    elide: Text.ElideRight
                                    text: {
                                        const o = (rowItem.modelData.options || []).find(x => x.value === menu.cur[rowItem.modelData.key])
                                        return o ? o.label : rowItem.modelData.key === "mic" ? ScreenRecord.micLabel(menu.cur.mic) : ""
                                    }
                                    color: Theme.text
                                    font.family: Theme.uiFontFamily
                                    font.pixelSize: Theme.fontSize - 2
                                    font.features: { "tnum": 1 }
                                }
                                StepButton { glyph: "\u{f0142}"; name: "Next"; onClicked: menu.stepValue(rowItem.modelData, 1) }
                            }
                            Text {
                                visible: rowItem.kind === "more"
                                anchors.right: parent.right
                                anchors.rightMargin: 4
                                anchors.verticalCenter: parent.verticalCenter
                                text: menu.st.showOptions ? "\u{f0143}" : "\u{f0140}" // chevron up / down
                                color: Theme.textMuted
                                font.family: Theme.fontFamily
                                font.pixelSize: Theme.fontSize + 2
                            }
                            Row {
                                visible: rowItem.kind === "folder"
                                anchors.right: parent.right
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: 6
                                Rectangle {
                                    width: rowItem.ctlW - openBtn.width - 6
                                    height: Theme.controlHeight + 4
                                    radius: Theme.controlRadius
                                    color: "transparent"
                                    border.color: rowItem.kind === "folder" && folderEdit.activeFocus ? Theme.accent : Theme.controlBorder
                                    border.width: 1
                                    clip: true
                                    TextInput {
                                        id: folderInput
                                        anchors.fill: parent
                                        anchors.leftMargin: 8
                                        anchors.rightMargin: 8
                                        verticalAlignment: TextInput.AlignVCenter
                                        text: menu.st.folder
                                        color: Theme.text
                                        selectionColor: Theme.selectedFill
                                        font.family: Theme.uiFontFamily
                                        font.pixelSize: Theme.fontSize - 2
                                        Component.onCompleted: if (rowItem.kind === "folder") folderEdit.input = folderInput
                                        onActiveFocusChanged: if (!activeFocus && rowItem.kind === "folder") folderEdit.save()
                                        Keys.onPressed: event => {
                                            if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) { folderEdit.save(); keys.forceActiveFocus() }
                                            else if (event.key === Qt.Key_Escape) { folderInput.text = menu.st.folder; keys.forceActiveFocus() }
                                            else return
                                            event.accepted = true
                                        }
                                        Text {
                                            anchors.verticalCenter: parent.verticalCenter
                                            visible: !folderInput.text && !folderInput.activeFocus
                                            text: ScreenRecord.defaultFolder.replace(Quickshell.env("HOME"), "~")
                                            color: Theme.textDim
                                            font: folderInput.font
                                        }
                                    }
                                }
                                Rectangle {
                                    id: openBtn
                                    width: openText.implicitWidth + 20
                                    height: Theme.controlHeight + 4
                                    radius: Theme.controlRadius
                                    color: openArea.containsMouse ? Theme.hoverFill : "transparent"
                                    border.color: Theme.controlBorder
                                    border.width: 1
                                    Text {
                                        id: openText
                                        anchors.centerIn: parent
                                        text: "Open"
                                        color: Theme.text
                                        font.family: Theme.uiFontFamily
                                        font.pixelSize: Theme.fontSize - 2
                                    }
                                    MouseArea {
                                        id: openArea
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: {
                                            menu.visible = false
                                            Quickshell.execDetached(["sh", "-c", "mkdir -p \"$1\" && exec nautilus \"$1\"", "sh", ScreenRecord.folder])
                                        }
                                    }
                                }
                            }
                        }
                        Text {
                            visible: !!rowItem.modelData.note
                            width: parent.width
                            horizontalAlignment: Text.AlignRight
                            wrapMode: Text.WordWrap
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

    // The folder row's field (the Repeater recreates it when rows change,
    // so it registers itself here).
    QtObject {
        id: folderEdit
        property var input: null
        readonly property bool activeFocus: !!folderEdit.input && folderEdit.input.activeFocus
        function begin() { if (folderEdit.input) { folderEdit.input.forceActiveFocus(); folderEdit.input.selectAll() } }
        // Saved on Enter or leaving the field, not per keystroke (a
        // half-typed path would be a real folder the next recording makes).
        function save() {
            if (!folderEdit.input) return
            const t = folderEdit.input.text.trim()
            if (t !== menu.st.folder) menu.st.folder = t
        }
    }
}
