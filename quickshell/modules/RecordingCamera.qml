import QtQuick
import QtMultimedia
import Quickshell
import Quickshell.Wayland

// Screen Recording's webcam overlay (the bar's camera button,
// ScreenRecord.settings.camera): the default camera in the bottom-right
// corner of what's recorded -- the monitor, or inside a dragged region --
// and of the armed monitor while the bar waits, as a preview.
// gsr records one video source, so the camera is a surface the capture
// draws: namespace "sichos-recording-camera", which is NOT the
// no_screen_share "sichos-recording" (that one would leave it out of the
// video). Click-through, so it never blocks what's under it. The camera is
// only open while it shows -- the privacy pill's camera then lights, rightly.
// One window per monitor (shell.qml's Variants); only the one with the
// recording (or the idle bar) shows.
PanelWindow {
    id: win

    required property var modelData
    screen: modelData

    // The recorded box on this monitor, monitor-local [x, y, w, h], or null.
    readonly property var box: {
        const W = win.modelData.width, H = win.modelData.height
        const st = ScreenRecord.state
        if (!st)
            return ScreenRecord.armed === win.modelData.name ? [0, 0, W, H] : null
        if (st.kind === "monitor")
            return st.target === win.modelData.name ? [0, 0, W, H] : null
        const r = st.rect
        if (!r || !st.border || st.border.monitor !== win.modelData.name) return null
        return [r[0] - win.modelData.x, r[1] - win.modelData.y, r[2], r[3]]
    }
    readonly property bool shown: ScreenRecord.settings.camera && !!win.box
    visible: win.shown

    readonly property int margin: 24
    // 16:9, a quarter of the box's width at most.
    readonly property int camW: win.box ? Math.min(320, Math.floor(win.box[2] / 4)) : 320
    readonly property int camH: Math.round(win.camW * 9 / 16)

    WlrLayershell.namespace: "sichos-recording-camera"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
    exclusionMode: ExclusionMode.Ignore
    anchors { top: true; left: true }
    margins.left: win.box ? win.box[0] + win.box[2] - win.camW - win.margin : 0
    margins.top: win.box ? win.box[1] + win.box[3] - win.camH - win.margin : 0
    implicitWidth: win.camW
    implicitHeight: win.camH
    color: "transparent"
    mask: Region {}

    MediaDevices { id: devices }
    CaptureSession {
        camera: Camera {
            active: win.shown
            cameraDevice: devices.defaultVideoInput
        }
        videoOutput: video
    }
    Rectangle {
        anchors.fill: parent
        color: "black"
        radius: 12
        VideoOutput {
            id: video
            anchors.fill: parent
            fillMode: VideoOutput.PreserveAspectCrop
        }
        Rectangle {
            anchors.fill: parent
            color: "transparent"
            radius: 12
            border.color: Qt.rgba(1, 1, 1, 0.25)
            border.width: 2
        }
    }
}
