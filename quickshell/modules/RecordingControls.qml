import QtQuick
import Quickshell
import Quickshell.Wayland
import Quickshell.Services.Pipewire
import Quickshell.Io

// Screen Recording's on-screen controls: a pill with the REC dot + time, the
// file's size and its real bitrate so far, Pause/Resume, the mic (when the recording takes the mic) and Stop. Not in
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
    visible: !!win.spot && win.spot.monitor === win.modelData.name

    WlrLayershell.namespace: "sichos-recording"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
    exclusionMode: ExclusionMode.Ignore
    color: "transparent"
    anchors { top: true; left: true }
    margins.left: win.spot ? win.spot.x : 0
    margins.top: win.spot ? win.spot.y : 0
    implicitWidth: 380
    implicitHeight: 44

    // Size and rate, measured: the segment files' bytes (the supervisor's
    // `parts` folder; gsr writes the mp4/mkv/webm data as it goes, the index
    // only at the end) every 2 s while the pill shows. The rate is the
    // growth over the last few samples -- video + audio as written, so it's
    // the real bitrate, including a constant-quality preset's. A stat of a
    // handful of files, not a decode.
    property real bytes: 0
    property real rateKbps: -1
    property var _samples: []
    readonly property string sizeLine: win.bytes <= 0 ? ""
        : ScreenRecord.sizeText(win.bytes) + (win.rateKbps >= 0 && !ScreenRecord.paused ? " · " + ScreenRecord.rateText(Math.round(win.rateKbps)) : "")
    onVisibleChanged: { win.bytes = 0; win.rateKbps = -1; win._samples = [] }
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
                if (smp.length >= 2 && smp[smp.length - 1][1] >= smp[0][1])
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

    Squircle {
        anchors.fill: parent
        // Solid: its own namespace gets none of sichos-glass's blur, so the
        // translucent card colour let the window behind show through.
        color: Theme.surface
        radius: height / 2
        borderColor: Theme.surfaceBorder
        borderWidth: Theme.surfaceBorderWidth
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
        Text {
            anchors.verticalCenter: parent.verticalCenter
            text: (ScreenRecord.paused ? "Paused " : "") + ScreenRecord.elapsedText
            font.family: Theme.uiFontFamily
            font.pixelSize: Theme.fontSize - 1
            font.bold: true
            font.features: { "tnum": 1 }
            color: Theme.text
        }
        Text {
            visible: win.sizeLine !== ""
            anchors.verticalCenter: parent.verticalCenter
            text: win.sizeLine
            font.family: Theme.uiFontFamily
            font.pixelSize: Theme.fontSize - 2
            font.features: { "tnum": 1 }
            color: Theme.textMuted
        }
    }

    Row {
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
