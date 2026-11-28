pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

// Window and effect settings: Settings > Windows & Workspaces (layout,
// gaps, rounding, dim unfocused, resize on border), Transparency & Effects (animations) and Accessibility (hide the
// idle cursor, hide it while typing, cursor size). Hyprland options, set
// live with `hyprctl eval hl.config(...)` and read back by
// hypr/look_and_feel.lua from look.json on every config load -- the same
// arrangement as MouseSettings / pointer.json -- so no .lua file is ever
// edited. Defaults here = what look_and_feel.lua hardcoded before.
//
// Cursor size is the odd one: it's the XCURSOR_SIZE / HYPRCURSOR_SIZE
// environment (hypr/env.lua reads it from here at startup), so a change
// is pushed live with `hyprctl setcursor` and to GTK apps through
// gsettings; apps already running keep their old size until restarted.
QtObject {
    id: root

    readonly property string layout: ["dwindle", "master", "scrolling"].includes(_a.layout) ? _a.layout : "dwindle"
    readonly property int gapsIn: _a.gapsIn
    readonly property int gapsOut: _a.gapsOut
    readonly property int rounding: _a.rounding
    readonly property bool dimInactive: _a.dimInactive
    readonly property bool resizeOnBorder: _a.resizeOnBorder
    readonly property bool animations: _a.animations
    readonly property real cursorHide: _a.cursorHide          // seconds idle, 0 = never
    readonly property bool hideOnKeyPress: _a.hideOnKeyPress
    readonly property int cursorSize: _a.cursorSize

    function set(key, value) {
        if (_a[key] === value) return
        _a[key] = value
        if (key === "cursorSize") _cursorTimer.restart()
        else _applyTimer.restart()
    }

    property Timer _applyTimer: Timer { interval: 80; onTriggered: root._apply() }
    function _apply() {
        Quickshell.execDetached(["hyprctl", "eval", "hl.config({"
            + "general={layout=\"" + root.layout + "\""
            + ",gaps_in=" + root.gapsIn
            + ",gaps_out=" + root.gapsOut
            + ",resize_on_border=" + root.resizeOnBorder + "}"
            + ",decoration={rounding=" + root.rounding
            + ",dim_inactive=" + root.dimInactive + "}"
            + ",animations={enabled=" + root.animations + "}"
            + ",cursor={inactive_timeout=" + root.cursorHide.toFixed(1)
            + ",hide_on_key_press=" + root.hideOnKeyPress + "}"
            + "})"])
    }
    property Timer _cursorTimer: Timer {
        interval: 300 // a slider drag settles
        onTriggered: {
            const s = String(root.cursorSize)
            Quickshell.execDetached(["hyprctl", "setcursor", "default", s])
            Quickshell.execDetached(["gsettings", "set", "org.gnome.desktop.interface", "cursor-size", s])
        }
    }

    property FileView _file: FileView {
        path: Quickshell.env("HOME") + "/.config/quickshell/look.json"
        printErrors: false
        onAdapterUpdated: writeAdapter()

        adapter: JsonAdapter {
            id: _a
            property string layout: "dwindle"
            property int gapsIn: 0
            property int gapsOut: 0
            property int rounding: 0
            property bool dimInactive: false
            property bool resizeOnBorder: false
            property bool animations: true
            property real cursorHide: 0
            property bool hideOnKeyPress: false
            property int cursorSize: 24
        }
    }
}
