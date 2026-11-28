pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

// Mouse & touchpad settings: Settings > Mouse & Touchpad (pointer speed and
// acceleration, left-handed, scroll speed, focus follows mouse; touchpad
// natural scroll, tap to click, disable while typing, click method, scroll
// speed; the workspace swipe). All of it is Hyprland's own input.* /
// gestures.* options: set live with `hyprctl eval hl.config(...)` and read
// back by hypr/input.lua from pointer.json on every config load (the same
// arrangement as TabletSettings / tablet.json), so input.lua never gets
// edited and a reload keeps them. Defaults here = what input.lua used to
// hardcode, so a missing file changes nothing.
//
// The swipe is the exception: it's an hl.gesture() registration, not an
// option, and this build has no call to drop one -- turning it off or
// changing the finger count reloads the config (`hyprctl reload`), which
// re-registers gestures from the JSON. A reload also resets monitor rules;
// HdrSettings re-applies HDR on `configreloaded`, as it does for any reload.
QtObject {
    id: root

    readonly property real sensitivity: _a.sensitivity       // -1..1, 0 = as is
    readonly property string accelProfile: _a.accelProfile === "flat" ? "flat" : "adaptive"
    readonly property bool leftHanded: _a.leftHanded
    readonly property real scrollFactor: _a.scrollFactor     // mouse wheel
    readonly property int followMouse: _a.followMouse        // 1 = focus follows, 0 = click
    readonly property bool naturalScroll: _a.naturalScroll   // touchpad only
    readonly property bool tapToClick: _a.tapToClick
    readonly property bool disableWhileTyping: _a.disableWhileTyping
    readonly property bool clickfinger: _a.clickfinger       // click by finger count, not area
    readonly property bool middleEmulation: _a.middleEmulation
    readonly property real touchpadScroll: _a.touchpadScroll
    readonly property bool swipe: _a.swipe
    readonly property int swipeFingers: _a.swipeFingers
    readonly property bool swipeInvert: _a.swipeInvert

    function set(key, value) {
        if (_a[key] === value) return
        _a[key] = value
        if (key === "swipe" || key === "swipeFingers") _reload.restart()
        else _applyTimer.restart()
    }

    // Sliders call set() per pixel; one hyprctl per settle is plenty
    property Timer _applyTimer: Timer { interval: 80; onTriggered: root._apply() }
    property Timer _reload: Timer {
        interval: 300 // after the file is written
        onTriggered: Quickshell.execDetached(["hyprctl", "reload"])
    }
    function _apply() {
        Quickshell.execDetached(["hyprctl", "eval", "hl.config({input={"
            + "sensitivity=" + root.sensitivity.toFixed(2)
            + ',accel_profile="' + root.accelProfile + '"'
            + ",left_handed=" + root.leftHanded
            + ",scroll_factor=" + root.scrollFactor.toFixed(2)
            + ",follow_mouse=" + root.followMouse
            + ",touchpad={natural_scroll=" + root.naturalScroll
            + ",tap_to_click=" + root.tapToClick
            + ",disable_while_typing=" + root.disableWhileTyping
            + ",clickfinger_behavior=" + root.clickfinger
            + ",middle_button_emulation=" + root.middleEmulation
            + ",scroll_factor=" + root.touchpadScroll.toFixed(2)
            + "}},gestures={workspace_swipe_invert=" + root.swipeInvert + "}})"])
    }

    // Whether there's a touchpad at all (`hyprctl devices`), for the page's
    // empty state -- read once per page open, devices rarely change
    property bool hasTouchpad: true
    function refreshDevices() { _devices.running = true }
    property Process _devices: Process {
        command: ["hyprctl", "devices", "-j"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    root.hasTouchpad = JSON.parse(text).mice.some(m => /touchpad/i.test(m.name))
                } catch (e) {}
            }
        }
    }

    property FileView _file: FileView {
        path: Quickshell.env("HOME") + "/.config/quickshell/pointer.json"
        printErrors: false
        onAdapterUpdated: writeAdapter()

        adapter: JsonAdapter {
            id: _a
            property real sensitivity: 0
            property string accelProfile: "adaptive" // Hyprland rejects ""
            property bool leftHanded: false
            property real scrollFactor: 1
            property int followMouse: 1
            property bool naturalScroll: true
            property bool tapToClick: true
            property bool disableWhileTyping: true
            property bool clickfinger: false
            property bool middleEmulation: false
            property real touchpadScroll: 1
            property bool swipe: true
            property int swipeFingers: 3
            property bool swipeInvert: true
        }
    }
}
