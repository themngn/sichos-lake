import QtQuick

// Icon + slider + percentage (+ a chevron that opens a page): the Control
// Center's volume/brightness row, shared with its pages (Sound, Display).
Item {
    id: slider
    property string glyph: ""
    property real glyphScale: 1
    property bool dim: false
    property real value: 0
    // Top of the range (a mixer app can go past 100%).
    property real maxValue: 1
    // The range only reaches maxValue while the value is past 100%, otherwise
    // it ends at 100% (the Control Center's main page; the Sound page has the
    // full range). Kept for the whole of a drag that started above, or
    // crossing 100% would rescale the track under the pointer.
    property bool rangeFollowsValue: false
    property bool _heldAbove: false
    readonly property real rangeMax: !slider.rangeFollowsValue || slider.value > 1.005 || slider._heldAbove
        ? slider.maxValue : 1
    // Past 100%: a drag or scroll landing within 4% of it stays on it, with a
    // mark under the track. Less than the wheel's 5% step, or the wheel could
    // never leave it.
    readonly property bool snaps: slider.rangeMax > 1
    readonly property real fraction: Math.max(0, Math.min(1, slider.value / slider.rangeMax))
    // Shown instead of the percentage when the slider's range isn't 0-100%.
    property string valueText: ""
    signal moved(real v)
    signal glyphClicked()
    // Connected = shows a chevron at the end that opens a page.
    signal more()
    property bool hasMore: true
    // The Control Center's source cards: shorter and with a narrower glyph
    // and percentage, so the track keeps its length in a card's text column.
    property bool compact: false
    // Just the track: no glyph, no value, no chevron -- the Settings app's
    // SettingsSlider shows the glyph in its badge and the value on its title
    // line.
    property bool bare: false

    height: slider.bare ? 20 : slider.compact ? 22 : Theme.controlHeight + 4

    function snapped(v) {
        const c = Math.max(0, Math.min(slider.rangeMax, v))
        return slider.snaps && Math.abs(c - 1) < 0.04 ? 1 : c
    }
    // The knob stays inside the track: its centre runs from half a knob in
    // to half a knob from the end, so the track itself can line up with the
    // text and rows around it. Everything drawn on the track and valueAt()
    // go through this one mapping, or a drag drifts from the drawing.
    readonly property real knobSize: 16
    function xAt(fraction) { return slider.knobSize / 2 + fraction * (track.width - slider.knobSize) }
    function valueAt(x) {
        return slider.snapped((x - slider.knobSize / 2) / Math.max(1, track.width - slider.knobSize) * slider.rangeMax)
    }

    Item {
        id: glyphBox
        visible: !slider.bare
        width: slider.bare ? 0 : slider.compact ? 20 : 24
        height: parent.height
        Text {
            // Left-aligned like Volume.qml: the volume glyphs differ in
            // width, centering would wobble the speaker side to side.
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
            text: slider.glyph
            color: slider.dim ? Theme.textDim : glyphArea.containsMouse ? Theme.accent : Theme.text
            font.family: Theme.fontFamily
            font.pixelSize: (slider.compact ? Theme.fontSize + 1 : Theme.fontSize + 3) * slider.glyphScale
        }
        MouseArea {
            id: glyphArea
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: slider.glyphClicked()
        }
    }

    Rectangle {
        id: track
        anchors.left: glyphBox.right
        anchors.leftMargin: slider.bare ? 0 : slider.compact ? 2 : 6
        anchors.right: pct.left
        anchors.rightMargin: slider.bare ? 0 : slider.compact ? 8 : 10
        anchors.verticalCenter: parent.verticalCenter
        height: Theme.trackHeight
        radius: Theme.trackRadius
        color: Theme.track
        opacity: slider.dim ? 0.5 : 1

        Rectangle {
            // At zero it would only show through a dimmed (translucent) knob
            visible: slider.fraction > 0
            width: slider.xAt(Math.min(slider.fraction, 1 / slider.rangeMax))
            height: parent.height
            radius: Theme.trackRadius
            // Pro look: the level is the "on" accent, the knob white.
            color: Theme.activeFill
        }
        // The part past 100%.
        Rectangle {
            visible: slider.value > 1.005 && slider.snaps
            x: slider.xAt(1 / slider.rangeMax)
            width: slider.xAt(slider.fraction) - x
            height: parent.height
            radius: Theme.trackRadius
            color: Theme.danger
        }
        // The 100% mark, below where the knob (16px, centered on the track)
        // reaches, so it stays visible with the knob on it.
        Rectangle {
            visible: slider.snaps
            x: slider.xAt(1 / slider.rangeMax) - width / 2
            y: track.height / 2 + 8 + 1
            width: 2
            height: 5
            radius: 1
            color: Theme.textDim
        }
        Rectangle {
            x: slider.xAt(slider.fraction) - width / 2
            anchors.verticalCenter: parent.verticalCenter
            width: slider.knobSize
            height: slider.knobSize
            radius: width / 2
            color: "white"
        }

        MouseArea {
            // Taller than the track so it's easy to grab.
            anchors.fill: parent
            anchors.topMargin: -8
            anchors.bottomMargin: -8
            cursorShape: Qt.PointingHandCursor
            // In a scrolling list a drag that wanders up or down stays a drag.
            preventStealing: true
            onPressed: (mouse) => {
                slider._heldAbove = slider.value > 1.005
                slider.moved(slider.valueAt(mouse.x))
            }
            onReleased: slider._heldAbove = false
            onCanceled: slider._heldAbove = false
            onPositionChanged: (mouse) => { if (pressed) slider.moved(slider.valueAt(mouse.x)) }
            onWheel: (wheel) => slider.moved(slider.snapped(slider.value + (wheel.angleDelta.y > 0 ? 0.05 : -0.05)))
        }
    }

    Rectangle {
        id: sliderMore
        visible: slider.hasMore && !slider.bare
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        width: slider.hasMore && !slider.bare ? 24 : 0
        height: 24
        radius: Theme.controlRadius
        color: sliderMoreArea.containsMouse ? Theme.hoverFill : "transparent"
        Text {
            anchors.centerIn: parent
            text: "\u{f0142}" // nf-md-chevron_right
            color: sliderMoreArea.containsMouse ? Theme.text : Theme.textMuted
            font.family: Theme.fontFamily
            font.pixelSize: Theme.fontSize + 1
        }
        MouseArea {
            id: sliderMoreArea
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: slider.more()
        }
    }
    Text {
        id: pct
        visible: !slider.bare
        anchors.right: sliderMore.left
        anchors.rightMargin: slider.compact || slider.bare ? 0 : 2
        anchors.verticalCenter: parent.verticalCenter
        width: slider.bare ? 0 : slider.compact ? 34 : 40
        horizontalAlignment: Text.AlignRight
        text: slider.valueText !== "" ? slider.valueText : Math.round(slider.value * 100) + "%"
        color: Theme.textMuted
        font.family: Theme.uiFontFamily
        font.pixelSize: Theme.fontSize - 2
    }
}
