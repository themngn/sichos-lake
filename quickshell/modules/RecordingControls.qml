import QtQuick
import Quickshell
import Quickshell.Wayland
import Quickshell.Services.Pipewire

// Screen Recording's on-screen controls: a pill with the REC dot + time,
// Pause/Resume, the mic (when the recording takes it) and Stop -- placed
// where the recording can't see it, so it's never in the video. The script
// plans the spot (screen-record.py's place_controls: another monitor, else
// just outside a recorded region; none when the only monitor is recorded
// whole -- then SUPER+SHIFT+R or the tile stop it) and puts it in the state
// file; one window per monitor (shell.qml's Variants), only the planned one
// shows. Why placement and not hiding: KMS capture reads the scanout
// buffer, so no compositor rule can leave a surface out of it (see the
// script's header -- Hyprland's no_screen_share only blacks a layer out of
// screencopy captures, and gsr's KMS path ignores even that).
// The window is exactly the pill (PILL_W x PILL_H in the script), so the
// planned box and what's drawn are the same.
PanelWindow {
    id: win

    required property var modelData
    screen: modelData
    readonly property var spot: ScreenRecord.controls
    visible: !!win.spot && win.spot.monitor === win.modelData.name

    WlrLayershell.namespace: "sichos-recording-controls"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
    exclusionMode: ExclusionMode.Ignore
    color: "transparent"
    anchors { top: true; left: true }
    margins.left: win.spot ? win.spot.x : 0
    margins.top: win.spot ? win.spot.y : 0
    implicitWidth: 300
    implicitHeight: 44

    readonly property var source: Pipewire.defaultAudioSource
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
