import QtQuick

// Settings app: a short note under a group of rows (what a setting
// affects, where else it lives). One style for every page.
Text {
    width: parent ? parent.width : 0
    leftPadding: 2
    rightPadding: 2
    wrapMode: Text.WordWrap
    color: Theme.textMuted
    font.family: Theme.uiFontFamily
    font.pixelSize: Theme.fontSize - 2
    lineHeight: 1.1
}
