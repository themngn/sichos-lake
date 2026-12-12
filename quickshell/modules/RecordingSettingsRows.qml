import QtQuick
import Quickshell

// Screen Recording's settings rows: the panel under the recording bar
// (RecordingControls.qml), idle (SUPER+SHIFT+R, before a recording) and
// while one runs (`live: true`). Every change is saved to
// ScreenRecord.settings (screen-recording.json, also the Settings page's)
// and is what SUPER+R records with next.
// Live, the rows split in two: "Now" -- what a running recording can still
// take (screen-record.py `live`: a new portal segment with the pointer /
// audio / mic / quality / bitrate, ~0.3 s skipped, like a workspace switch)
// -- and "Fixed for this recording": codec, format, fps, encoder, area and
// folder, set once the encoder runs. Those show the recording's own values,
// locked (disabled, not clickable): the bar changes the recording, not the
// next one -- that's SUPER+SHIFT+R or Settings. Over KMS (a dragged region:
// one recorder for the whole file) nothing is live, so everything's locked.
Column {
    id: root
    property bool live: false
    property int controlWidth: 320
    property int selected: -1          // the card's keyboard row; -1 = none
    signal selectedRow(int index)
    spacing: 4

    readonly property var st: ScreenRecord.settings
    // The saved settings as gsr will take them (format/codec/encoder/quality
    // limit each other: ScreenRecord.fixed).
    readonly property var saved: ScreenRecord.fixed({
        area: root.st.area, audio: root.st.audio, mic: root.st.mic, format: root.st.format,
        codec: root.st.codec, encoder: root.st.encoder, quality: root.st.quality,
        bitrate: root.st.bitrate, fps: root.st.fps, cursor: root.st.cursor, folder: root.st.folder
    }, "")
    // What the rows show: the saved settings, but the "Now" ones as the
    // running recording has them (the state file) -- saved Custom on an AV1
    // recording runs as Very high, say, and the row should say so.
    readonly property bool recording: root.live && ScreenRecord.recording && !!ScreenRecord.state
    readonly property var cur: {
        if (!root.recording) return root.saved
        const st = ScreenRecord.state
        const c = Object.assign({}, root.saved)
        for (const k of ["quality", "bitrate", "audio", "mic", "cursor", "codec", "encoder", "fps"])
            if (st[k] !== undefined && st[k] !== null) c[k] = st[k]
        const file = st.file || ""
        const ext = file.slice(file.lastIndexOf(".") + 1)
        if (["mp4", "mkv", "webm"].includes(ext)) c.format = ext
        c.area = st.kind === "region" ? "ask" : "screen"
        if (file) c.folder = file.slice(0, file.lastIndexOf("/"))
        return c
    }
    // A row the running recording can't take: shown with its values, locked.
    function locked(key) { return root.recording && key !== "more" && !root.isNow(key) }

    readonly property bool canLive: root.live && ScreenRecord.liveChanges
    readonly property bool recHasAudio: ScreenRecord.recording && ScreenRecord.state.audio !== "none"
    function isNow(key) {
        if (!root.canLive) return false
        // Pointer, quality and bitrate: a new segment with them (the join
        // keeps working: screen-record.py's LIVE_KEYS).
        if (key === "cursor" || key === "quality" || key === "bitrate") return true
        if (key === "audio" || key === "mic") return root.recHasAudio
        return false
    }

    function set(key, value) {
        if (root.locked(key)) return
        // From the saved settings (not the recording's values shown), so
        // only what was changed -- and what it pulls along -- is saved.
        const o = Object.assign({}, root.saved)
        o[key] = value
        const r = ScreenRecord.fixed(o, key)
        for (const k in r)
            if (root.st[k] !== undefined && root.st[k] !== r[k]) root.st[k] = r[k]
        // Custom takes the saved bitrate along (the recording's own may be
        // from before it was changed).
        if (root.isNow(key)) ScreenRecord.live(key, r[key], key === "quality" && r.quality === "custom" ? { bitrate: r.bitrate } : {})
    }
    function stepValue(row, d) {
        if (row.kind === "more") { root.st.showOptions = !root.st.showOptions; return }
        if (!row.options || row.locked) return
        // Disabled options are skipped (unless it's the current one).
        const vals = row.options.filter(o => !o.disabled || o.value === root.cur[row.key]).map(o => o.value)
        const i = vals.indexOf(root.cur[row.key])
        const n = vals.length
        // Steppers stop at the ends (a bitrate shouldn't wrap 60 -> 2);
        // segmented rows wrap like the other cards.
        const j = row.kind === "stepper" ? Math.max(0, Math.min(n - 1, (i < 0 ? 0 : i) + d))
            : ((i < 0 ? 0 : i) + d + n) % n
        root.set(row.key, vals[j])
    }
    // Enter on the selected row: "" when the row took it (folder, More
    // options), "record" when it's the card's Record.
    function enter() {
        const row = root.rows[root.selected]
        if (!row) return "record"
        if (row.kind === "folder") { folderEdit.begin(); return "" }
        if (row.kind === "more") { root.stepValue(row, 1); return "" }
        return "record"
    }

    readonly property bool micUsed: root.cur.audio === "mic" || root.cur.audio === "both"
    readonly property bool custom: root.cur.quality === "custom"
    readonly property bool liveAv1: root.isNow("quality") && !!ScreenRecord.state && ScreenRecord.state.codec === "av1"
    readonly property var bitrateOptions: {
        const steps = ScreenRecord.bitrateSteps.slice()
        if (!steps.includes(root.cur.bitrate)) steps.push(root.cur.bitrate)
        return steps.sort((a, b) => a - b).map(v => ({ value: v, label: ScreenRecord.rateText(v) }))
    }
    readonly property string sizeNote: {
        const total = root.cur.bitrate + ScreenRecord.audioKbps(root.cur.audio, root.cur.format)
        return "Constant bitrate: about " + Math.round(ScreenRecord.mbPerMin(total)) + " MB a minute"
            + (root.cur.audio === "none" ? "" : ", audio included")
    }
    // Rows: kind "seg" (Segmented, the default), "stepper" (‹ value ›, for
    // long or many values), "more" (the disclosure) and "folder". Live, the
    // "Now" ones come first.
    readonly property var rows: {
        const audioOpts = [{ value: "none", label: "None" }, { value: "desktop", label: "Desktop" },
            { value: "mic", label: "Mic" }, { value: "both", label: "Both" }]
        const all = [
            { key: "area", label: "Area", options: [{ value: "screen", label: "This screen" }, { value: "ask", label: "Choose…" }],
              note: root.cur.area === "ask" ? (root.live ? "Click a screen or drag an area at the start" : "Click a screen or drag an area next") : "" },
            // Live, None is there but disabled: no audio <-> some can't
            // change mid-file.
            { key: "audio", label: "Audio",
              options: root.isNow("audio") ? [Object.assign({ disabled: true }, audioOpts[0])].concat(audioOpts.slice(1)) : audioOpts,
              note: root.isNow("audio") ? "None can't be picked mid-recording" : "" },
            { key: "mic", label: "Microphone", kind: "stepper", hidden: !root.micUsed,
              options: [{ value: "", label: "Default" }].concat(ScreenRecord.mics) },
            // Live on an AV1 recording, Custom is disabled: AV1 doesn't keep
            // to a set bitrate here, and the codec can't change mid-file.
            { key: "quality", label: "Quality", options: [{ value: "medium", label: "Medium" }, { value: "high", label: "High" },
                { value: "very_high", label: "Very high" }, { value: "ultra", label: "Ultra" },
                { value: "custom", label: "Custom", disabled: root.liveAv1 }],
              // The presets are constant quality: what they take follows
              // the screen (measured 0.6-3.4 Mbit/s on a near-still
              // desktop, in no order), so no number is offered for them.
              note: root.liveAv1 ? "Custom isn't available on an AV1 recording; the presets change live"
                  : root.custom ? "" : root.live ? "Constant quality: the size follows what's on screen"
                  : "Constant quality: the size follows what's on screen; the controls show the real rate" },
            { key: "bitrate", label: "Bitrate", kind: "stepper", hidden: !root.custom, options: root.bitrateOptions,
              note: root.sizeNote },
            { key: "cursor", label: "Pointer", options: [{ value: false, label: "Hidden" }, { value: true, label: "Shown" }] },
            // The webcam is the bar's camera button (RecordingCamera.qml),
            // not a row: it shows or hides at once, recording or not.
            { key: "more", label: "More options", kind: "more" },
            { key: "format", label: "Format", hidden: !root.st.showOptions,
              options: [{ value: "mp4", label: "MP4" }, { value: "mkv", label: "MKV" }, { value: "webm", label: "WebM" }] },
            { key: "codec", label: "Codec", hidden: !root.st.showOptions,
              options: [{ value: "h264", label: "H.264" }, { value: "hevc", label: "HEVC" }, { value: "av1", label: "AV1" }],
              note: root.cur.format === "webm" ? "WebM is AV1 only"
                  : root.custom ? "AV1 doesn't keep to a set bitrate here; picking it goes back to Very high" : "" },
            { key: "encoder", label: "Encoder", hidden: !root.st.showOptions,
              options: [{ value: "gpu", label: "GPU" }, { value: "cpu", label: "CPU" }],
              note: root.cur.encoder === "cpu" ? "CPU encodes H.264 only, and works the processor hard" : "" },
            { key: "fps", label: "Frame rate", hidden: !root.st.showOptions,
              options: [{ value: 30, label: "30 fps" }, { value: 60, label: "60 fps" }] },
            { key: "folder", label: "Save to", kind: "folder", hidden: !root.st.showOptions }
        ].filter(r => !r.hidden)
        if (!root.live) return all
        const now = all.filter(r => root.isNow(r.key)).map(r => Object.assign({ section: "Now" }, r))
        const lock = r => root.locked(r.key) ? Object.assign({}, r, { locked: true, note: "",
            options: r.options ? r.options.map(o => Object.assign({}, o, { disabled: true })) : r.options }) : r
        const next = all.filter(r => !root.isNow(r.key)).map(r => Object.assign({ section: "Fixed for this recording" }, lock(r)))
        return now.concat(next)
    }
    // Rows come and go (Microphone, Bitrate, More options).
    onRowsChanged: if (root.selected >= root.rows.length) root.selectedRow(root.rows.length - 1)

    // Stable delegates: one per row key (per section, live), shown while
    // `rows` has it, reading its spec from there. A Repeater over `rows`
    // itself -- a new array on every change of any setting -- destroyed and
    // recreated every row on each click: the accent never slid, and the
    // panel flickered (a frame of unlaid-out rows). Option lists are only
    // handed over when they really change, for the same reason one level
    // down (Segmented's own Repeater).
    readonly property var allKeys: ["area", "audio", "mic", "quality", "bitrate", "cursor", "more",
                                    "format", "codec", "encoder", "fps", "folder"]
    Repeater {
        model: root.live ? ["Now", "Fixed for this recording"] : [""]
        delegate: Column {
          id: sectionCol
          required property var modelData
          width: root.width
          spacing: 2
          Repeater {
          model: root.allKeys
          delegate: Column {
            id: rowWrap
            required property var modelData   // the row's key
            readonly property int rowIndex: root.rows.findIndex(r => r.key === rowWrap.modelData
                && (r.section || "") === sectionCol.modelData)
            readonly property var spec: rowWrap.rowIndex >= 0 ? root.rows[rowWrap.rowIndex] : ({ key: rowWrap.modelData, label: "" })
            property var opts: []
            property string _optsJson: ""
            onSpecChanged: {
                const o = rowWrap.spec.options || []
                const j = JSON.stringify(o)
                if (j !== rowWrap._optsJson) { rowWrap._optsJson = j; rowWrap.opts = o }
            }
            Component.onCompleted: rowWrap.specChanged()
            visible: rowWrap.rowIndex >= 0
            width: root.width
            spacing: 2
            readonly property bool firstOfSection: !!rowWrap.spec.section
                && (rowWrap.rowIndex === 0 || root.rows[rowWrap.rowIndex - 1].section !== rowWrap.spec.section)
            SectionLabel {
                visible: rowWrap.firstOfSection
                text: rowWrap.spec.section || ""
                topPadding: rowWrap.rowIndex === 0 ? 0 : 8
                leftPadding: 10
            }
            Text {
                visible: rowWrap.firstOfSection && rowWrap.spec.section === "Now"
                leftPadding: 10
                width: root.width
                wrapMode: Text.WordWrap
                text: "Changing these skips about a third of a second of the video"
                color: Theme.textDim
                font.family: Theme.uiFontFamily
                font.pixelSize: Theme.fontSize - 3
            }
            Rectangle {
                id: rowItem
                readonly property var modelData: rowWrap.spec
                readonly property bool isSel: root.selected === rowWrap.rowIndex
                readonly property string kind: rowItem.modelData.kind || "seg"
                readonly property int ctlW: root.controlWidth
                width: root.width
                height: rowCol.implicitHeight + 10
                radius: Theme.controlRadius
                color: rowItem.isSel ? Theme.selectedFill : "transparent"

                MouseArea {
                    anchors.fill: parent
                    onPressed: root.selectedRow(rowWrap.rowIndex)
                    onClicked: if (rowItem.kind === "more") root.stepValue(rowItem.modelData, 1)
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
                            // Locked: the recording's value, dimmed as a whole.
                            opacity: rowItem.modelData.locked ? 0.55 : 1
                            options: rowWrap.opts
                            current: root.cur[rowItem.modelData.key]
                            onPicked: v => { root.selectedRow(rowWrap.rowIndex); root.set(rowItem.modelData.key, v) }
                        }
                        Row {
                            visible: rowItem.kind === "stepper"
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: 6
                            StepButton { glyph: "\u{f0141}"; name: "Previous"; enabled: !rowItem.modelData.locked; onClicked: root.stepValue(rowItem.modelData, -1) }
                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                width: rowItem.ctlW - 2 * (Theme.controlHeight + 2) - 12
                                horizontalAlignment: Text.AlignHCenter
                                elide: Text.ElideRight
                                text: {
                                    const o = (rowItem.modelData.options || []).find(x => x.value === root.cur[rowItem.modelData.key])
                                    return o ? o.label : rowItem.modelData.key === "mic" ? ScreenRecord.micLabel(root.cur.mic) : ""
                                }
                                color: Theme.text
                                font.family: Theme.uiFontFamily
                                font.pixelSize: Theme.fontSize - 2
                                font.features: { "tnum": 1 }
                            }
                            StepButton { glyph: "\u{f0142}"; name: "Next"; enabled: !rowItem.modelData.locked; onClicked: root.stepValue(rowItem.modelData, 1) }
                        }
                        Text {
                            visible: rowItem.kind === "more"
                            anchors.right: parent.right
                            anchors.rightMargin: 4
                            anchors.verticalCenter: parent.verticalCenter
                            text: root.st.showOptions ? "\u{f0143}" : "\u{f0140}" // chevron up / down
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
                                border.color: folderInput.activeFocus ? Theme.accent : Theme.controlBorder
                                border.width: 1
                                clip: true
                                TextInput {
                                    id: folderInput
                                    anchors.fill: parent
                                    anchors.leftMargin: 8
                                    anchors.rightMargin: 8
                                    verticalAlignment: TextInput.AlignVCenter
                                    text: rowItem.modelData.locked ? root.cur.folder.replace(Quickshell.env("HOME"), "~") : root.st.folder
                                    readOnly: !!rowItem.modelData.locked
                                    opacity: readOnly ? 0.5 : 1
                                    color: Theme.text
                                    selectionColor: Theme.selectedFill
                                    font.family: Theme.uiFontFamily
                                    font.pixelSize: Theme.fontSize - 2
                                    Component.onCompleted: if (rowWrap.modelData === "folder" && sectionCol.modelData !== "Now") folderEdit.input = folderInput
                                    onActiveFocusChanged: if (!activeFocus && rowItem.kind === "folder") folderEdit.save()
                                    Keys.onPressed: event => {
                                        if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) { folderEdit.save(); folderEdit.done() }
                                        else if (event.key === Qt.Key_Escape) { folderInput.text = root.st.folder; folderEdit.done() }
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
                                        root.folderOpened()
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
          }
        }
    }
    signal folderOpened()
    // The folder field gave the keyboard back (Enter / Esc).
    signal editDone()

    // The folder row's field (it registers itself here).
    QtObject {
        id: folderEdit
        property var input: null
        function begin() { if (folderEdit.input) { folderEdit.input.forceActiveFocus(); folderEdit.input.selectAll() } }
        function done() { root.editDone() }
        // Saved on Enter or leaving the field, not per keystroke (a
        // half-typed path would be a real folder the next recording makes).
        function save() {
            if (!folderEdit.input) return
            const t = folderEdit.input.text.trim()
            if (t !== root.st.folder) root.st.folder = t
        }
    }
}
