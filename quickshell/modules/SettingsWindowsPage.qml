import QtQuick
import Quickshell

// Settings > Windows & Workspaces: tiling layout, gaps, rounding, dimming
// unfocused windows, resizing by the edges (Window Behavior) -- LookSettings, Hyprland options applied
// live and kept in look.json for hypr/look_and_feel.lua. The workspace
// pool (workspaces.lua) has nothing to set; the Workspaces section explains
// it. (workspace_back_and_forth was left out: workspaces.lua's binds focus
// through their own dispatch, untested with it.)
Column {
    id: page
    spacing: Theme.sectionSpacing + 6

    property string section: ""
    function shows(s) { return page.section === "" || page.section === s }

    Column {
        visible: page.shows("window-behavior")
        width: parent.width
        spacing: 6
        SectionLabel { text: "Layout" }
        SettingsCard {
            active: true
            glyph: "\u{f056e}" // nf-md-view_dashboard
            title: "Tiling layout"
            subtitle: LookSettings.layout === "dwindle" ? "Each new window splits the focused one in two"
                : LookSettings.layout === "master" ? "One large main window, the others stacked beside it"
                : "Windows sit in columns on a strip that scrolls sideways"
            SettingsSegmented {
                width: parent.width
                options: [{ value: "dwindle", label: "Split" }, { value: "master", label: "Main + stack" },
                    { value: "scrolling", label: "Scrolling" }]
                current: LookSettings.layout
                onPicked: v => LookSettings.set("layout", v)
            }
        }
    }

    Column {
        visible: page.shows("window-behavior")
        width: parent.width
        spacing: 6
        SectionLabel { text: "Spacing" }
        SettingsSlider {
            title: "Gaps between windows"
            glyph: "\u{f056e}"
            value: LookSettings.gapsIn / 20
            valueText: LookSettings.gapsIn === 0 ? "None" : LookSettings.gapsIn + " px"
            onMoved: v => LookSettings.set("gapsIn", Math.round(v * 20))
        }
        SettingsSlider {
            title: "Gaps at the screen edges"
            glyph: "\u{f056e}"
            value: LookSettings.gapsOut / 40
            valueText: LookSettings.gapsOut === 0 ? "None" : LookSettings.gapsOut + " px"
            onMoved: v => LookSettings.set("gapsOut", Math.round(v * 40))
        }
        SettingsSlider {
            title: "Rounded corners"
            glyph: "\u{f056e}"
            value: LookSettings.rounding / 20
            valueText: LookSettings.rounding === 0 ? "Square" : LookSettings.rounding + " px"
            onMoved: v => LookSettings.set("rounding", Math.round(v * 20))
        }
    }

    Column {
        visible: page.shows("window-behavior")
        width: parent.width
        spacing: 6
        SectionLabel { text: "Behavior" }
        SettingsRow {
            clickable: false
            glyph: "\u{f00de}" // nf-md-brightness_4
            active: LookSettings.dimInactive
            title: "Dim unfocused windows"
            subtitle: "Makes the window you're typing into stand out"
            Switch {
                checked: LookSettings.dimInactive
                onToggled: LookSettings.set("dimInactive", !LookSettings.dimInactive)
            }
        }
        SettingsRow {
            clickable: false
            glyph: "\u{f0a24}"
            active: LookSettings.resizeOnBorder
            title: "Resize by dragging edges"
            subtitle: "SUPER + right-drag resizes either way"
            Switch {
                checked: LookSettings.resizeOnBorder
                onToggled: LookSettings.set("resizeOnBorder", !LookSettings.resizeOnBorder)
            }
        }
        SettingsRow {
            glyph: "\u{f0cfd}"
            title: "Focus follows the mouse"
            subtitle: "In Mouse & Touchpad"
            chevron: true
            onClicked: SettingsState.show("mouse-pointer")
            onMore: SettingsState.show("mouse-pointer")
        }
    }

    Column {
        visible: page.shows("workspaces")
        width: parent.width
        spacing: 6
        SectionLabel { text: "Workspaces" }
        SettingsRow {
            glyph: "\u{f0743}"
            title: "Swipe between workspaces"
            subtitle: "In Mouse & Touchpad"
            chevron: true
            onClicked: SettingsState.show("mouse-gestures")
            onMore: SettingsState.show("mouse-gestures")
        }
        SettingsCaption {
            text: "Workspaces are a shared pool: an empty one opens on whichever monitor you're on, and one with windows stays on the monitor it was last shown on. SUPER + a number goes to it, SUPER + SHIFT + a number moves the window there; right-click one in the bar to move it to another monitor."
        }
    }
}
