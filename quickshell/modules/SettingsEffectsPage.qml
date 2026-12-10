import QtQuick
import Quickshell

// Settings > Transparency & Effects: Solid Background and the see-through
// amount of the bar, kitty and this window (ShellState / BarSettings, the
// Control Center's Transparency calls), and window animations
// (LookSettings, look.json).
Column {
    id: page
    spacing: Theme.sectionSpacing + 6

    property string section: ""

    Column {
        width: parent.width
        spacing: 6
        SectionLabel { text: "Transparency" }
        SettingsRow {
            clickable: false
            glyph: "\u{f042}"
            active: ShellState.transparencyOpaque
            title: "Solid Background"
            subtitle: ShellState.transparencyOpaque ? "The bar, terminals and Settings are fully opaque"
                : "The bar, terminals and Settings show the wallpaper through"
            Switch {
                checked: ShellState.transparencyOpaque
                onToggled: ShellState.setTransparencyOpaque(!ShellState.transparencyOpaque)
            }
        }
        // Moving it while Solid switches back to glass -- otherwise the
        // drag would change nothing visible (same as the Control Center)
        SettingsSlider {
            title: "Opacity"
            subtitle: ShellState.transparencyOpaque ? "Moving it turns Solid Background off" : "The bar, terminals and Settings"
            glyph: "\u{f042}" // nf-fa-adjust
            dim: ShellState.transparencyOpaque
            value: (BarSettings.terminalOpacity - 0.5) / 0.45
            valueText: Math.round(BarSettings.terminalOpacity * 100) + "%"
            onMoved: v => {
                ShellState.setTerminalOpacity(0.5 + v * 0.45)
                if (ShellState.transparencyOpaque) ShellState.setTransparencyOpaque(false)
            }
        }
        SettingsCaption {
            text: "Over an empty desktop the bar is clear. A monitor with HDR on stays solid either way."
        }
    }

    Column {
        width: parent.width
        spacing: 6
        SectionLabel { text: "Motion" }
        SettingsRow {
            clickable: false
            glyph: "\u{f00b5}"
            active: LookSettings.animations
            title: "Animations"
            subtitle: LookSettings.animations ? "Windows, workspaces and the shell slide and fade"
                : "Off: things change in place, with fades only"
            Switch {
                checked: LookSettings.animations
                onToggled: LookSettings.set("animations", !LookSettings.animations)
            }
        }
        SettingsRow {
            glyph: "\u{f03d8}"
            title: "Colors follow the wallpaper"
            subtitle: "In Wallpaper & Colors"
            chevron: true
            onClicked: SettingsState.show("wallpaper")
            onMore: SettingsState.show("wallpaper")
        }
    }
}
