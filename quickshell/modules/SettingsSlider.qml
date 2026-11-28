import QtQuick

// Settings app: a slider card -- badge, title and the value on the title
// line, the track underneath in the title column (SettingsCard), so it
// lines up with the rows around it. 0..maxValue (1 unless a page wants
// more, like volume up to 150%); pages map their own range onto it.
SettingsCard {
    id: sc
    property real value
    property string valueText
    property real maxValue: 1
    property bool dim: false
    // Off: greyed, the slider not taking input, `note` (why) as the
    // subtitle -- so a monitor without the setting doesn't change the
    // page's layout
    property string note: ""
    signal moved(real v)
    subtitle: sc.note
    trailing: Text {
        text: sc.valueText
        color: sc.dim ? Theme.textMuted : Theme.text
        font.family: Theme.uiFontFamily
        font.pixelSize: Theme.fontSize - 1
        font.bold: true
        font.features: { "tnum": 1 }
    }
    SliderRow {
        width: parent.width
        bare: true
        hasMore: false
        maxValue: sc.maxValue
        value: Math.max(0, Math.min(sc.maxValue, sc.value))
        dim: sc.dim || !sc.available
        onMoved: v => sc.moved(v)
    }
}
