import QtQuick
import Quickshell
import Quickshell.Hyprland

// Settings > Displays: Night Light (ShellState: forced on/off, Follow
// schedule, warmth, the schedule's two times in hyprsunset.conf) and HDR
// (HdrSettings: the switch and which monitors take it), Text Rendering
// (OledText: QD-OLED subpixel strength, shell and Firefox). Display
// Configuration is SettingsDisplayConfig.qml, its own section.
Column {
    id: page
    spacing: Theme.sectionSpacing + 6

    // Which subpage (SettingsState's children) is showing; "" = all of it
    property string section: ""
    function shows(s) { return page.section === "" || page.section === s }

    Binding { target: Displays; property: "active"; value: true }

    function pad2(n) { return n < 10 ? "0" + n : "" + n }
    function fmt(m) { return m < 0 ? "--:--" : page.pad2(Math.floor(m / 60)) + ":" + page.pad2(m % 60) }
    // ±15 min, wrapping round midnight; an off-grid time snaps to the grid
    function stepTime(t, dir) {
        const next = dir > 0 ? Math.floor(t / 15) * 15 + 15 : Math.ceil(t / 15) * 15 - 15
        return (next + 1440) % 1440
    }

    // ── Display configuration ──
    SettingsDisplayConfig {
        visible: page.shows("display-config")
        width: parent.width
    }

    // ── Night Light ──
    Column {
        visible: page.shows("night-light")
        width: parent.width
        spacing: 6
        SettingsRow {
            clickable: false
            glyph: "\u{f0594}" // nf-md-weather_night
            active: ShellState.sunsetWarm
            title: "Night Light"
            subtitle: ShellState.sunsetWarm ? "On · warmer colors, less blue light" : "Off"
            Switch {
                checked: ShellState.sunsetWarm
                onToggled: ShellState.forceSunsetWarm(!ShellState.sunsetWarm)
            }
        }
        SettingsSlider {
            title: "Warmth"
            glyph: "\u{f0594}"
            dim: !ShellState.sunsetWarm
            value: (ShellState.sunsetKelvin - 2000) / 3000
            valueText: ShellState.sunsetKelvin + "K"
            onMoved: v => ShellState.setSunsetKelvin(Math.round((2000 + v * 3000) / 100) * 100)
        }
    }
    Column {
        visible: page.shows("night-light")
        width: parent.width
        spacing: 6
        SectionLabel { text: "Schedule" }
        SettingsRow {
            clickable: false
            glyph: "\u{f0150}" // nf-md-clock_outline
            active: ShellState.sunsetScheduleFollow
            title: "Follow schedule"
            subtitle: "Turns on and off by itself at the times below; switching it by hand lasts until the next one"
            Switch {
                checked: ShellState.sunsetScheduleFollow
                onToggled: ShellState.setScheduleFollow(!ShellState.sunsetScheduleFollow)
            }
        }
        SettingsStepRow {
            glyph: "\u{f0594}"
            title: "Night starts"
            available: ShellState.sunsetNightMin >= 0
            valueText: page.fmt(ShellState.sunsetNightMin)
            onDecrease: ShellState.setSunsetTimes(ShellState.sunsetDayMin, page.stepTime(ShellState.sunsetNightMin, -1))
            onIncrease: ShellState.setSunsetTimes(ShellState.sunsetDayMin, page.stepTime(ShellState.sunsetNightMin, 1))
        }
        SettingsStepRow {
            glyph: "\u{f0599}" // nf-md-weather_sunny
            title: "Day starts"
            available: ShellState.sunsetDayMin >= 0
            valueText: page.fmt(ShellState.sunsetDayMin)
            onDecrease: ShellState.setSunsetTimes(page.stepTime(ShellState.sunsetDayMin, -1), ShellState.sunsetNightMin)
            onIncrease: ShellState.setSunsetTimes(page.stepTime(ShellState.sunsetDayMin, 1), ShellState.sunsetNightMin)
        }
    }

    // ── HDR ──
    Column {
        visible: page.shows("hdr")
        width: parent.width
        spacing: 6
        SettingsRow {
            clickable: false
            glyph: "\u{f0aa2}"
            active: HdrSettings.active
            title: "HDR"
            subtitle: HdrSettings.active ? "On for the monitors picked below" : "Off · SUPER+SHIFT+H switches it"
            Switch {
                checked: HdrSettings.active
                onToggled: HdrSettings.setActive(!HdrSettings.active)
            }
        }
    }
    Column {
        visible: page.shows("hdr")
        width: parent.width
        spacing: 6
        SectionLabel { text: "Use HDR on" }
        Repeater {
            model: Displays.monitors.filter(m => !m.disabled)
            delegate: SettingsRow {
                id: monRow
                required property var modelData
                // Only a confirmed false counts as unsupported; null/undefined = can't tell
                readonly property bool capable: monRow.modelData.hdrCapable !== false
                compact: true
                glyph: monRow.modelData.laptop ? "\u{f0322}" : "\u{f0379}"
                active: HdrSettings.active && HdrSettings.isSelected(monRow.modelData.name)
                title: monRow.modelData.laptop ? "Built-in Display" : monRow.modelData.friendly
                subtitle: monRow.modelData.name + " · " + monRow.modelData.width + "×" + monRow.modelData.height
                    + (monRow.capable ? "" : " · no HDR support")
                opacity: monRow.capable ? 1 : 0.5
                onClicked: HdrSettings.toggleMonitor(monRow.modelData.name)
                Switch {
                    checked: HdrSettings.isSelected(monRow.modelData.name)
                    onToggled: HdrSettings.toggleMonitor(monRow.modelData.name)
                }
            }
        }
        SettingsCaption {
            text: "The bar and windows turn solid on a monitor while HDR is on there."
        }
    }

    // ── Text Rendering ──
    Column {
        id: textCol
        visible: page.shows("text-rendering")
        width: parent.width
        spacing: 6
        readonly property var strengths: [{ value: 0, label: "Grayscale" }, { value: 50, label: "50%" },
            { value: 75, label: "75%" }, { value: 100, label: "100%" }]
        Component.onCompleted: OledText.refresh()

        SettingsCard {
            visible: OledText.installed
            glyph: "\u{f0284}" // nf-md-format_size
            title: "Bar, launcher and Settings"
            subtitle: OledText.restartNeeded ? "Restart the shell to use this; the bar disappears for a moment"
                : OledText.shell === 0 ? "Smooth edges in shades of the text color"
                : "Sharper, using the QD-OLED's own subpixels"
            trailing: SettingsButton {
                visible: OledText.restartNeeded
                label: "Restart Shell"
                accent: true
                onClicked: OledText.restartShell()
            }
            SettingsSegmented {
                width: parent.width
                options: textCol.strengths
                current: OledText.shell
                onPicked: v => OledText.setShell(v)
            }
        }
        SettingsCard {
            visible: OledText.installed && OledText.firefoxWired
            glyph: "\u{f0284}"
            title: "Firefox"
            subtitle: "Used the next time Firefox starts"
            SettingsSegmented {
                width: parent.width
                options: textCol.strengths
                current: OledText.firefox
                onPicked: v => OledText.setFirefox(v)
            }
        }
        SettingsCaption {
            visible: OledText.checked
            text: OledText.installed
                ? "Applies on every screen. If letters get green or pink edges on one of them, pick a lower strength."
                : "QD-OLED text isn't set up on this machine, so text is grayscale. To add it, run oled-text/build.sh from the SichOS folder."
        }
    }
}
