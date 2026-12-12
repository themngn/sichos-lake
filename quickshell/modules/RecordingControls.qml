import QtQuick
import Quickshell
import Quickshell.Wayland
import Quickshell.Io

// Screen Recording's bar -- one bar, in the same place before and during a
// recording (like macOS's Screenshot toolbar or the Snipping Tool bar):
// - Idle (SUPER+SHIFT+R: ScreenRecord.armed): "Ready" and the
//   saved settings' codec · encoder · fps · quality, the Desktop audio / Mic
//   / Camera buttons, Record (Enter) and close (Esc), with the settings
//   (RecordingSettingsRows) open below. Keyboard: Up/Down/Left/Right in the
//   rows, Enter records.
// - Recording (SUPER+R goes straight here): the REC dot, time, the file's
//   real size and bitrate, then a button with what it encodes with
//   (codec · encoder over fps · quality) opening the same rows, split into what the running recording can still take and what
//   waits for the next one -- then Desktop / Mic mute (gsr's own capture
//   streams: only the recording goes quiet), Camera, Pause/Resume and Stop.
// Not in the video: namespace "sichos-recording" has no_screen_share
// (window_rules.lua), which a workspace capture -- how screen-record.py
// records a monitor -- skips entirely, so the bar sits on the recorded screen
// itself (top centre). A region is recorded over KMS, which ignores the rule,
// so there the script puts the bar just outside the region (or on another
// monitor). One window per monitor (shell.qml's Variants); only the planned
// one shows. The bar is PILL_W x PILL_H in the script.
PanelWindow {
    id: win

    required property var modelData
    screen: modelData

    readonly property bool recHere: !!ScreenRecord.controls && ScreenRecord.controls.monitor === win.modelData.name
    readonly property bool idleHere: !ScreenRecord.recording && ScreenRecord.armed === win.modelData.name
    readonly property bool idle: !ScreenRecord.recording
    // Idle, the bar waits where a recording of this monitor will put it
    // (place_controls' top centre under the bar, BAR_CLEAR = 40). On the
    // recorded monitor itself (a workspace capture, which leaves it out) the
    // up/down button puts it at the bottom instead (settings.barBottom).
    // Next to a region (KMS) it stays where the script found room, outside
    // the region.
    readonly property bool movable: win.idleHere || (win.recHere && ScreenRecord.state.kind === "monitor"
        && ScreenRecord.state.capture === "portal" && ScreenRecord.controls.monitor === ScreenRecord.state.target)
    readonly property bool atBottom: win.movable && ScreenRecord.settings.barBottom
    readonly property var spot: !win.recHere && !win.idleHere ? null
        : !win.movable ? ScreenRecord.controls
        : { monitor: win.modelData.name, x: Math.round((win.modelData.width - win.pillW) / 2),
            y: win.atBottom ? win.modelData.height - win.pillH - 16 : 40 }
    visible: (win.recHere || win.idleHere) && !ScreenRecord.uiHidden

    WlrLayershell.namespace: "sichos-recording"
    WlrLayershell.layer: WlrLayer.Overlay
    // Idle it takes the keyboard (Enter records, Esc closes); recording,
    // only while the settings are open (their folder field).
    WlrLayershell.keyboardFocus: win.idleHere ? WlrKeyboardFocus.Exclusive
        : win.expanded ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None
    exclusionMode: ExclusionMode.Ignore
    color: "transparent"
    // The window never changes size or place while it shows: it has the
    // room for the panels from the start, and the input mask (below) is
    // just the bar and what's open, so the rest is click-through. Resizing
    // it for each panel flickered, checked frame by frame at 60 fps: on
    // shrinking Hyprland drew the old, taller picture squeezed into the new
    // box for a frame, and on growing the new strip showed stale pixels
    // (half-drawn rows, a block of accent) for a frame or two. When the
    // panels open upward it's anchored by its bottom edge, the bar at the
    // bottom of the window. Within the monitor, or the compositor would
    // push it back in -- moving the bar.
    anchors { top: !win.upward; bottom: win.upward; left: true }
    readonly property int winH: !win.spot ? win.pillH
        : Math.max(win.pillH, Math.min(win.pillH + 8 + 760,
              win.upward ? win.spot.y + win.pillH : win.modelData.height - win.spot.y))
    mask: Region {
        item: pill
        Region { item: panel.visible ? panel : null }
        Region { item: camMenuCard.visible ? camMenuCard : null }
    }
    // The settings panel opens below the bar -- or above, when the bar sits
    // at the bottom or above a recorded region, so the panel
    // doesn't reach into what KMS records. Beside a region (left/right spot)
    // a tall panel can still overlap it; then it's in that video.
    readonly property int pillW: 540
    readonly property int pillH: 44
    readonly property int panelW: 560
    property bool expanded: false
    // Panels (settings, the camera menu) open above the bar when it's at the
    // bottom, or above a recorded region.
    readonly property bool upward: {
        if (win.atBottom) return true
        const r = ScreenRecord.recording ? ScreenRecord.state.rect : null
        if (!r || !win.spot || ScreenRecord.state.kind !== "region") return false
        return win.modelData.y + win.spot.y + win.pillH <= r[1]
    }
    readonly property int sideW: (win.panelW - win.pillW) / 2
    margins.left: win.spot ? Math.max(0, win.spot.x - win.sideW) : 0
    margins.top: win.spot && !win.upward ? win.spot.y : 0
    margins.bottom: win.spot && win.upward ? win.modelData.height - win.spot.y - win.pillH : 0
    implicitWidth: win.panelW
    implicitHeight: win.winH

    // Opening idle shows the settings; starting folds them away.
    onIdleHereChanged: {
        if (win.idleHere) { win.expanded = true; rows.selected = 0; keys.forceActiveFocus() }
    }
    Connections {
        target: ScreenRecord
        function onRecordingChanged() { if (ScreenRecord.recording) win.expanded = false }
    }

    function quality(q, kbps) {
        return q === "custom" ? ScreenRecord.rateText(kbps)
            : ({ medium: "Medium", high: "High", very_high: "Very high", ultra: "Ultra" })[q] || q
    }
    // Codec · encoder · fps · quality: the recording's own (state file),
    // else -- idle -- the saved settings it will start with.
    // Two lines on the options button: "AV1 · GPU" over "60 fps · Very high".
    readonly property var _enc: ScreenRecord.recording ? ScreenRecord.state : ScreenRecord._optsNow()
    readonly property string codecLine: !win._enc || !win._enc.codec ? ""
        : (ScreenRecord.codecLabels[win._enc.codec] || win._enc.codec) + " · " + (win._enc.encoder || "gpu").toUpperCase()
    readonly property string qualityLine: !win._enc || !win._enc.codec ? ""
        : win._enc.fps + " fps · " + win.quality(win._enc.quality, win._enc.bitrate)

    // Size and rate, measured: the segment files' bytes (the supervisor's
    // `parts` folder; gsr writes the mp4/mkv/webm data as it goes, the index
    // only at the end) every 2 s while recording. The rate is the growth over
    // the last few samples -- video + audio as written, so it's the real
    // bitrate, including a constant-quality preset's. A stat of a handful of
    // files, not a decode.
    property real bytes: 0
    property real rateKbps: -1
    property var _samples: []
    // "Measuring…" until gsr has flushed real data (the first second or two
    // read "0 KB · 0 kbit/s" -- its muxer buffers), and a rate only over 4+ s.
    readonly property string sizeLine: win.bytes < 50000 ? "Measuring…"
        : ScreenRecord.sizeText(win.bytes) + (win.rateKbps > 0 && !ScreenRecord.paused ? " · " + ScreenRecord.rateText(Math.round(win.rateKbps)) : "")
    onVisibleChanged: { win.bytes = 0; win.rateKbps = -1; win._samples = []; if (!win.visible) win.expanded = false }
    Timer {
        interval: 2000
        repeat: true
        triggeredOnStart: true
        running: win.visible && !!ScreenRecord.state && !!ScreenRecord.state.parts
        onTriggered: if (!sizeProc.running) sizeProc.running = true
    }
    Process {
        id: sizeProc
        // Segments only (NNN.ext), not their .log files.
        command: ["sh", "-c", "cat_sizes() { for f in \"$1\"/[0-9]*.*; do case $f in *.log) ;; *) [ -f \"$f\" ] && stat -c %s \"$f\";; esac; done; }; cat_sizes \"$1\" | awk '{s+=$1} END {print s+0}'",
                  "sh", ScreenRecord.state && ScreenRecord.state.parts ? ScreenRecord.state.parts : "/nonexistent"]
        stdout: StdioCollector {
            onStreamFinished: {
                const b = parseFloat(text) || 0
                const now = Date.now()
                // A pause ends a portal segment; time paused isn't data time.
                const smp = ScreenRecord.paused ? [] : win._samples.concat([[now, b]]).slice(-4)
                win._samples = smp
                if (b > 0) win.bytes = b
                if (smp.length >= 3 && smp[smp.length - 1][1] >= smp[0][1])
                    win.rateKbps = (smp[smp.length - 1][1] - smp[0][1]) * 8 / (smp[smp.length - 1][0] - smp[0][0])
            }
        }
    }

    // Desktop / Mic buttons. Idle they pick what's recorded (the Audio
    // setting). Recording, a source that's in the file mutes in it; one
    // that isn't can be added live (portal, the file already has audio:
    // a new segment) -- else it waits for the next recording.
    readonly property string aud: ScreenRecord.settings.audio
    function audioWith(desktop, mic) { return desktop && mic ? "both" : desktop ? "desktop" : mic ? "mic" : "none" }
    function toggleSource(which) {
        const st = ScreenRecord.settings
        const d = st.audio === "desktop" || st.audio === "both"
        const m = st.audio === "mic" || st.audio === "both"
        if (!ScreenRecord.recording) {
            st.audio = which === "desktop" ? win.audioWith(!d, m) : win.audioWith(d, !m)
            return
        }
        const inRec = which === "desktop" ? ScreenRecord.desktopInRecording : ScreenRecord.micInRecording
        if (inRec) {
            if (which === "desktop") ScreenRecord.muteDesktop = !ScreenRecord.muteDesktop
            else ScreenRecord.muteMic = !ScreenRecord.muteMic
        } else if (win.canAdd) {
            const a = win.audioWith(which === "desktop" || ScreenRecord.desktopInRecording, which === "mic" || ScreenRecord.micInRecording)
            st.audio = a
            ScreenRecord.live("audio", a)
        }
    }
    readonly property bool canAdd: ScreenRecord.liveChanges && ScreenRecord.state.audio !== "none"
    function sourceOn(which) {
        if (!ScreenRecord.recording)
            return which === "desktop" ? (win.aud === "desktop" || win.aud === "both") : (win.aud === "mic" || win.aud === "both")
        return which === "desktop" ? ScreenRecord.desktopInRecording && !ScreenRecord.muteDesktop
            : ScreenRecord.micInRecording && !ScreenRecord.muteMic
    }
    function sourceTip(which) {
        const name = which === "desktop" ? "desktop audio" : "the mic"
        if (!ScreenRecord.recording) return (win.sourceOn(which) ? "Don't record " : "Record ") + name
        const inRec = which === "desktop" ? ScreenRecord.desktopInRecording : ScreenRecord.micInRecording
        if (inRec) return (win.sourceOn(which) ? "Mute " : "Unmute ") + name + " in the recording"
        return win.canAdd ? "Add " + name : "Not in this recording"
    }

    Item {
        id: keys
        focus: true
        Keys.onPressed: event => {
            if (!win.idleHere) return
            const n = rows.rows.length
            const row = rows.rows[rows.selected]
            if (event.key === Qt.Key_Escape) ScreenRecord.armed = ""
            else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                if (!win.expanded || rows.enter() === "record") win.record()
            }
            else if (!win.expanded) return
            else if (event.key === Qt.Key_Down || event.key === Qt.Key_Tab) rows.selected = (rows.selected + 1) % n
            else if (event.key === Qt.Key_Up || event.key === Qt.Key_Backtab) rows.selected = (rows.selected - 1 + n) % n
            else if (event.key === Qt.Key_Right) rows.stepValue(row, 1)
            else if (event.key === Qt.Key_Left) rows.stepValue(row, -1)
            else return
            event.accepted = true
        }
    }
    function record() {
        if (ScreenRecord.starting) return
        win.expanded = false
        ScreenRecord.recordFromBar(win.modelData.name)
    }

    Item {
        id: pill
        x: win.sideW
        y: win.upward ? win.winH - win.pillH : 0
        width: win.pillW
        height: win.pillH
        Squircle {
            anchors.fill: parent
            // Solid: its own namespace gets none of sichos-glass's blur, so the
            // translucent card colour let the window behind show through.
            color: Theme.surface
            radius: height / 2
            borderColor: Theme.surfaceBorder
            borderWidth: Theme.surfaceBorderWidth
        }

        // Left: the state -- time, then the file's real size and bitrate.
        Row {
            anchors.left: parent.left
            anchors.leftMargin: 18
            anchors.verticalCenter: parent.verticalCenter
            spacing: 8
            Rectangle {
                id: dot
                anchors.verticalCenter: parent.verticalCenter
                width: 10
                height: 10
                radius: 5
                // Idle: a hollow ring -- not recording yet.
                color: win.idle ? "transparent" : ScreenRecord.paused ? Theme.textDim : Theme.danger
                border.color: win.idle ? Theme.danger : "transparent"
                border.width: 2
                Behavior on color { ColorAnimation { duration: 200 } }
                SequentialAnimation on opacity {
                    running: win.visible && !win.idle && !ScreenRecord.paused && !Theme.reduceMotion
                    loops: Animation.Infinite
                    onRunningChanged: if (!running) dot.opacity = 1
                    NumberAnimation { to: 0.35; duration: 900; easing.type: Easing.InOutSine }
                    NumberAnimation { to: 1; duration: 900; easing.type: Easing.InOutSine }
                }
            }
            Column {
                anchors.verticalCenter: parent.verticalCenter
                spacing: 1
                Text {
                    text: win.idle ? (ScreenRecord.starting ? "Starting…" : "Ready")
                        : (ScreenRecord.paused ? "Paused " : "") + ScreenRecord.elapsedText
                    font.family: Theme.uiFontFamily
                    font.pixelSize: Theme.fontSize - 1
                    font.bold: true
                    font.features: { "tnum": 1 }
                    color: Theme.text
                }
                Text {
                    visible: !win.idle
                    text: win.sizeLine
                    font.family: Theme.uiFontFamily
                    font.pixelSize: Theme.fontSize - 3
                    font.features: { "tnum": 1 }
                    color: Theme.textMuted
                }
            }
        }

        Row {
            id: buttons
            anchors.right: parent.right
            anchors.rightMargin: 6
            anchors.verticalCenter: parent.verticalCenter
            spacing: 4
            // What it encodes with -- the recording's own, or idle the saved
            // settings -- as a button opening the settings panel.
            Rectangle {
                id: optsBtn
                anchors.verticalCenter: parent.verticalCenter
                width: optsCol.implicitWidth + chev.implicitWidth + 24
                height: 36
                radius: 18
                color: optsArea.containsMouse || win.expanded ? Theme.selectedFill : Theme.controlFill
                Accessible.role: Accessible.Button
                Accessible.name: "Recording settings"
                Column {
                    id: optsCol
                    x: 12
                    anchors.verticalCenter: parent.verticalCenter
                    Text {
                        text: win.codecLine
                        font.family: Theme.uiFontFamily
                        font.pixelSize: Theme.fontSize - 3
                        font.bold: true
                        color: Theme.text
                    }
                    Text {
                        text: win.qualityLine
                        font.family: Theme.uiFontFamily
                        font.pixelSize: Theme.fontSize - 3
                        color: Theme.textMuted
                    }
                }
                Text {
                    id: chev
                    anchors.right: parent.right
                    anchors.rightMargin: 8
                    anchors.verticalCenter: parent.verticalCenter
                    text: win.expanded ? "\u{f0143}" : "\u{f0140}" // chevron up / down
                    font.family: Theme.fontFamily
                    font.pixelSize: Theme.fontSize - 2
                    color: Theme.textMuted
                }
                MouseArea {
                    id: optsArea
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: { win.expanded = !win.expanded; if (win.expanded) ScreenRecord.refreshMics() }
                }
            }
            RoundButton {
                glyph: win.sourceOn("desktop") ? "\u{f04c3}" : "\u{f0581}" // speaker / speaker-off
                tip: win.sourceTip("desktop")
                lit: !win.sourceOn("desktop")
                enabled: win.idle || ScreenRecord.desktopInRecording || win.canAdd
                onClicked: win.toggleSource("desktop")
            }
            RoundButton {
                glyph: win.sourceOn("mic") ? "\u{f036c}" : "\u{f036d}" // microphone / off
                tip: win.sourceTip("mic")
                lit: !win.sourceOn("mic")
                enabled: win.idle || ScreenRecord.micInRecording || win.canAdd
                onClicked: win.toggleSource("mic")
            }
            RoundButton {
                glyph: ScreenRecord.settings.camera ? "\u{f0100}" : "\u{f05df}" // camera / camera-off
                tip: ScreenRecord.settings.camera ? "Hide the camera" : "Show the camera"
                lit: !ScreenRecord.settings.camera
                onClicked: ScreenRecord.settings.camera = !ScreenRecord.settings.camera
                HoverHandler { id: camHover; onHoveredChanged: win.camHoverChanged() }
                id: camBtn
            }
            RoundButton {
                visible: win.movable
                glyph: win.atBottom ? "\u{f005d}" : "\u{f0045}" // arrow up / down
                tip: win.atBottom ? "Move the bar to the top" : "Move the bar to the bottom"
                onClicked: ScreenRecord.settings.barBottom = !ScreenRecord.settings.barBottom
            }
            RoundButton {
                visible: !win.idle
                glyph: ScreenRecord.paused ? "\u{f040a}" : "\u{f03e4}" // play / pause
                tip: ScreenRecord.paused ? "Resume" : "Pause"
                onClicked: ScreenRecord.pause()
            }
            RoundButton {
                visible: !win.idle
                glyph: "\u{f04db}" // stop
                tip: "Stop"
                danger: true
                onClicked: ScreenRecord.stop()
            }
            // Idle: Record (Enter) and close (Esc).
            Rectangle {
                visible: win.idle
                anchors.verticalCenter: parent.verticalCenter
                width: recLabel.implicitWidth + 26
                height: 32
                radius: 16
                color: Theme.danger
                opacity: ScreenRecord.starting ? 0.6 : recArea.containsMouse ? 0.85 : 1
                Text {
                    id: recLabel
                    anchors.centerIn: parent
                    text: "Record"
                    color: "white"
                    font.family: Theme.uiFontFamily
                    font.pixelSize: Theme.fontSize - 1
                    font.bold: true
                }
                MouseArea {
                    id: recArea
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: win.record()
                }
            }
            RoundButton {
                visible: win.idle
                glyph: "\u{f0156}" // close
                tip: "Close"
                onClicked: ScreenRecord.armed = ""
            }
        }
    }

    Squircle {
        id: panel
        visible: win.expanded
        x: 0
        y: win.upward ? win.winH - win.pillH - 8 - height : win.pillH + 8
        width: win.panelW
        height: rowsCol.implicitHeight + 2 * Theme.surfacePadding
        // Solid, like the bar: this namespace gets no blur.
        color: Theme.surface
        radius: Theme.surfaceSquircleRadius
        borderColor: Theme.surfaceBorder
        borderWidth: Theme.surfaceBorderWidth
        // Grows from the bar's side: its bottom edge when it opens upward.
        SurfaceAppear { target: panel; shown: panel.visible; origin: win.upward ? Item.Bottom : Item.Top }
        MouseArea { anchors.fill: parent }
        Column {
            id: rowsCol
            x: Theme.surfacePadding
            y: Theme.surfacePadding
            width: parent.width - 2 * Theme.surfacePadding
            RecordingSettingsRows {
                id: rows
                width: parent.width
                live: !win.idle
                controlWidth: 320
                selected: win.idleHere ? 0 : -1
                onSelectedRow: i => rows.selected = i
                onFolderOpened: { win.expanded = false; ScreenRecord.armed = "" }
                onEditDone: keys.forceActiveFocus()
            }
        }
    }

    // The camera button's hover menu: where the webcam jumps to when the
    // pointer reaches it (RecordingCamera.qml). Not while the settings are
    // open (one panel at a time); closes a moment after the pointer leaves
    // both the button and the menu.
    property bool camMenu: false
    function camHoverChanged() {
        if (camHover.hovered || menuHover.hovered) { camClose.stop(); if (!win.expanded) win.camMenu = true }
        else camClose.restart()
    }
    Timer { id: camClose; interval: 300; onTriggered: if (!camHover.hovered && !menuHover.hovered) win.camMenu = false }
    onExpandedChanged: if (win.expanded) win.camMenu = false
    // The jump pairs as lines of a little box (the screen): its four edges
    // and two diagonals; each joins the two corners the webcam jumps
    // between (RecordingCamera.qml's jumpList). Corners 0 top-left,
    // 1 top-right, 2 bottom-right, 3 bottom-left.
    readonly property var jumpLines: [
        ["top", 0, 1, "Top corners"], ["bottom", 3, 2, "Bottom corners"],
        ["left", 0, 3, "Left corners"], ["right", 1, 2, "Right corners"],
        ["diag1", 0, 2, "Top-left and bottom-right"], ["diag2", 1, 3, "Top-right and bottom-left"] ]
    readonly property var jumpNow: win.jumpLines.find(l => l[0] === ScreenRecord.settings.cameraJump) || win.jumpLines[1]
    Squircle {
        id: camMenuCard
        visible: win.camMenu
        // Under (or over) the camera button, inside the window.
        x: Math.max(0, Math.min(win.width - width, pill.x + buttons.x + camBtn.x + camBtn.width / 2 - width / 2))
        y: win.upward ? win.winH - win.pillH - 8 - height : win.pillH + 8
        width: 230
        height: menuCol.implicitHeight + 20
        color: Theme.surface
        radius: Theme.surfaceSquircleRadius
        borderColor: Theme.surfaceBorder
        borderWidth: Theme.surfaceBorderWidth
        HoverHandler { id: menuHover; onHoveredChanged: win.camHoverChanged() }
        SurfaceAppear { target: camMenuCard; shown: camMenuCard.visible; origin: win.upward ? Item.Bottom : Item.Top }
        Column {
            id: menuCol
            x: 12
            y: 10
            width: parent.width - 24
            spacing: 6
            Text {
                text: "Camera jumps between"
                font.family: Theme.uiFontFamily
                font.pixelSize: Theme.fontSize - 3
                font.bold: true
                color: Theme.textDim
            }
            // The screen, 16:10: click an edge or a diagonal.
            Item {
                id: jumpBox
                width: menuCol.width
                height: Math.round(width * 10 / 16)
                readonly property int inset: 10
                readonly property var pts: [[inset, inset], [width - inset, inset],
                                            [width - inset, height - inset], [inset, height - inset]]
                Repeater {
                    model: win.jumpLines
                    JumpLine {
                        required property var modelData
                        value: modelData[0]
                        x1: jumpBox.pts[modelData[1]][0]
                        y1: jumpBox.pts[modelData[1]][1]
                        x2: jumpBox.pts[modelData[2]][0]
                        y2: jumpBox.pts[modelData[2]][1]
                    }
                }
                // The corners; the chosen pair lit.
                Repeater {
                    model: 4
                    Rectangle {
                        required property int index
                        readonly property bool lit: win.jumpNow[1] === index || win.jumpNow[2] === index
                        x: jumpBox.pts[index][0] - width / 2
                        y: jumpBox.pts[index][1] - height / 2
                        width: lit ? 12 : 8
                        height: width
                        radius: width / 2
                        color: lit ? Theme.accent : Theme.textDim
                    }
                }
            }
            Text {
                width: menuCol.width
                horizontalAlignment: Text.AlignHCenter
                text: win.jumpNow[3]
                font.family: Theme.uiFontFamily
                font.pixelSize: Theme.fontSize - 3
                color: Theme.textMuted
            }
        }
    }

    // One line of the jump box: a click target 18 px thick along it.
    component JumpLine: Item {
        id: jl
        property string value
        property real x1
        property real y1
        property real x2
        property real y2
        readonly property bool on: ScreenRecord.settings.cameraJump === jl.value
        readonly property real len: Math.hypot(jl.x2 - jl.x1, jl.y2 - jl.y1)
        x: (jl.x1 + jl.x2) / 2 - jl.len / 2
        y: (jl.y1 + jl.y2) / 2 - height / 2
        width: jl.len
        height: 18
        rotation: Math.atan2(jl.y2 - jl.y1, jl.x2 - jl.x1) * 180 / Math.PI
        Rectangle {
            anchors.verticalCenter: parent.verticalCenter
            width: parent.width
            height: jl.on ? 4 : 2
            radius: height / 2
            color: jl.on ? Theme.accent : jlArea.containsMouse ? Theme.text : Theme.controlBorder
        }
        MouseArea {
            id: jlArea
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: ScreenRecord.settings.cameraJump = jl.value
        }
    }

    component RoundButton: Rectangle {
        id: rb
        property string glyph
        property string tip
        property bool danger: false
        property bool lit: false
        signal clicked()
        Accessible.role: Accessible.Button
        Accessible.name: rb.tip
        anchors.verticalCenter: parent ? parent.verticalCenter : undefined
        width: 32
        height: 32
        radius: 16
        opacity: rb.enabled ? 1 : 0.35
        color: rb.danger ? (rbArea.containsMouse ? Qt.lighter(Theme.danger, 1.15) : Theme.danger)
            : rb.lit ? Theme.selectedFill : rbArea.containsMouse && rb.enabled ? Theme.hoverFill : Theme.controlFill
        Text {
            anchors.centerIn: parent
            text: rb.glyph
            font.family: Theme.fontFamily
            font.pixelSize: 17
            color: Theme.text
        }
        MouseArea {
            id: rbArea
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: rb.enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
            onClicked: if (rb.enabled) rb.clicked()
        }
    }
}
