import QtQuick
import QtQuick.Effects
import Quickshell

// The split hub's Notifications card, dropping from the bell (NotificationBell
// on the bar's right): the history as one stack per app, sorted by newest into
// Messages / Today / Yesterday / Earlier (NotificationHistory, AppStack), and
// the paired phone's card at the bottom (PhoneCard; its page opens in the
// Controls card). One fixed size, like the hub's column was; the list scrolls.
MorphContent {
    id: root

    property string screenName: ""
    // The screen below the bar (Bar.qml).
    property real maxHeight: 1000
    readonly property int contentWidth: 372

    shown: ShellState.activePopup === "hub-notifications" && ShellState.activePopupScreen === root.screenName

    implicitWidth: root.contentWidth + 2 * Theme.surfacePadding
    implicitHeight: Math.min(root.maxHeight, 640)

    // Swallows clicks on the card's empty areas.
    MouseArea { anchors.fill: parent }

    // --- Notifications (and the phone card under them) ---
    Item {
        id: notifColumn
        x: Theme.surfacePadding
        width: root.contentWidth
        height: parent.height

        readonly property int count: NotificationHistory.entries.length

        Item {
            id: notifHeader
            y: Theme.surfacePadding
            width: parent.width
            height: 22

            Row {
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                spacing: 6
                SectionLabel {
                    anchors.verticalCenter: parent.verticalCenter
                    bottomPadding: 0
                    text: "Notifications"
                }
                Rectangle {
                    visible: notifColumn.count > 0
                    anchors.verticalCenter: parent.verticalCenter
                    height: countText.implicitHeight + 2
                    width: Math.max(height, countText.implicitWidth + 10)
                    radius: height / 2
                    color: Theme.controlFill
                    Text {
                        id: countText
                        anchors.centerIn: parent
                        text: "" + notifColumn.count
                        font.family: Theme.uiFontFamily
                        font.pixelSize: Theme.fontSize - 3
                        font.bold: true
                        color: Theme.textMuted
                    }
                }
            }
            Row {
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                spacing: 12
                TextButton {
                    glyph: ShellState.notificationsMuted ? "\u{f009b}" : "\u{f009a}" // bell_off / bell
                    label: ShellState.notificationsMuted ? "Silenced" : "Silence"
                    active: ShellState.notificationsMuted
                    onClicked: ShellState.setNotificationsMuted(!ShellState.notificationsMuted, 0)
                }
                TextButton {
                    visible: notifColumn.count > 0
                    label: "Clear all"
                    onClicked: NotificationHistory.clear()
                }
            }
        }

        Column {
            visible: notifColumn.count === 0
            anchors.horizontalCenter: parent.horizontalCenter
            y: (phoneCard.y - height) / 2
            spacing: 8
            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                text: "\u{f009a}" // nf-md-bell
                font.family: Theme.fontFamily
                font.pixelSize: Theme.fontSize + 18
                color: Theme.textDim
                opacity: 0.6
            }
            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                text: "No notifications"
                font.family: Theme.uiFontFamily
                font.pixelSize: Theme.fontSize - 1
                color: Theme.textDim
            }
        }

        ListView {
            id: notifList
            anchors.top: notifHeader.bottom
            anchors.topMargin: 6
            anchors.bottom: notifDivider.top
            anchors.bottomMargin: Theme.sectionSpacing
            width: parent.width
            clip: true
            spacing: 6
            boundsBehavior: Flickable.StopAtBounds
            model: root.groupedEntries

            // A card the list cuts off fades out into the card instead of
            // ending on a hard edge -- at the bottom while there's more
            // below, at the top once scrolled, so either end of the list
            // stays crisp when reached. An alpha mask, not a gradient
            // painted over it: the card is translucent with Transparency
            // on, and a surface-coloured overlay would show as a band.
            readonly property bool overflows: notifList.contentHeight > notifList.height
            readonly property bool fadeTop: notifList.overflows && !notifList.atYBeginning
            readonly property bool fadeBottom: notifList.overflows && !notifList.atYEnd
            layer.enabled: notifList.fadeTop || notifList.fadeBottom
            layer.effect: MultiEffect {
                maskEnabled: true
                maskSource: notifFadeMask
                maskThresholdMin: 0.5
                maskSpreadAtMin: 1.0
            }

            delegate: Loader {
                id: row
                required property var modelData
                width: notifList.width
                sourceComponent: row.modelData.header ? groupHeader : appStack

                Component {
                    id: groupHeader
                    SectionLabel {
                        width: row.width
                        topPadding: 4
                        bottomPadding: 0
                        text: row.modelData.header
                    }
                }
                Component {
                    id: appStack
                    AppStack {
                        width: row.width
                        appKey: row.modelData.app
                        appName: row.modelData.name
                        entries: row.modelData.entries
                        expanded: !!root.expandedApps[row.modelData.app]
                        onToggleExpanded: root.setExpanded(row.modelData.app, !root.expandedApps[row.modelData.app])
                        onActivated: (entry) => {
                            NotificationHistory.activate(entry)
                            ShellState.activePopup = ""
                        }
                    }
                }
            }
        }
        // notifList's fade: a 48px ramp from transparent at each end that
        // has more beyond it, opaque between (rendered only into its
        // layer, never on screen).
        Item {
            id: notifFadeMask
            readonly property real ramp: Math.min(0.5, 48 / Math.max(1, height))
            width: notifList.width
            height: notifList.height
            visible: false
            layer.enabled: true
            Rectangle {
                anchors.fill: parent
                gradient: Gradient {
                    GradientStop { position: 0; color: notifList.fadeTop ? "transparent" : "white" }
                    GradientStop { position: notifFadeMask.ramp; color: "white" }
                    GradientStop { position: 1 - notifFadeMask.ramp; color: "white" }
                    GradientStop { position: 1; color: notifList.fadeBottom ? "transparent" : "white" }
                }
            }
        }
        // Between the notifications and the phone card.
        Rectangle {
            id: notifDivider
            visible: notifList.visible
            anchors.bottom: phoneCard.top
            anchors.bottomMargin: Theme.sectionSpacing
            width: parent.width
            height: 1
            color: Theme.separator
        }
        PhoneCard {
            id: phoneCard
            anchors.bottom: parent.bottom
            anchors.bottomMargin: Theme.surfacePadding
            width: parent.width
            screenName: root.screenName
        }
    }

    // History as one stack per app -- every notification from the same app
    // together, however many others arrived in between (NotificationHistory
    // itself only folds *consecutive* same app + summary runs). Stacks are
    // ordered by their newest notification, and sit in the section of that
    // newest one: chat apps first ("Messages"), then the rest by day.
    // Entries are kept newest first, so each stack is too.
    readonly property var groupedEntries: {
        void root.shown // re-read "today" whenever the card opens
        const now = new Date()
        const startToday = new Date(now.getFullYear(), now.getMonth(), now.getDate()).getTime()
        const startYesterday = startToday - 86400000
        const apps = []
        const byKey = {}
        for (const e of NotificationHistory.entries) {
            const key = root.appKey(e)
            if (!byKey[key]) {
                byKey[key] = { app: key, name: e.appName || e.desktopEntry || "Notifications", entries: [] }
                apps.push(byKey[key])
            }
            byKey[key].entries.push(e)
        }
        const sections = { "Messages": [], "Today": [], "Yesterday": [], "Earlier": [] }
        for (const a of apps) {
            const newest = a.entries[0]
            if (root.isMessage(newest)) sections["Messages"].push(a)
            else if (newest.time >= startToday) sections["Today"].push(a)
            else if (newest.time >= startYesterday) sections["Yesterday"].push(a)
            else sections["Earlier"].push(a)
        }
        const out = []
        for (const label of ["Messages", "Today", "Yesterday", "Earlier"]) {
            if (sections[label].length === 0) continue
            out.push({ header: label })
            for (const a of sections[label]) out.push(a)
        }
        return out
    }
    // Same app: by sender name (what the toast shows), else desktop entry.
    function appKey(e) {
        return (e.appName || e.desktopEntry || "").toLowerCase()
    }
    // Stacks opened with "Show all", by appKey; all fold again on close.
    property var expandedApps: ({})
    function setExpanded(key, on) {
        const next = Object.assign({}, root.expandedApps)
        if (on) next[key] = true
        else delete next[key]
        root.expandedApps = next
    }
    onShownChanged: if (!root.shown) root.expandedApps = ({})
    // A chat app, by name, desktop entry or (phone notifications, see
    // NotificationEntry.phonePackage) Android package.
    function isMessage(e) {
        const s = [e.appName, e.desktopEntry, e.appIcon].filter(x => !!x).join(" ").toLowerCase()
        return /telegram|discord|vesktop|element|signal|whatsapp|slack|beeper|viber|messag|teams|matrix|fractal|nheko|thunderbird-chat|skype|zulip|mattermost/.test(s)
    }
}
