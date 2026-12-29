import QtQuick

// Settings app: a row with something underneath -- a slider, a segmented
// control, chips, a progress bar. Same geometry as SettingsRow (badge at
// x=10, title column at x=52), so a card and the rows around it share one
// left edge; the content (children) goes in the title column, under the
// title. `trailing` sits on the title line's right (a value, a button).
// The badge is centred on a short card (a slider's) and stays level with
// the title on a taller one.
Rectangle {
    id: card
    property string glyph: ""
    property string title: ""
    property string titleTail: ""
    property string subtitle: ""
    property color subtitleColor: Theme.textMuted
    property bool active: false
    // Greyed and inert, kept in place (a monitor without the setting)
    property bool available: true
    // The badge as a button (mute on a volume card)
    property bool glyphClickable: false
    signal glyphClicked()
    property alias trailing: trail.data
    default property alias content: body.data

    readonly property int textX: 52

    width: parent ? parent.width : 0
    implicitHeight: col.implicitHeight + 24
    height: implicitHeight
    radius: Theme.tileRadius
    color: Theme.settingsFill
    opacity: card.available ? 1 : 0.45

    Rectangle {
        id: badge
        x: 10
        y: card.height <= 76 ? (card.height - height) / 2
            : Math.max(10, col.y + head.height / 2 - height / 2)
        width: 32
        height: 32
        radius: Theme.controlRadius
        color: card.active ? Theme.accent
            : badgeArea.containsMouse ? Theme.hoverFill : "transparent"
        HeaderIcon {
            anchors.centerIn: parent
            visible: card.glyph !== ""
            glyph: card.glyph
            inkHeight: 15
            inkWidth: 24 * 0.8
            color: card.active ? Theme.textOnLight : badgeArea.containsMouse ? Theme.text : Theme.textMuted
        }
        MouseArea {
            id: badgeArea
            anchors.fill: parent
            enabled: card.glyphClickable && card.available
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: card.glyphClicked()
        }
    }

    Column {
        id: col
        x: card.textX
        y: 12
        width: card.width - card.textX - 10 // PageRow's right inset
        spacing: 10

        Item {
            id: head
            width: parent.width
            height: Math.max(titleCol.implicitHeight, trail.implicitHeight)
            Column {
                id: titleCol
                anchors.left: parent.left
                anchors.right: trail.left
                anchors.rightMargin: 8
                anchors.verticalCenter: parent.verticalCenter
                spacing: 2
                Row {
                    width: parent.width
                    spacing: 6
                    Text {
                        id: titleText
                        width: Math.min(implicitWidth, parent.width - (tailText.visible ? tailText.implicitWidth + parent.spacing : 0))
                        text: card.title
                        elide: Text.ElideRight
                        color: Theme.text
                        font.family: Theme.uiFontFamily
                        font.pixelSize: Theme.fontSize
                        font.bold: true
                    }
                    Text {
                        id: tailText
                        visible: text !== ""
                        anchors.verticalCenter: titleText.verticalCenter
                        text: card.titleTail
                        color: Theme.textMuted
                        font.family: Theme.uiFontFamily
                        font.pixelSize: Theme.fontSize - 2
                    }
                }
                Text {
                    visible: text !== ""
                    width: parent.width
                    text: card.subtitle
                    wrapMode: Text.WordWrap
                    maximumLineCount: 2
                    elide: Text.ElideRight
                    color: card.subtitleColor
                    font.family: Theme.uiFontFamily
                    font.pixelSize: Theme.fontSize - 2
                }
            }
            Row {
                id: trail
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                spacing: 6
            }
        }

        Column {
            id: body
            visible: children.length > 0
            enabled: card.available
            width: parent.width
            spacing: 8
        }
    }
}
