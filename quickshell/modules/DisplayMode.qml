pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

// How a laptop's panel and external monitors are used: extend, mirror, one
// side only. hypr/keybindings.lua owns it (SichosDisplayMode.set, the lid and
// hotplug rules, the saved state); this is what DisplayModeMenu.qml
// (SUPER+P), Settings > Displays and the Display popup show and call.
Singleton {
    id: root

    // short: for the popup's narrow segments
    readonly property var modes: [
        { value: "internal", label: "Built-in only", short: "Built-in", note: "External displays off" },
        { value: "mirror", label: "Mirror", short: "Mirror", note: "Same picture on every display" },
        { value: "extend", label: "Extend", short: "Extend", note: "One desktop across all displays" },
        { value: "external", label: "External only", short: "External", note: "Built-in display off" }
    ]
    // The saved choice, as Hyprland's config wrote it
    property string mode: "extend"
    // There's a built-in panel and something else to use with it. `monitors`
    // is `monitors all`, so switched-off and mirroring outputs count too.
    readonly property bool available: DisplayConfig.monitors.some(m => Displays.isLaptopPanel(m.name))
        && DisplayConfig.monitors.some(m => !Displays.isLaptopPanel(m.name) && !/^(SICHLINK|HEADLESS|FALLBACK)/.test(m.name))

    function entry(value) { return root.modes.find(m => m.value === value) }
    function labelOf(value) { return root.entry(value)?.label ?? value }
    function describe(value) { return root.entry(value)?.note ?? "" }

    function set(value) {
        if (!root.entry(value)) return
        Quickshell.execDetached(["hyprctl", "eval", 'SichosDisplayMode.set("' + value + '")'])
    }

    property FileView _file: FileView {
        path: (Quickshell.env("XDG_STATE_HOME") || Quickshell.env("HOME") + "/.local/state") + "/sichos/display-mode.json"
        printErrors: false
        watchChanges: true
        onFileChanged: reload()
        onLoaded: {
            try { root.mode = JSON.parse(text()).mode } catch (e) { /* mid-write: the next change re-reads */ }
            DisplayConfig.refresh()
        }
    }
}
