pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

// Keyboard settings: Settings > Keyboard (layouts and their order, what
// Caps Lock does, the Compose key, key repeat, Num Lock at startup) plus
// the keyboard backlight. The input.* options are Hyprland's, set live with
// `hyprctl eval hl.config(...)` and read back by hypr/input.lua from
// keyboard.json on every config load (like MouseSettings / pointer.json).
// Defaults = what input.lua hardcoded before. Switching between layouts is
// SUPER+SPACE (keybindings.lua) or the bar's language pill.
QtObject {
    id: root

    readonly property var layouts: (_a.layouts || "us").split(",").filter(c => c)
    readonly property string caps: _a.caps         // "" or an xkb caps:/ctrl: option
    readonly property string compose: _a.compose   // "" or an xkb compose: option
    readonly property int repeatRate: _a.repeatRate     // keys per second
    readonly property int repeatDelay: _a.repeatDelay   // ms before repeating
    readonly property bool numlock: _a.numlock

    function set(key, value) {
        if (_a[key] === value) return
        _a[key] = value
        _applyTimer.restart()
    }
    function setLayouts(list) { root.set("layouts", list.filter(c => c).join(",") || "us") }
    function addLayout(code) { if (!root.layouts.includes(code)) root.setLayouts(root.layouts.concat([code])) }
    function removeLayout(code) { if (root.layouts.length > 1) root.setLayouts(root.layouts.filter(c => c !== code)) }
    function moveLayout(code, dir) {
        const l = root.layouts.slice(), i = l.indexOf(code), j = i + dir
        if (i < 0 || j < 0 || j >= l.length) return
        l[i] = l[j]; l[j] = code
        root.setLayouts(l)
    }
    readonly property string kbOptions: [root.caps, root.compose].filter(o => o).join(",")

    property Timer _applyTimer: Timer { interval: 150; onTriggered: root._apply() }
    function _apply() {
        Quickshell.execDetached(["hyprctl", "eval", "hl.config({input={"
            + 'kb_layout="' + root.layouts.join(",") + '"'
            + ',kb_options="' + root.kbOptions + '"'
            + ",repeat_rate=" + root.repeatRate
            + ",repeat_delay=" + root.repeatDelay
            + ",numlock_by_default=" + root.numlock
            + "}})"])
    }

    // Every xkb layout with its name ({code, name}), from the rules list
    property var catalog: []
    function layoutName(code) { return (root.catalog.find(l => l.code === code) || {}).name || code }
    function loadCatalog() { if (root.catalog.length === 0) _catalogProc.running = true }
    property Process _catalogProc: Process {
        command: ["awk", "/^! layout/{f=1;next} /^!/{f=0} f{c=$1; $1=\"\"; sub(/^ +/,\"\"); print c \"\\t\" $0}",
            "/usr/share/X11/xkb/rules/evdev.lst"]
        stdout: StdioCollector {
            onStreamFinished: root.catalog = text.split("\n").filter(l => l).map(l => {
                const [code, name] = l.split("\t")
                return { code: code, name: name }
            })
        }
    }

    // Keyboard backlight (a leds device named *kbd_backlight*), if any
    property string backlightDevice: ""
    property int backlightMax: 0
    property int backlight: 0
    function setBacklight(v) {
        root.backlight = v
        Quickshell.execDetached(["brightnessctl", "-d", root.backlightDevice, "set", String(v)])
    }
    function refreshBacklight() { _blProc.running = true }
    property Process _blProc: Process {
        command: ["sh", "-c", "for d in /sys/class/leds/*kbd_backlight*; do [ -e \"$d\" ] || continue; echo \"$(basename \"$d\") $(cat \"$d/brightness\") $(cat \"$d/max_brightness\")\"; break; done"]
        stdout: StdioCollector {
            onStreamFinished: {
                const p = text.trim().split(" ")
                if (p.length === 3) {
                    root.backlightDevice = p[0]
                    root.backlight = +p[1]
                    root.backlightMax = +p[2]
                }
            }
        }
    }

    property FileView _file: FileView {
        path: Quickshell.env("HOME") + "/.config/quickshell/keyboard.json"
        printErrors: false
        onAdapterUpdated: writeAdapter()
        adapter: JsonAdapter {
            id: _a
            property string layouts: "us,ua"
            property string caps: ""
            property string compose: ""
            property int repeatRate: 25
            property int repeatDelay: 600
            property bool numlock: false
        }
    }
}
