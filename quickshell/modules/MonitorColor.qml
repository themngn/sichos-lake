pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

// Picture settings of one external monitor over DDC/CI -- color preset,
// contrast and the red/green/blue gains -- for the Control Center's
// Display color page (DisplayColorPage.qml, "qs-display-color", opened from
// the Display page's Color row for the monitor picked there). The values
// live in the monitor itself (its OSD shows the same ones), so nothing is
// saved here: every open re-reads them (scripts/ddc-brightness.py color).
Singleton {
    id: root

    property string output: ""
    property int bus: -1
    property string title: ""
    // ddc-brightness.py color's JSON; null until the first read lands.
    property var state: null
    readonly property bool loading: readProc.running && root.state === null
    readonly property bool hasGains: !!root.state && root.state.red !== null && root.state.green !== null && root.state.blue !== null
    readonly property bool custom: !!root.state && root.state.user !== null && root.state.preset === root.state.user

    function open(output, bus, title) {
        if (output !== root.output) root.state = null
        root.output = output
        root.bus = bus
        root.title = title
        root.refresh()
    }
    function refresh() {
        if (root.bus < 0) return
        readProc.command = ["python3", Quickshell.env("HOME") + "/.config/quickshell/scripts/ddc-brightness.py",
            "color", String(root.bus)]
        readProc.running = false
        readProc.running = true
    }

    // Short names for the preset Segmented: "6500 K" -> "6500K", "User 1" ->
    // "Custom" (the one preset the gains apply to).
    function presetLabel(p) {
        if (root.state && p.value === root.state.user) return "Custom"
        return p.label.replace(" K", "K")
    }

    // The fraction 0..1 of a [cur, max] pair, and the raw value for one.
    function frac(pair) { return pair && pair[1] > 0 ? pair[0] / pair[1] : 0 }

    function setPreset(value) {
        root._patch("preset", value)
        root._queue("14", value)
        root._rereadAfter = true
    }
    function setContrast(f) { root._setPair("contrast", "12", f) }
    // Dragging a gain while another preset is on moves to the custom
    // preset first -- the gains don't do anything in the others.
    function setGain(channel, f) {
        if (root.state && root.state.user !== null && root.state.preset !== root.state.user) {
            root._patch("preset", root.state.user)
            root._queue("14", root.state.user)
        }
        root._setPair(channel, ({ red: "16", green: "18", blue: "1A" })[channel], f)
    }

    function _setPair(key, code, f) {
        const pair = root.state ? root.state[key] : null
        if (!pair) return
        const v = Math.round(Math.max(0, Math.min(1, f)) * pair[1])
        root._patch(key, [v, pair[1]])
        root._queue(code, v)
    }
    // Shown right away; the monitor gets it a moment later (below).
    function _patch(key, value) {
        const s = Object.assign({}, root.state)
        s[key] = value
        root.state = s
    }

    // Each setvcp is a slow-ish I2C round-trip, so a drag is collapsed into
    // one call every ~150ms with the latest value per feature. A preset
    // switch goes first, before the gains that depend on it.
    property var _pending: ({})
    property bool _rereadAfter: false
    function _queue(code, value) {
        const p = Object.assign({}, root._pending)
        p[code] = value
        root._pending = p
        flushTimer.restart()
    }
    Timer {
        id: flushTimer
        interval: 150
        onTriggered: {
            if (writeProc.running) { flushTimer.restart(); return }
            const p = root._pending
            const codes = Object.keys(p).sort((a, b) => (a === "14" ? -1 : b === "14" ? 1 : 0))
            if (!codes.length || root.bus < 0) return
            const args = []
            for (const c of codes) args.push(c, String(p[c]))
            root._pending = ({})
            writeProc.command = ["python3", Quickshell.env("HOME") + "/.config/quickshell/scripts/ddc-brightness.py",
                "vcp", String(root.bus)].concat(args)
            writeProc.running = true
        }
    }
    Process {
        id: writeProc
        onExited: {
            // A preset brings its own contrast/gains: read them back.
            if (root._rereadAfter && Object.keys(root._pending).length === 0) {
                root._rereadAfter = false
                root.refresh()
            }
        }
    }
    Process {
        id: readProc
        stdout: StdioCollector {
            onStreamFinished: {
                // A write still queued would be undone by this older read.
                if (Object.keys(root._pending).length > 0 || writeProc.running) return
                try { root.state = JSON.parse(text) } catch (e) { /* keep the last one */ }
            }
        }
    }
}
