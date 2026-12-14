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
// video). It never sits in the way: when the pointer reaches it, it jumps to
// the next corner of its jump list (so it takes hover -- an empty input mask would
// make it click-through but blind to the pointer too). The camera is
// only open while it shows (the Loader below) -- the privacy pill's camera then lights, rightly.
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
    // Corners 0 top-left, 1 top-right, 2 bottom-right, 3 bottom-left; it
    // jumps along settings.cameraJump's list (the bar's camera button menu),
    // starting bottom-right where that's on the list.
    readonly property var jumpList: ({ bottom: [2, 3], top: [1, 0], left: [3, 0], right: [2, 1],
                                       diag1: [2, 0], diag2: [3, 1] })[ScreenRecord.settings.cameraJump] || [2, 3]
    property int step: 0
    onJumpListChanged: win.step = 0
    readonly property int corner: win.jumpList[win.step % win.jumpList.length]
    readonly property bool onLeft: win.corner === 0 || win.corner === 3
    readonly property bool onTop: win.corner === 0 || win.corner === 1
    // Clear of the bar at the top of a monitor recording (40 + 44).
    readonly property int topClear: win.box && win.box[1] === 0 ? 96 : win.margin
    margins.left: !win.box ? 0 : win.onLeft ? win.box[0] + win.margin : win.box[0] + win.box[2] - win.camW - win.margin
    margins.top: !win.box ? 0 : win.onTop ? win.box[1] + win.topClear : win.box[1] + win.box[3] - win.camH - win.margin
    implicitWidth: win.camW
    implicitHeight: win.camH
    color: "transparent"
    HoverHandler { onHoveredChanged: if (hovered) win.step = (win.step + 1) % win.jumpList.length }

    MediaDevices { id: devices }
    // The Camera only exists while it shows: an inactive one still holds
    // the device open (Qt's V4L2 backend opens it for its controls as soon
    // as cameraDevice is set -- checked in a throwaway instance, fd on
    // /dev/video1 with active: false), which lit the privacy pill's camera
    // all session.
    Rectangle {
        anchors.fill: parent
        color: "black"
        radius: 12
        Loader {
            anchors.fill: parent
            active: win.shown
            sourceComponent: Item {
                CaptureSession {
                    camera: Camera {
                        active: true
                        cameraDevice: devices.defaultVideoInput
                    }
                    videoOutput: video
                }
                VideoOutput {
                    id: video
                    anchors.fill: parent
                    fillMode: VideoOutput.PreserveAspectCrop
                }
            }
        }
    }
}
