import QtQuick
import Quickshell
import Quickshell.Io

// Settings > Accessibility: cursor size and hiding (LookSettings --
// Hyprland's cursor options and the cursor-size env, look.json), larger
// text in apps (GNOME's text-scaling-factor, which GTK and qt6ct-themed
// Qt apps read), screen zoom (Hyprland's cursor:zoom_factor, live only --
// it's a magnifier for the moment, a reload resets it) and reduced motion
// (the animations switch).
Column {
    id: page
    spacing: Theme.sectionSpacing + 6

    property string section: ""

    property real textScale: 1
    Process {
        running: true
        command: ["gsettings", "get", "org.gnome.desktop.interface", "text-scaling-factor"]
        stdout: StdioCollector { onStreamFinished: page.textScale = parseFloat(text) || 1 }
    }
    function setTextScale(v) {
        page.textScale = v
        textTimer.restart()
    }
    Timer {
        id: textTimer
        interval: 300
        onTriggered: Quickshell.execDetached(["gsettings", "set", "org.gnome.desktop.interface",
            "text-scaling-factor", page.textScale.toFixed(2)])
    }

    property real zoom: 1
    Process {
        running: true
        command: ["hyprctl", "getoption", "cursor:zoom_factor", "-j"]
        stdout: StdioCollector {
            onStreamFinished: { try { page.zoom = JSON.parse(text).float || 1 } catch (e) {} }
        }
    }
    function setZoom(v) {
        page.zoom = v
        Quickshell.execDetached(["hyprctl", "eval", "hl.config({cursor={zoom_factor=" + v.toFixed(2) + "}})"])
    }

    Column {
        width: parent.width
        spacing: 6
        SectionLabel { text: "Seeing" }
        SettingsSlider {
            title: "Text size in apps"
            glyph: "\u{f0284}" // nf-md-format_size
            value: (page.textScale - 0.8) / 1.2
            valueText: Math.round(page.textScale * 100) + "%"
            onMoved: v => {
                let f = 0.8 + v * 1.2
                if (Math.abs(f - 1) < 0.04) f = 1
                page.setTextScale(Math.round(f * 20) / 20)
            }
        }
        SettingsSlider {
            title: "Zoom"
            glyph: "\u{f0349}" // nf-md-magnify
            value: (page.zoom - 1) / 3
            valueText: page.zoom <= 1 ? "Off" : page.zoom.toFixed(1) + "×"
            onMoved: v => page.setZoom(Math.round((1 + v * 3) * 10) / 10)
        }
        SettingsCaption {
            text: "Zoom follows the pointer and lasts until you turn it off or the config reloads. Text size applies to apps started afterwards."
        }
    }

    Column {
        width: parent.width
        spacing: 6
        SectionLabel { text: "Pointer" }
        SettingsSlider {
            title: "Cursor size"
            glyph: "\u{f01c0}" // nf-md-cursor_default
            value: (LookSettings.cursorSize - 16) / 48
            valueText: LookSettings.cursorSize + " px"
            onMoved: v => LookSettings.set("cursorSize", Math.round((16 + v * 48) / 8) * 8)
        }
        SettingsStepRow {
            glyph: "\u{f01c0}"
            title: "Hide the cursor when idle"
            subtitle: "Once the pointer sits still that long"
            readonly property var steps: [0, 1, 3, 5, 10, 30]
            readonly property int idx: Math.max(0, steps.indexOf(LookSettings.cursorHide))
            valueText: LookSettings.cursorHide > 0 ? LookSettings.cursorHide + " s" : "Never"
            canDecrease: idx > 0
            canIncrease: idx < steps.length - 1
            onDecrease: LookSettings.set("cursorHide", steps[idx - 1])
            onIncrease: LookSettings.set("cursorHide", steps[idx + 1])
        }
        SettingsRow {
            clickable: false
            glyph: "\u{f030c}"
            active: LookSettings.hideOnKeyPress
            title: "Hide the cursor while typing"
            subtitle: "It comes back when the mouse moves"
            Switch {
                checked: LookSettings.hideOnKeyPress
                onToggled: LookSettings.set("hideOnKeyPress", !LookSettings.hideOnKeyPress)
            }
        }
    }

    Column {
        width: parent.width
        spacing: 6
        SectionLabel { text: "Motion" }
        SettingsRow {
            clickable: false
            glyph: "\u{f00b5}"
            active: !LookSettings.animations
            title: "Reduce motion"
            subtitle: "Nothing slides, grows or spins: windows, workspaces and the shell"
            Switch {
                checked: !LookSettings.animations
                onToggled: LookSettings.set("animations", !LookSettings.animations)
            }
        }
    }
}
