import QtQuick
import Quickshell
import Quickshell.Wayland

// Screen Recording's red frame around what's being recorded: the recorded
// monitor's edges, or just outside a recorded region (screen-record.py's
// place_border). Not in the video: namespace "sichos-recording" has
// no_screen_share (window_rules.lua), which the workspace capture skips, and
// around a region it lies outside the KMS-captured box.
// Four thin strip windows, not one full-screen one: a *monitor* capture
// (a screenshot, a browser's screen share) blacks out a no_screen_share
// surface's whole box -- with a full-screen window that was the entire
// monitor (seen in a grim shot while recording). Strips cost it 3px edges.
// Each strip is BORDER px, click-through (empty mask). One set per monitor
// (shell.qml's Variants); only the planned monitor's shows.
Scope {
    id: root

    required property var modelData
    readonly property var box: ScreenRecord.border
    readonly property bool here: !!root.box && root.box.monitor === root.modelData.name && !ScreenRecord.uiHidden
    readonly property int t: 3 // screen-record.py's BORDER
    readonly property color tint: ScreenRecord.paused ? Theme.textDim : Theme.danger

    Strip { mx: root.box ? root.box.x : 0; my: root.box ? root.box.y : 0; mw: root.box ? root.box.w : 1; mh: root.t }
    Strip { mx: root.box ? root.box.x : 0; my: root.box ? root.box.y + root.box.h - root.t : 0; mw: root.box ? root.box.w : 1; mh: root.t }
    Strip { mx: root.box ? root.box.x : 0; my: root.box ? root.box.y + root.t : 0; mw: root.t; mh: root.box ? Math.max(1, root.box.h - 2 * root.t) : 1 }
    Strip { mx: root.box ? root.box.x + root.box.w - root.t : 0; my: root.box ? root.box.y + root.t : 0; mw: root.t; mh: root.box ? Math.max(1, root.box.h - 2 * root.t) : 1 }

    component Strip: PanelWindow {
        property int mx
        property int my
        property int mw
        property int mh
        screen: root.modelData
        visible: root.here
        WlrLayershell.namespace: "sichos-recording"
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
        exclusionMode: ExclusionMode.Ignore
        anchors { top: true; left: true }
        margins.left: mx
        margins.top: my
        implicitWidth: mw
        implicitHeight: mh
        color: root.tint
        // Click-through, so the edge pixels still reach what's under them.
        mask: Region {}
    }
}
