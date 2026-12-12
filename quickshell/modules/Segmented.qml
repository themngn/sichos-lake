import QtQuick

// Segmented control shared by the Control Center pages (Display scale, HDR,
// Hotspot mode, VPN NetShield, Phone dock side...): one sunken track, the
// chosen option an accent pill that slides between them. Was an inline
// component in VpnPage/PhonePage first; the other pages used rows of
// separate bordered buttons.
// `options`: strings/numbers, or { value, label } objects; `current`
// matches a value. An option object with `disabled: true` stays in the row,
// dimmed and not clickable (something that can't be picked right now --
// shown rather than hidden, so the row doesn't change shape).
Rectangle {
    id: seg
    property var options: []
    property var current
    property bool busy: false
    signal picked(var value)

    function valueOf(o) { return typeof o === "object" && o !== null ? o.value : o }
    function labelOf(o) { return typeof o === "object" && o !== null ? o.label : String(o) }

    readonly property int index: {
        for (let i = 0; i < seg.options.length; i++) if (seg.valueOf(seg.options[i]) === seg.current) return i
        return -1
    }
    readonly property real segWidth: (seg.width - 4) / Math.max(1, seg.options.length)
    property int labelSize: Theme.fontSize - 2
    // The accent slides only when the choice changes -- not when the track
    // is laid out or resized (a panel opening, a row appearing), where it
    // used to sweep in from the left.
    property bool _slide: false
    onIndexChanged: { seg._slide = true; _slideOff.restart() }
    Timer { id: _slideOff; interval: 250; onTriggered: seg._slide = false }
    // Wide enough for the longest label in every segment
    FontMetrics { id: fm; font.family: Theme.uiFontFamily; font.pixelSize: seg.labelSize; font.bold: true }
    implicitWidth: 4 + seg.options.length * (Math.max(0, ...seg.options.map(o => fm.advanceWidth(seg.labelOf(o)))) + 28)

    width: parent ? parent.width : 180
    height: Theme.controlHeight + 4
    radius: Theme.controlRadius
    // Outlined track, the current segment in the light accent (Pro look).
    property color fill: "transparent"
    color: seg.fill
    border.color: Theme.controlBorder
    border.width: 1
    opacity: seg.busy ? 0.5 : 1

    Rectangle {
        visible: seg.index >= 0
        x: 2 + Math.max(0, seg.index) * seg.segWidth
        y: 2
        width: seg.segWidth
        height: parent.height - 4
        radius: Theme.controlRadius - 2
        color: Theme.accent
        Behavior on x { enabled: seg._slide; NumberAnimation { duration: Theme.dur(180); easing.type: Easing.OutCubic } }
    }
    Row {
        x: 2
        Repeater {
            model: seg.options
            Item {
                id: opt
                required property var modelData
                required property int index
                readonly property bool isCurrent: opt.index === seg.index
                readonly property bool off: typeof opt.modelData === "object" && opt.modelData !== null && !!opt.modelData.disabled
                width: seg.segWidth
                height: seg.height
                Text {
                    anchors.centerIn: parent
                    width: parent.width - 6
                    horizontalAlignment: Text.AlignHCenter
                    elide: Text.ElideRight
                    text: seg.labelOf(opt.modelData)
                    color: opt.isCurrent ? Theme.textOnLight
                        : opt.off ? Theme.textDim
                        : optArea.containsMouse ? Theme.text : Theme.textMuted
                    opacity: opt.off && !opt.isCurrent ? 0.5 : 1
                    font.family: Theme.uiFontFamily
                    font.pixelSize: seg.labelSize
                    font.bold: opt.isCurrent
                }
                MouseArea {
                    id: optArea
                    anchors.fill: parent
                    enabled: !seg.busy && !opt.off
                    hoverEnabled: true
                    cursorShape: opt.isCurrent ? Qt.ArrowCursor : Qt.PointingHandCursor
                    onClicked: if (!opt.isCurrent) seg.picked(seg.valueOf(opt.modelData))
                }
            }
        }
    }
}
