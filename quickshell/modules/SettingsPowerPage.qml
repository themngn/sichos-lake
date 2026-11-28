import QtQuick
import Quickshell
import Quickshell.Services.UPower as UP

// Settings > Power: power profile (power-profiles-daemon), the battery
// (PowerInfo: level, health, cycles, live wattage, charge limit), what
// closing the lid does (LidSettings, read by hypr/keybindings.lua's lid
// binds) and Stay Awake (ShellState, the toggle row's idle inhibitor).
Column {
    id: page
    spacing: Theme.sectionSpacing + 6

    // PowerInfo samples sysfs (health, cycles) only while someone looks
    Binding { target: PowerInfo; property: "active"; value: true }

    // Which subpage (SettingsState's children) is showing; "" = all of it
    property string section: ""
    function shows(s) { return page.section === "" || page.section === s }

    readonly property var bat: PowerInfo.battery
    readonly property bool hasBattery: PowerInfo.present

    Column {
        visible: page.shows("power-energy")
        width: parent.width
        spacing: 6
        SectionLabel { text: "Power Mode" }
        SettingsCard {
            readonly property int prof: UP.PowerProfiles.profile
            active: true
            glyph: prof === UP.PowerProfile.PowerSaver ? "\u{f032a}" // nf-md-leaf
                : prof === UP.PowerProfile.Performance ? "\u{f1e6}" : "\u{f24e}" // plug / balance scale
            title: prof === UP.PowerProfile.PowerSaver ? "Power saver"
                : prof === UP.PowerProfile.Performance ? "Performance" : "Balanced"
            subtitle: prof === UP.PowerProfile.PowerSaver ? "Longer battery life, lower performance"
                : prof === UP.PowerProfile.Performance ? "Highest performance, more heat and power use"
                : "Performance and power use balanced automatically"
            SettingsSegmented {
                width: parent.width
                options: [
                    { value: UP.PowerProfile.PowerSaver, label: "Power saver" },
                    { value: UP.PowerProfile.Balanced, label: "Balanced" },
                    { value: UP.PowerProfile.Performance, label: "Performance" }
                ].filter(o => o.value !== UP.PowerProfile.Performance || UP.PowerProfiles.hasPerformanceProfile)
                current: UP.PowerProfiles.profile
                onPicked: v => UP.PowerProfiles.profile = v
            }
        }
    }

    Column {
        visible: page.hasBattery && page.shows("power-energy")
        width: parent.width
        spacing: 6
        SectionLabel { text: "Battery" }
        SettingsRow {
            id: levelRow
            clickable: false
            active: true
            readonly property real level: page.bat ? page.bat.percentage : 0
            readonly property bool charging: page.bat && page.bat.state === UP.UPowerDeviceState.Charging
            glyph: levelRow.charging ? "\u{f0084}" : "\u{f0079}" // nf-md-battery_charging / battery
            title: Math.round(levelRow.level * 100) + "%"
            titleTail: PowerInfo.timeText()
            subtitle: (PowerInfo.onBattery ? "On battery" : "Plugged in")
                + (PowerInfo.watts !== 0 ? " · " + (PowerInfo.watts > 0 ? "+" : "") + PowerInfo.watts.toFixed(1) + " W" : "")
            Rectangle {
                width: 140
                height: 8
                radius: 4
                color: Theme.track
                Rectangle {
                    width: parent.width * levelRow.level
                    height: parent.height
                    radius: 4
                    color: levelRow.level < 0.15 && !levelRow.charging ? Theme.critical : Theme.accent
                }
            }
        }
        SettingsRow {
            clickable: false
            glyph: "\u{f02d1}" // nf-md-heart_pulse
            title: "Health"
            subtitle: [
                PowerInfo.healthPercent >= 0 ? Math.round(PowerInfo.healthPercent) + "% of design capacity" : "Unknown",
                PowerInfo.energyFullWh > 0 ? PowerInfo.energyFullWh.toFixed(1) + " Wh full" : "",
                PowerInfo.cycles >= 0 ? PowerInfo.cycles + " cycles" : ""
            ].filter(s => s).join(" · ")
        }
        SettingsRow {
            visible: PowerInfo.chargeLimitSupported
            clickable: false
            active: PowerInfo.chargeLimitEnabled
            busy: PowerInfo.chargeLimitBusy
            glyph: "\u{f12a3}" // nf-md-battery_heart_variant
            title: "Limit charging"
            subtitle: PowerInfo.chargeLimitError
                || ("Stop at " + PowerInfo.chargeLimitEnd + "%, resume below " + PowerInfo.chargeLimitStart + "% · easier on the battery")
            Switch {
                checked: PowerInfo.chargeLimitEnabled
                onToggled: PowerInfo.setChargeLimit(!PowerInfo.chargeLimitEnabled)
            }
        }
    }

    Column {
        visible: page.shows("power-lid")
        width: parent.width
        spacing: 6
        SectionLabel { text: "Behaviour" }
        SettingsRow {
            visible: page.hasBattery
            clickable: false
            glyph: LidSettings.sleep ? "\u{f04b2}" : "\u{f0322}" // nf-md-sleep / laptop
            title: "When the lid closes"
            subtitle: LidSettings.sleep ? "Sleep" : "Turn the screen off and keep working (with another monitor connected)"
            SettingsSegmented {
                options: [{ value: true, label: "Sleep" }, { value: false, label: "Keep on" }]
                current: LidSettings.sleep
                onPicked: v => LidSettings.setSleep(v)
            }
        }
        SettingsRow {
            clickable: false
            active: ShellState.idleActive
            glyph: "\u{f0176}" // nf-md-coffee
            title: "Stay Awake"
            subtitle: ShellState.idleActive
                ? (ShellState.idleActiveUntil > 0 ? "Until " + new Date(ShellState.idleActiveUntil).toLocaleTimeString(Qt.locale(), "HH:mm") : "No sleep or screen lock until turned off")
                : "Screen locks and sleeps when idle"
            Switch {
                checked: ShellState.idleActive
                onToggled: ShellState.setIdleActive(!ShellState.idleActive, 0)
            }
        }
    }

    // The idle timers (IdleSettings: hypridle.conf's listeners, the same
    // values the Stay Awake popup steps through)
    Column {
        visible: page.shows("power-lid")
        width: parent.width
        spacing: 6
        SectionLabel { text: ShellState.idleActive ? "When idle · paused by Stay Awake" : "When idle" }
        TimerRow {
            glyph: "\u{f033e}" // nf-md-lock
            title: "Lock the screen after"
            never: IdleSettings.lockNever
            current: IdleSettings.lockTotal
            steps: IdleSettings.stepsWith(IdleSettings.minuteSteps, IdleSettings.lockTotal)
            amount: IdleSettings.minutesText(IdleSettings.lockTotal)
            onPick: v => IdleSettings.setLock(v)
        }
        TimerRow {
            glyph: "\u{f00de}" // nf-md-brightness_4
            title: "Dim first"
            available: !IdleSettings.lockNever
            never: IdleSettings.dimNever
            current: IdleSettings.dimSeconds
            steps: IdleSettings.stepsWith(IdleSettings.secondSteps, IdleSettings.dimSeconds)
            amount: IdleSettings.dimSeconds + " s before"
            onPick: v => IdleSettings.setDim(v)
        }
        TimerRow {
            glyph: "\u{f0379}"
            title: "Turn screens off after"
            never: IdleSettings.offNever
            current: IdleSettings.offTotal
            steps: IdleSettings.stepsWith(IdleSettings.minuteSteps, IdleSettings.offTotal)
            amount: IdleSettings.minutesText(IdleSettings.offTotal)
            onPick: v => IdleSettings.setOff(v)
        }
    }

    // − / + walk the steps, "Never" past the last one
    component TimerRow: SettingsStepRow {
        id: tr
        property bool never: false
        property int current: 0
        property var steps: []
        signal pick(int value) // -1 = never
        readonly property int idx: tr.steps.indexOf(tr.current)
        property string amount: ""
        active: !tr.never && tr.available
        valueText: tr.never ? "Never" : tr.amount
        canDecrease: tr.never || tr.idx > 0
        canIncrease: !tr.never
        onDecrease: tr.pick(tr.never ? tr.steps[tr.steps.length - 1] : tr.steps[tr.idx - 1])
        onIncrease: tr.pick(tr.idx >= tr.steps.length - 1 ? -1 : tr.steps[tr.idx + 1])
    }
}
