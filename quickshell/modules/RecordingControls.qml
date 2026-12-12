import QtQuick
import Quickshell
import Quickshell.Wayland
import Quickshell.Services.Pipewire
import Quickshell.Io

// Screen Recording's on-screen controls: a pill with the REC dot + time, the
// file's size and its real bitrate so far, and what it encodes with (codec ·
// encoder · fps · quality) -- that part is a button opening the recording
// settings (RecordingSettingsRows: what the running recording can still
// take, and the rest for the next one) -- then Pause/Resume, the mic (when the recording takes the mic) and Stop. Not in
// the video: namespace "sichos-recording" has no_screen_share
// (window_rules.lua), which a workspace capture -- how screen-record.py
// records a monitor -- skips entirely, so the pill sits on the recorded
// screen itself (top centre). A region is recorded over KMS, which ignores
// the rule, so there the script puts the pill just outside the region (or on
// another monitor). One window per monitor (shell.qml's Variants); only the
// planned one shows. The window is exactly the pill (PILL_W x PILL_H in the
// script), so the planned box and what's drawn are the same.
PanelWindow {
    id: win

    required property var modelData
    screen: modelData
    readonly property var spot: ScreenRecord.controls
    visible: !!win.spot && win.spot.monitor === win.modelData.name && !ScreenRecord.uiHidden

    WlrLayershell.namespace: "sichos-recording"
    WlrLayershell.layer: WlrLayer.Overlay
    // The keyboard only while the settings panel is open (its folder field).
    WlrLayershell.keyboardFocus: win.expanded ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None
    exclusionMode: ExclusionMode.Ignore
    color: "transparent"
    anchors { top: true; left: true }
    // The pill is PILL_W x PILL_H (screen-record.py) at the planned spot; the
    // gear's settings panel (the SUPER+SHIFT+R card's rows,
    // RecordingSettingsRows `live`) widens the window around it and opens
    // below -- or above, when the pill sits above a recorded region, so the
    // panel doesn't reach into what KMS records. Beside a region (left/right
    // spot) a tall panel can still overlap it; then it's in that video.
    readonly property int pillW: 420
    readonly property int pillH: 44
    readonly property int panelW: 500
    property bool expanded: false
    readonly property bool upward: {
        const r = ScreenRecord.recording ? ScreenRecord.state.rect : null
        if (!r || !win.spot || ScreenRecord.state.kind !== "region") return false
        return win.modelData.y + win.spot.y + win.pillH <= r[1]
    }
    readonly property int panelH: win.expanded ? panel.height + 8 : 0
    readonly property int sideW: win.expanded ? (win.panelW - win.pillW) / 2 : 0
    margins.left: win.spot ? Math.max(0, win.spot.x - win.sideW) : 0
    margins.top: win.spot ? Math.max(0, win.spot.y - (win.upward ? win.panelH : 0)) : 0
    implicitWidth: win.expanded ? win.panelW : win.pillW
    implicitHeight: win.pillH + win.panelH

    // Size and rate, measured: the segment files' bytes (the supervisor's
    // `parts` folder; gsr writes the mp4/mkv/webm data as it goes, the index
    // only at the end) every 2 s while the pill shows. The rate is the
    // growth over the last few samples -- video + audio as written, so it's
    // the real bitrate, including a constant-quality preset's. A stat of a
    // handful of files, not a decode.
    readonly property string summary: {
        const st = ScreenRecord.state
        if (!st || !st.codec) return ""
        const q = st.quality === "custom" ? ScreenRecord.rateText(st.bitrate)
            : ({ medium: "Medium", high: "High", very_high: "Very high", ultra: "Ultra" })[st.quality] || st.quality
        return [ScreenRecord.codecLabels[st.codec] || st.codec, (st.encoder || "gpu").toUpperCase(), st.fps + " fps", q].join(" · ")
    }
    property real bytes: 0
    property real rateKbps: -1
    property var _samples: []
    // Nothing until gsr has flushed real data (the first second or two read
    // "0 KB · 0 kbit/s" -- its muxer buffers), and a rate only over 4+ s.
    readonly property string sizeLine: win.bytes < 50000 ? ""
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

    // The mic being recorded: a chosen one by its node name (gsr's device
    // names are PipeWire node names), else the default source.
    readonly property var source: {
        const name = ScreenRecord.recording ? ScreenRecord.state.mic || "" : ""
        return (name && Pipewire.nodes.values.find(n => n.name === name)) || Pipewire.defaultAudioSource
    }
    readonly property bool micMuted: !!(win.source && win.source.audio && win.source.audio.muted)
    PwObjectTracker { objects: win.source ? [win.source] : [] }

    Item {
        id: pill
        x: win.sideW
        y: win.upward ? win.panelH : 0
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

        // The left part (time, size, and what it's encoding with) is a
        // button: it opens the settings panel below, as the summary line's
        // chevron says.
        Rectangle {
            id: infoBtn
            x: 6
            anchors.verticalCenter: parent.verticalCenter
            width: buttons.x - 6 - 4
            height: parent.height - 8
            radius: height / 2
            color: infoArea.containsMouse || win.expanded ? Theme.hoverFill : "transparent"
            MouseArea {
                id: infoArea
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: { win.expanded = !win.expanded; if (win.expanded) ScreenRecord.refreshMics() }
            }
        }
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
                color: ScreenRecord.paused ? Theme.textDim : Theme.danger
                SequentialAnimation on opacity {
                    running: win.visible && !ScreenRecord.paused && !Theme.reduceMotion
                    loops: Animation.Infinite
                    onRunningChanged: if (!running) dot.opacity = 1
                    NumberAnimation { to: 0.35; duration: 900; easing.type: Easing.InOutSine }
                    NumberAnimation { to: 1; duration: 900; easing.type: Easing.InOutSine }
                }
            }
            Column {
                anchors.verticalCenter: parent.verticalCenter
                spacing: 1
                Row {
                    spacing: 8
                    Text {
                        text: (ScreenRecord.paused ? "Paused " : "") + ScreenRecord.elapsedText
                        font.family: Theme.uiFontFamily
                        font.pixelSize: Theme.fontSize - 1
                        font.bold: true
                        font.features: { "tnum": 1 }
                        color: Theme.text
                    }
                    Text {
                        visible: win.sizeLine !== ""
                        text: win.sizeLine
                        font.family: Theme.uiFontFamily
                        font.pixelSize: Theme.fontSize - 2
                        font.features: { "tnum": 1 }
                        color: Theme.textMuted
                    }
                }
                // What this recording encodes with (the state file's, so a
                // change for the next recording doesn't show here).
                Row {
                    spacing: 4
                    Text {
                        text: win.summary
                        font.family: Theme.uiFontFamily
                        font.pixelSize: Theme.fontSize - 3
                        color: Theme.textMuted
                        elide: Text.ElideRight
                        width: Math.min(implicitWidth, infoBtn.width - 60)
                    }
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: win.expanded ? "\u{f0143}" : "\u{f0140}" // chevron up / down
                        font.family: Theme.fontFamily
                        font.pixelSize: Theme.fontSize - 2
                        color: Theme.textMuted
                    }
                }
            }
        }

        Row {
            id: buttons
            anchors.right: parent.right
            anchors.rightMargin: 6
            anchors.verticalCenter: parent.verticalCenter
            spacing: 4
            RoundButton {
                glyph: ScreenRecord.paused ? "\u{f040a}" : "\u{f03e4}" // play / pause
                tip: ScreenRecord.paused ? "Resume" : "Pause"
                onClicked: ScreenRecord.pause()
            }
            // The default mic's own mute (the same as the mic key and the
            // bar's mic toggle): it silences the mic everywhere, not just here.
            RoundButton {
                visible: ScreenRecord.micInRecording
                glyph: win.micMuted ? "\u{f036d}" : "\u{f036c}"
                tip: win.micMuted ? "Unmute mic" : "Mute mic"
                lit: win.micMuted
                onClicked: if (win.source && win.source.audio) win.source.audio.muted = !win.source.audio.muted
            }
            RoundButton {
                glyph: "\u{f04db}" // stop
                tip: "Stop"
                danger: true
                onClicked: ScreenRecord.stop()
            }
        }
    }

    Squircle {
        id: panel
        visible: win.expanded
        x: 0
        y: win.upward ? 0 : win.pillH + 8
        width: win.panelW
        height: rowsCol.implicitHeight + 2 * Theme.surfacePadding
        // Solid, like the pill: this namespace gets no blur.
        color: Theme.surface
        radius: Theme.surfaceSquircleRadius
        borderColor: Theme.surfaceBorder
        borderWidth: Theme.surfaceBorderWidth
        MouseArea { anchors.fill: parent }
        Column {
            id: rowsCol
            x: Theme.surfacePadding
            y: Theme.surfacePadding
            width: parent.width - 2 * Theme.surfacePadding
            RecordingSettingsRows {
                width: parent.width
                live: true
                controlWidth: 300
                onFolderOpened: win.expanded = false
            }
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
        width: 32
        height: 32
        radius: 16
        color: rb.danger ? (rbArea.containsMouse ? Qt.lighter(Theme.danger, 1.15) : Theme.danger)
            : rb.lit ? Theme.selectedFill : rbArea.containsMouse ? Theme.hoverFill : Theme.controlFill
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
            cursorShape: Qt.PointingHandCursor
            onClicked: rb.clicked()
        }
    }
}
