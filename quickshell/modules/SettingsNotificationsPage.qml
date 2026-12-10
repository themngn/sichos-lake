import QtQuick
import Quickshell

// Settings > Notifications & Focus: Do Not Disturb (ShellState, the toggle
// row's and Control Center's switch, with the same timed mutes), how long
// toasts stay up, the notification history (NotificationHistory), Game
// Focus (GameFocus: dim the other screens while a fullscreen game has
// focus) and a pointer to the phone's own notification settings.
Column {
    id: page
    spacing: Theme.sectionSpacing + 6

    property string section: ""

    property real now: Date.now()
    Timer { interval: 30000; running: true; repeat: true; onTriggered: page.now = Date.now() }
    function nextMorning() {
        const d = new Date()
        if (d.getHours() >= 8) d.setDate(d.getDate() + 1)
        d.setHours(8, 0, 0, 0)
        return d.getTime()
    }
    function untilText() {
        if (!ShellState.notificationsMuted) return "Notifications show as usual"
        if (ShellState.notificationsMutedUntil <= 0) return "Muted until you turn it off"
        const d = new Date(ShellState.notificationsMutedUntil)
        const today = d.toDateString() === new Date(page.now).toDateString()
        return "Muted until " + Qt.formatDateTime(d, today ? "HH:mm" : "ddd HH:mm")
    }

    Column {
        width: parent.width
        spacing: 6
        SectionLabel { text: "Do Not Disturb" }
        SettingsCard {
            glyph: ShellState.notificationsMuted ? "\u{f009b}" : "\u{f009a}" // bell_off / bell
            active: ShellState.notificationsMuted
            title: "Do Not Disturb"
            subtitle: page.untilText()
            trailing: Switch {
                checked: ShellState.notificationsMuted
                onToggled: ShellState.setNotificationsMuted(!ShellState.notificationsMuted, 0)
            }
            Flow {
                width: parent.width
                spacing: 6
                Repeater {
                    model: [{ minutes: 30, label: "For 30 min" }, { minutes: 60, label: "For 1 hour" },
                        { minutes: 120, label: "For 2 hours" }, { minutes: -1, label: "Until 08:00" }]
                    delegate: SettingsButton {
                        required property var modelData
                        centered: false
                        label: modelData.label
                        onClicked: modelData.minutes > 0
                            ? ShellState.setNotificationsMuted(true, modelData.minutes)
                            : ShellState.muteNotificationsUntil(page.nextMorning())
                    }
                }
            }
        }
    }

    Column {
        width: parent.width
        spacing: 6
        SectionLabel { text: "Pop-ups" }
        SettingsStepRow {
            glyph: "\u{f0150}"
            title: "Show each notification for"
            subtitle: "Low-priority ones go sooner; urgent ones stay until closed"
            valueText: ShellState.toastSeconds + " s"
            canDecrease: ShellState.toastSeconds > 2
            canIncrease: ShellState.toastSeconds < 30
            onDecrease: ShellState.setToastSeconds(ShellState.toastSeconds - (ShellState.toastSeconds > 10 ? 5 : 1))
            onIncrease: ShellState.setToastSeconds(ShellState.toastSeconds + (ShellState.toastSeconds >= 10 ? 5 : 1))
        }
        SettingsRow {
            clickable: false
            glyph: "\u{f02da}" // nf-md-history
            title: "History"
            subtitle: NotificationHistory.entries.length === 0 ? "Empty"
                : NotificationHistory.entries.length + (NotificationHistory.entries.length === 1 ? " notification" : " notifications") + " in the Notifications card (the bell)"
            SettingsButton {
                visible: NotificationHistory.entries.length > 0
                label: "Clear"
                onClicked: NotificationHistory.clear()
            }
        }
        SettingsRow {
            glyph: "\u{f011c}"
            title: "Phone notifications"
            subtitle: "Choose which phone apps show up here"
            chevron: true
            onClicked: SettingsState.show("phone-notifications")
            onMore: SettingsState.show("phone-notifications")
        }
    }

    Column {
        width: parent.width
        spacing: 6
        SectionLabel { text: "Game Focus" }
        SettingsRow {
            clickable: false
            glyph: "\u{f02b4}"
            active: GameFocus.enabled
            title: "Game Focus"
            subtitle: !GameFocus.enabled ? "Dims the other screens while a fullscreen game has focus"
                : GameFocus.dimming ? "On " + GameFocus.gameMonitor + " · other screens dimmed"
                : "On · waiting for a fullscreen game"
            Switch {
                checked: GameFocus.enabled
                onToggled: GameFocus.enabled = !GameFocus.enabled
            }
        }
        SettingsSlider {
            title: "Dim other screens"
            glyph: "\u{f00de}"
            dim: !GameFocus.enabled
            value: (GameFocus.dimAmount - GameFocus.minDim) / (GameFocus.maxDim - GameFocus.minDim)
            valueText: Math.round(GameFocus.dimAmount * 100) + "%"
            onMoved: v => GameFocus.setDimAmount(GameFocus.minDim + v * (GameFocus.maxDim - GameFocus.minDim))
        }
        SettingsRow {
            glyph: "\u{f00e0}"
            active: GameFocus.useBrightness
            title: "Use screen brightness"
            subtitle: "Backlight and DDC/CI brightness first, overlay for the rest"
            Switch {
                checked: GameFocus.useBrightness
                onToggled: GameFocus.useBrightness = !GameFocus.useBrightness
            }
        }
    }
}
