import QtQuick

// Settings app: a row whose value sits on its right, stepped with − / +
// (the idle timers, Night Light's times, keyboard repeat ...).
SettingsRow {
    id: sr
    property string valueText: ""
    property bool canDecrease: true
    property bool canIncrease: true
    signal decrease()
    signal increase()
    clickable: false
    Text {
        anchors.verticalCenter: parent ? parent.verticalCenter : undefined
        rightPadding: 4
        text: sr.valueText
        color: Theme.text
        font.family: Theme.uiFontFamily
        font.pixelSize: Theme.fontSize
        font.bold: true
        font.features: { "tnum": 1 }
    }
    StepButton {
        glyph: "\u{f0374}" // nf-md-minus
        enabled: sr.canDecrease
        onClicked: sr.decrease()
    }
    StepButton {
        glyph: "\u{f0415}" // nf-md-plus
        enabled: sr.canIncrease
        onClicked: sr.increase()
    }
}
