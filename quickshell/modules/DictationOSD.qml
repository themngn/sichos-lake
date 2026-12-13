import QtQuick
import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland

// Dictation's overlay (Dictation.qml / scripts/dictation.py): while listening
// a live mic-level meter, then "Transcribing", then what was typed; also the
// first-use setup's progress and errors. Same card, size and place as the
// other OSDs, on the focused monitor (where the text is going). A layer
// surface with no keyboard interactivity, so the window being dictated
// into keeps focus.
PanelWindow {
    id: osd
    WlrLayershell.namespace: "sichos-glass"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

    readonly property string phase: Dictation.phase
    readonly property bool shown: osd.phase !== "idle"

    // Picked when it shows and kept: following focus mid-dictation would
    // make it jump between screens.
    property var _screen: Quickshell.screens[0]
    onShownChanged: if (osd.shown) osd._pickScreen()
    function _pickScreen() {
        const mon = Hyprland.focusedMonitor
        const s = mon ? Quickshell.screens.find(x => x.name === mon.name) : null
        osd._screen = s || Quickshell.screens[0]
    }
    screen: osd._screen
    visible: osd.shown
    color: "transparent"
    exclusiveZone: 0
    anchors.bottom: true
    margins.bottom: 90
    implicitWidth: Theme.osdWidth
    implicitHeight: 64
    // Clicks go through to whatever is under it.
    mask: Region {}

    // Recent levels, newest last, for the meter.
    property var history: []
    readonly property int bars: 15
    Connections {
        target: Dictation
        function onLevelChanged() {
            const h = osd.history.slice(-(osd.bars - 1))
            h.push(Dictation.level)
            osd.history = h
        }
        function onListeningChanged() { if (Dictation.listening) osd.history = [] }
    }
    property double _now: Date.now()
    Timer {
        interval: 250
        repeat: true
        running: Dictation.listening
        onTriggered: osd._now = Date.now()
    }
    readonly property int seconds: Dictation.listening && Dictation.state.started
        ? Math.max(0, Math.floor((osd._now - Dictation.state.started) / 1000)) : 0

    readonly property string label: {
        const st = Dictation.state || {}
        switch (osd.phase) {
        case "listening": return st.latched ? "Listening · SUPER+H to stop" : "Listening · release to type"
        case "transcribing": return "Transcribing…"
        case "done": return st.text ? st.text : st.message || ""
        // No percentage here: it didn't fit beside the message (elided,
        // checked live); the bar under it shows the progress.
        case "setup": return st.message || "Setting up Dictation"
        case "error": return st.message || "Dictation failed"
        }
        return ""
    }

    Squircle {
        anchors.fill: parent
        radius: Theme.osdSquircleRadius
        color: Theme.surfaceFor(osd.screen)
        borderColor: Theme.surfaceBorder
        borderWidth: Theme.surfaceBorderWidth

        Row {
            id: content
            anchors.left: parent.left
            anchors.leftMargin: Theme.surfacePadding - (Theme.osdIconBox - Theme.osdIconSize) / 2
            anchors.right: parent.right
            anchors.rightMargin: Theme.surfacePadding
            anchors.verticalCenter: parent.verticalCenter
            spacing: 14

            OsdIcon {
                id: icon
                anchors.verticalCenter: parent.verticalCenter
                glyph: osd.phase === "error" ? "󰍭" : "󰍬"
                // Ink heights at pixelSize 100, as in MicOSD.
                extent: osd.phase === "error" ? 64 : 82
                color: osd.phase === "listening" ? Theme.accent : osd.phase === "error" ? Theme.danger : Theme.text
            }

            Column {
                anchors.verticalCenter: parent.verticalCenter
                width: content.width - icon.width - content.spacing
                spacing: 6

                Text {
                    width: parent.width
                    text: osd.label
                    elide: Text.ElideRight
                    horizontalAlignment: Text.AlignHCenter
                    font.family: Theme.uiFontFamily
                    font.pixelSize: Theme.fontSize - 1
                    color: Theme.text
                }

                // Mic level while listening, one bar per ~1/15 s, newest at the right.
                Item {
                    visible: osd.phase === "listening" || osd.phase === "transcribing"
                    width: parent.width
                    height: 16
                    Row {
                        anchors.centerIn: parent
                        spacing: 3
                        Repeater {
                            model: osd.bars
                            Rectangle {
                                required property int index
                                readonly property real v: {
                                    const h = osd.history
                                    const i = h.length - osd.bars + index
                                    return i >= 0 ? h[i] : 0
                                }
                                anchors.verticalCenter: parent.verticalCenter
                                width: 4
                                height: osd.phase === "transcribing" ? 4 : Math.max(4, 16 * v)
                                radius: 2
                                color: osd.phase === "transcribing" ? Theme.textDim : Theme.accent
                                opacity: osd.phase === "transcribing" ? 0.35 + 0.65 * pulse.p : 1
                            }
                        }
                    }
                }

                // Setup: the model download's progress (indeterminate while
                // the engine installs).
                Rectangle {
                    visible: osd.phase === "setup"
                    width: parent.width
                    height: 4
                    radius: 2
                    color: Theme.track
                    Rectangle {
                        readonly property real p: Dictation.state ? Dictation.state.progress : -1
                        x: p >= 0 ? 0 : (parent.width - width) * pulse.p
                        width: p >= 0 ? parent.width * p : parent.width / 4
                        height: parent.height
                        radius: 2
                        color: Theme.accent
                    }
                }
            }
        }
    }

    // A 0..1..0 sweep for "busy" (transcribing dots, indeterminate setup).
    // A fade/sweep with no movement of the card itself; off with Reduce motion.
    QtObject {
        id: pulse
        property real p: 0
        property SequentialAnimation anim: SequentialAnimation {
            running: osd.visible && (osd.phase === "transcribing" || osd.phase === "setup") && !Theme.reduceMotion
            loops: Animation.Infinite
            NumberAnimation { target: pulse; property: "p"; from: 0; to: 1; duration: 700; easing.type: Easing.InOutQuad }
            NumberAnimation { target: pulse; property: "p"; from: 1; to: 0; duration: 700; easing.type: Easing.InOutQuad }
        }
    }
}
