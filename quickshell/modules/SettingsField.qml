import QtQuick

// Settings app: a text field -- search boxes, passwords, a path to add.
// A real TextInput (the Settings window takes keyboard focus like any app),
// on the rows' fill, accent outline while focused, an optional glyph on the
// left and controls (a Connect/Install button) on the right.
Rectangle {
    id: f
    property alias text: field.text
    property alias input: field
    property alias echoMode: field.echoMode
    property string placeholder: ""
    property color placeholderColor: Theme.textMuted
    property string glyph: ""
    // Children (buttons) go on the right, inside the field
    default property alias trailing: trail.data
    signal accepted()
    signal escaped()

    function focusField() { field.forceActiveFocus() }

    width: parent ? parent.width : 0
    height: 40
    radius: Theme.controlRadius
    color: Theme.settingsFill
    border.width: field.activeFocus ? 1 : 0
    border.color: Theme.accent

    Item {
        id: glyphText
        visible: f.glyph !== ""
        // PageRow's icon column, so a field between rows lines up with them
        x: 10
        width: 32
        height: parent.height
        HeaderIcon {
            anchors.centerIn: parent
            glyph: f.glyph
            inkHeight: 14
            inkWidth: 16
            color: field.activeFocus ? Theme.text : Theme.textMuted
        }
    }
    TextInput {
        id: field
        anchors.left: glyphText.visible ? glyphText.right : parent.left
        anchors.leftMargin: glyphText.visible ? 10 : 14
        anchors.right: trail.children.length > 0 ? trail.left : parent.right
        anchors.rightMargin: trail.children.length > 0 ? 8 : 14
        anchors.verticalCenter: parent.verticalCenter
        color: Theme.text
        selectionColor: Theme.selectedFill
        selectByMouse: true
        font.family: Theme.uiFontFamily
        font.pixelSize: Theme.fontSize
        clip: true
        onAccepted: f.accepted()
        Keys.onEscapePressed: f.escaped()
        Text {
            visible: !field.text
            width: parent.width
            elide: Text.ElideRight
            text: f.placeholder
            color: f.placeholderColor
            font: field.font
        }
    }
    // Clicks on the padding still focus the field
    MouseArea {
        anchors.fill: parent
        z: -1
        cursorShape: Qt.IBeamCursor
        onClicked: field.forceActiveFocus()
    }
    Row {
        id: trail
        anchors.right: parent.right
        anchors.rightMargin: 10
        anchors.verticalCenter: parent.verticalCenter
        spacing: 6
    }
}
