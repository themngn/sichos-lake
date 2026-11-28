import QtQuick
import QtQuick.Controls as QQC

// Settings app: a dropdown -- the row shows the current choice on its
// right; clicking it opens a menu over the page (a Controls Popup in the
// Settings window's overlay, so nothing below moves), right-aligned under
// the row, or above it when there's no room below; long lists scroll.
// Picking one, Esc or a click outside closes it. Options are
// {value, label, note?}; note is a short muted tag ("Recommended").
SettingsRow {
    id: cr
    property var options: []
    property var current
    signal picked(var value)

    readonly property var currentOption: cr.options.find(o => String(o.value) === String(cr.current)) ?? null

    width: parent ? parent.width : 0
    available: cr.options.length > 1
    selected: menu.opened
    onClicked: menu.opened ? menu.close() : cr.openMenu()

    function openMenu() {
        // Below the row if the list fits there, else above it
        const win = cr.Window.contentItem
        const top = cr.mapToItem(win, 0, 0).y
        const below = (win ? win.height : 0) - top - cr.height - 12
        const h = Math.min(cr.options.length * 38 + 12, 420)
        menu.height = Math.min(h, Math.max(below, top - 12))
        menu.y = below >= h || below >= top ? cr.height + 4 : -menu.height - 4
        list.positionViewAtIndex(Math.max(0, cr.options.indexOf(cr.currentOption)), ListView.Center)
        menu.open()
    }

    Text {
        anchors.verticalCenter: parent ? parent.verticalCenter : undefined
        text: cr.currentOption ? cr.currentOption.label : "—"
        color: Theme.text
        font.family: Theme.uiFontFamily
        font.pixelSize: Theme.fontSize
        font.bold: true
        font.features: { "tnum": 1 }
    }
    Text {
        visible: cr.options.length > 1
        anchors.verticalCenter: parent ? parent.verticalCenter : undefined
        rightPadding: 4
        text: "\u{f0140}" // nf-md-chevron_down
        color: Theme.textMuted
        font.family: Theme.fontFamily
        font.pixelSize: Theme.fontSize + 2
    }

    QQC.Popup {
        id: menu
        parent: cr
        x: cr.width - width
        width: Math.min(cr.width, 320)
        padding: 6
        modal: false
        focus: true
        closePolicy: QQC.Popup.CloseOnEscape | QQC.Popup.CloseOnPressOutsideParent
        background: Rectangle {
            radius: Theme.controlRadius + 2
            color: Theme.surfaceRaised
            border.width: 1
            border.color: Theme.surfaceBorder
        }
        contentItem: ListView {
            id: list
            clip: true
            model: cr.options
            boundsBehavior: Flickable.StopAtBounds
            QQC.ScrollBar.vertical: QQC.ScrollBar { policy: list.contentHeight > list.height ? QQC.ScrollBar.AsNeeded : QQC.ScrollBar.AlwaysOff }
            delegate: Rectangle {
                id: opt
                required property var modelData
                readonly property bool isCurrent: String(opt.modelData.value) === String(cr.current)
                width: list.width
                height: 38
                radius: Theme.controlRadius
                color: optArea.containsMouse ? Theme.hoverFill : opt.isCurrent ? Theme.settingsTint(Theme.selectedFill) : "transparent"
                Text {
                    id: check
                    x: 10
                    anchors.verticalCenter: parent.verticalCenter
                    width: 20
                    text: opt.isCurrent ? "\u{f012c}" : "" // nf-md-check
                    color: Theme.accent
                    font.family: Theme.fontFamily
                    font.pixelSize: Theme.fontSize + 4
                }
                Text {
                    id: lbl
                    anchors.left: check.right
                    anchors.leftMargin: 6
                    anchors.verticalCenter: parent.verticalCenter
                    text: opt.modelData.label
                    color: Theme.text
                    font.family: Theme.uiFontFamily
                    font.pixelSize: Theme.fontSize
                    font.bold: opt.isCurrent
                    font.features: { "tnum": 1 }
                }
                Text {
                    id: note
                    visible: !!opt.modelData.note
                    anchors.right: parent.right
                    anchors.rightMargin: 12
                    anchors.verticalCenter: parent.verticalCenter
                    text: opt.modelData.note || ""
                    color: Theme.textMuted
                    font.family: Theme.uiFontFamily
                    font.pixelSize: Theme.fontSize - 2
                }
                MouseArea {
                    id: optArea
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        menu.close()
                        if (!opt.isCurrent) cr.picked(opt.modelData.value)
                    }
                }
            }
        }
    }
}
