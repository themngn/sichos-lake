import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Hyprland
import Quickshell.Widgets

// One app's notifications. A single one is just its card; more get a
// header (name, count, Show all / Show less, clear this app's) and,
// folded, only the newest card with the rest peeking out beneath it.
Column {
    id: stack
    property string appKey: ""
    property string appName: ""
    property var entries: []
    property bool expanded: false
    signal toggleExpanded()
    signal activated(var entry)
    readonly property bool multi: stack.entries.length > 1
    spacing: 6

    // Header only while unfolded (folded, the top card is the stack:
    // its badge counts it, its close clears it -- the concept's look).
    Item {
        visible: stack.multi && stack.expanded
        width: parent.width
        height: 18
        Row {
            anchors.left: parent.left
            anchors.leftMargin: 2
            anchors.verticalCenter: parent.verticalCenter
            spacing: 6
            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: stack.appName
                font.family: Theme.uiFontFamily
                font.pixelSize: Theme.fontSize - 2
                font.bold: true
                color: Theme.textMuted
            }
            Rectangle {
                anchors.verticalCenter: parent.verticalCenter
                height: stackCount.implicitHeight + 2
                width: Math.max(height, stackCount.implicitWidth + 10)
                radius: height / 2
                color: Theme.controlFill
                Text {
                    id: stackCount
                    anchors.centerIn: parent
                    text: "" + stack.entries.length
                    font.family: Theme.uiFontFamily
                    font.pixelSize: Theme.fontSize - 4
                    font.bold: true
                    color: Theme.textMuted
                }
            }
        }
        Row {
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            spacing: 10
            TextButton {
                label: stack.expanded ? "Show less" : "Show all"
                onClicked: stack.toggleExpanded()
            }
            TextButton {
                glyph: "\u{f0156}" // nf-md-close
                onClicked: NotificationHistory.removeMany(stack.entries.map(e => e.id))
            }
        }
    }

    // Folded: the newest card with one thin sliver under it for the
    // hidden ones. Card fills are translucent, so the sliver must not run
    // under the card above it -- it would show through. It is clipped to
    // the strip below that card; the rounded rectangle inside reaches up
    // past the clip, so only its bottom edge and corners are drawn.
    Item {
        id: folded
        visible: !stack.expanded || !stack.multi
        readonly property int sliverCount: stack.multi ? 1 : 0
        readonly property int sliverHeight: 6
        width: parent.width
        height: newestCard.height + folded.sliverCount * folded.sliverHeight
        Repeater {
            model: folded.sliverCount
            delegate: Item {
                required property int index
                readonly property int inset: 10 * (index + 1)
                x: inset
                y: newestCard.height + index * folded.sliverHeight
                width: folded.width - 2 * inset
                height: folded.sliverHeight
                clip: true
                Rectangle {
                    y: -Theme.cardRadius
                    width: parent.width
                    height: parent.height + Theme.cardRadius
                    radius: Theme.cardRadius
                    opacity: sliverMouse.containsMouse ? 1 : 0.7
                    color: sliverMouse.containsMouse ? Theme.hoverFill : Theme.cardFill
                    border.color: Theme.controlBorder
                    border.width: 1
                }
            }
        }
        // The slivers are the hidden cards: clicking them unfolds.
        MouseArea {
            id: sliverMouse
            visible: folded.sliverCount > 0
            y: newestCard.height
            width: parent.width
            height: parent.height - newestCard.height
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: stack.toggleExpanded()
        }
        NotificationEntry {
            id: newestCard
            width: parent.width
            entry: stack.entries.length > 0 ? stack.entries[0] : ({})
            stackIds: stack.multi ? stack.entries.map(e => e.id) : []
            stackTotal: stack.entries.reduce((n, e) => n + (e.count || 1), 0)
            onActivated: stack.activated(newestCard.entry)
            onBadgeClicked: stack.toggleExpanded()
        }
    }

    // Unfolded: every card.
    Repeater {
        model: stack.expanded && stack.multi ? stack.entries : []
        delegate: NotificationEntry {
            required property var modelData
            width: stack.width
            entry: modelData
            onActivated: stack.activated(modelData)
        }
    }
}
