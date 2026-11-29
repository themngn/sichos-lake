pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland

// Gaming Focus: while enabled and a game window has focus, every screen
// *except* the game's own is dimmed (IdleDimOverlay.qml renders it). Toggled
// from the bar's GameFocusToggle. A singleton rather than state on the
// overlay since one overlay exists per screen and they all need the same
// answer, same reasoning as ShellState.idleDimActive. The switch, the dim
// amount and "Use screen brightness" persist (game-focus.json).
QtObject {
    id: root

    property alias enabled: _adapter.enabled

    // Name of the monitor the focused game is on, or "" when no game has
    // focus (or the mode is off). Screens whose name differs get dimmed.
    property string gameMonitor: ""

    readonly property bool dimming: root.enabled && root.gameMonitor !== ""

    // Overlay opacity for the dimmed screens (0..1), set from the pill's
    // popup slider.
    readonly property real dimAmount: _adapter.dimAmount
    readonly property real minDim: 0.2
    readonly property real maxDim: 1.0

    function setDimAmount(v) {
        _adapter.dimAmount = Math.max(root.minDim, Math.min(root.maxDim, Math.round(v * 20) / 20))
    }

    // "Use screen brightness": dim partly through the other screens' own
    // brightness (laptop backlight, DDC/CI on externals) and partly through
    // the overlay. Brightness goes as far down as it can, the overlay covers
    // the rest (overlayFor), so the total matches the slider and looks the
    // same as overlay-only -- but the backlight really is lower. Screens
    // with neither keep the whole overlay. The work is in
    // scripts/game-focus-brightness.py (see its header).
    //
    // The user never sees the lowered value: while a screen is dimmed this
    // way, every brightness readout (bar pill, OSD, Control Center slider,
    // Display popup, Settings) shows its saved original through
    // shownFraction(), and their writes go through setUserBrightness() /
    // stepBacklight(), which move the original and keep the real value
    // scaled down. 40% stays 40% in the UI while the panel runs at 6%.
    property alias useBrightness: _adapter.useBrightness

    // output name -> "backlight" | DDC bus, from the script's `probe`.
    // Until the (seconds-long) probe lands, every screen uses the overlay.
    property var brightnessControls: ({})

    // The script's state: output -> {control, original, max, set} for every
    // screen it has dimmed right now. Streamed after each change.
    property var brightnessState: ({})

    // True while an apply (dim/restore) is writing: BacklightOSD ignores the
    // sysfs changes it causes, since the shown value doesn't move.
    readonly property bool brightnessApplying: root._runner.running && root._runnerKind === "apply"

    function usesBrightness(name) {
        return root.useBrightness && root.brightnessControls[name] !== undefined
    }

    // Overlay opacity for a dimmed screen: the whole dimAmount, or only the
    // share brightness couldn't take. Light left = light(set)/light(original),
    // with light(v) = floor + (1 - floor) * v/max: the backlight is close to
    // linear down to its 1% floor, but a DDC monitor's 0 is only its
    // backlight's minimum, still clearly lit -- treated as a quarter of full
    // light (by eye; monitors vary), else DP-1 at 0 came out readable with no
    // overlay at all at max dim.
    readonly property real ddcLightFloor: 0.25
    function overlayFor(name) {
        const e = root.brightnessState[name]
        if (root.dimAmount >= 1) return 1
        if (!root.usesBrightness(name)) return root.dimAmount
        // Not dimmed through brightness yet: no overlay in the meantime.
        // Fading the full overlay in and then back out once the backlight
        // had dropped blinked -- waiting the ~0.3-1s for the write and then
        // going straight to the final mix reads better. Only if brightness
        // never lands (DDC failed) does the full overlay come in, after
        // _brightnessGrace.
        if (!e || e.set === null) return root._brightnessGraceOver ? root.dimAmount : 0
        if (!(e.original > 0) || !(e.max > 0)) return root.dimAmount
        const f = e.control === "backlight" ? 0 : root.ddcLightFloor
        const light = v => f + (1 - f) * v / e.max
        const left = light(e.set) / light(e.original)
        if (!(left > 0)) return root.dimAmount
        return Math.max(0, Math.min(1, 1 - (1 - root.dimAmount) / left))
    }

    function _backlightName() {
        for (const n in root.brightnessState)
            if (root.brightnessState[n].control === "backlight") return n
        return ""
    }

    // What a brightness readout should show for `name` (0..1), given the
    // real value it read. `name` "" = the laptop backlight, for the
    // readouts that only know the sysfs node.
    function shownFraction(name, real) {
        const e = root.brightnessState[name === "" ? root._backlightName() : name]
        return e && e.max > 0 ? e.original / e.max : real
    }
    function isScaled(name) {
        return root.brightnessState[name === "" ? root._backlightName() : name] !== undefined
    }

    // A UI write of `v` (0..1). Returns false when the screen isn't dimmed
    // through brightness -- the caller then writes it the usual way.
    function setUserBrightness(name, v) {
        const n = name === "" ? root._backlightName() : name
        const e = root.brightnessState[n]
        if (!e) return false
        const next = Object.assign({}, root._pendingUser)
        next[n] = { control: e.control, fraction: Math.max(0, Math.min(1, v)) }
        root._pendingUser = next
        // Show it right away; the script's state line confirms it.
        const st = Object.assign({}, root.brightnessState)
        st[n] = Object.assign({}, e, { original: Math.round(next[n].fraction * e.max) })
        root.brightnessState = st
        root._kick()
        return true
    }

    // Brightness keys / the bar pill's wheel (IPC target "backlight"):
    // steps the original while dimmed, plain brightnessctl otherwise, and
    // every DDC monitor where there's no backlight at all.
    function stepBacklight(percent) {
        // No laptop backlight (a desktop): the DDC/CI monitors instead.
        // Their Game Focus scaling is handled inside Displays.setBrightness.
        if (!Displays.hasBacklight) {
            Displays.stepDdc(percent)
            return
        }
        const n = root._backlightName()
        if (n === "") {
            Quickshell.execDetached(["brightnessctl", "-n2", "set", Math.abs(percent) + "%" + (percent < 0 ? "-" : "+")])
            return
        }
        const prev = root._pendingUser[n]
        const next = Object.assign({}, root._pendingUser)
        next[n] = prev && prev.fraction !== undefined
            ? { control: "backlight", fraction: Math.max(0, Math.min(1, prev.fraction + percent / 100)) }
            : { control: "backlight", step: (prev ? prev.step : 0) + percent }
        root._pendingUser = next
        root._kick()
    }

    property IpcHandler _ipc: IpcHandler {
        target: "backlight"
        function step(percent: int): void { root.stepBacklight(percent) }
    }

    readonly property string _brightnessArgs: {
        if (!root.useBrightness || !root.dimming) return ""
        const out = []
        for (const name in root.brightnessControls)
            if (name !== root.gameMonitor) out.push(name + "=" + root.brightnessControls[name])
        return out.sort().join(" ")
    }
    on_BrightnessArgsChanged: {
        root._brightnessTimer.restart()
        root._brightnessGraceOver = false
        if (root._brightnessArgs !== "") root._brightnessGrace.restart()
    }
    property bool _brightnessGraceOver: false
    property Timer _brightnessGrace: Timer {
        interval: 3000
        onTriggered: root._brightnessGraceOver = true
    }
    onDimAmountChanged: if (root._brightnessArgs !== "") root._brightnessTimer.restart()
    onUseBrightnessChanged: if (root.useBrightness && root.enabled) root._probe.running = true

    property FileView _file: FileView {
        path: Quickshell.env("HOME") + "/.config/quickshell/game-focus.json"
        printErrors: false
        // A slider drag changes dimAmount on every mouse move -- debounce the
        // disk write rather than rewriting the file per pixel.
        onAdapterUpdated: root._saveTimer.restart()

        adapter: JsonAdapter {
            id: _adapter
            property real dimAmount: 0.85
            property bool enabled: false
            property bool useBrightness: false
        }
    }

    property Timer _saveTimer: Timer {
        interval: 300
        onTriggered: root._file.writeAdapter()
    }

    onEnabledChanged: {
        if (root.enabled) {
            root._recheck.restart()
            if (root.useBrightness) root._probe.running = true
        } else root.gameMonitor = ""
    }

    property Process _probe: Process {
        command: ["python3", Quickshell.env("HOME") + "/.config/quickshell/scripts/game-focus-brightness.py", "probe"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    root.brightnessControls = JSON.parse(text) || {}
                } catch (e) { /* keep the previous map */ }
            }
        }
    }

    // Alt-tabbing flips dimming on every focus change, and a DDC write is a
    // slow I2C round trip -- wait a moment so a quick glance at another
    // screen doesn't bounce its backlight, and send only the latest state.
    // The timer fires once on load too: an empty apply restores anything a
    // reload or crash left dimmed.
    property string _appliedArgs: "-"
    property real _appliedAmount: -1
    property Timer _brightnessTimer: Timer {
        interval: 250
        running: true
        onTriggered: root._kick()
    }

    // output -> {control, fraction} | {control, step}: user writes still to
    // send. Latest fraction wins; key steps add up.
    property var _pendingUser: ({})

    // One script run at a time -- they all rewrite the same state file.
    // User writes go first (they're what the user is watching), then the
    // apply if the wanted state moved; _kick runs again when each ends.
    property string _runnerKind: ""
    function _kick() {
        if (root._runner.running) return
        const script = Quickshell.env("HOME") + "/.config/quickshell/scripts/game-focus-brightness.py"
        const names = Object.keys(root._pendingUser)
        if (names.length > 0) {
            const n = names[0]
            const p = root._pendingUser[n]
            const next = Object.assign({}, root._pendingUser)
            delete next[n]
            root._pendingUser = next
            root._runnerKind = "user"
            root._runner.command = p.fraction !== undefined
                ? ["python3", script, "set-user", String(root.dimAmount), n + "=" + p.control, String(p.fraction)]
                : ["python3", script, "step", String(root.dimAmount), n + "=" + p.control, String(p.step)]
            root._runner.running = true
            return
        }
        if (root._brightnessTimer.running) return // still settling
        if (root._brightnessArgs === root._appliedArgs
                && (root._brightnessArgs === "" || root.dimAmount === root._appliedAmount)) return
        root._appliedArgs = root._brightnessArgs
        root._appliedAmount = root.dimAmount
        root._runnerKind = "apply"
        root._runner.command = ["python3", script, "apply", String(root.dimAmount)]
            .concat(root._brightnessArgs === "" ? [] : root._brightnessArgs.split(" "))
        root._runner.running = true
    }
    property Process _runner: Process {
        stdout: SplitParser {
            onRead: line => {
                try {
                    root.brightnessState = JSON.parse(line) || {}
                } catch (e) { /* keep the previous state */ }
            }
        }
        onExited: Qt.callLater(root._kick)
    }

    // Deciding "is this a game" needs /proc/<pid>/environ (see
    // game-focus.py's header), which QML can't read cleanly -- hence a
    // one-shot helper per relevant event instead of lastIpcObject alone.
    property Process _proc: Process {
        command: ["python3", Quickshell.env("HOME") + "/.config/quickshell/scripts/game-focus.py"]
        stdout: StdioCollector {
            onStreamFinished: {
                if (!root.enabled) return
                try {
                    root.gameMonitor = JSON.parse(text).monitor || ""
                } catch (e) {
                    root.gameMonitor = ""
                }
            }
        }
    }

    // Coalesces the burst of events a single focus change produces
    // (activewindow + activewindowv2 + focusedmon, etc.) into one helper run.
    property Timer _recheck: Timer {
        interval: 80
        onTriggered: {
            if (root._proc.running) root._recheck.restart()
            else root._proc.running = true
        }
    }

    // A plug/unplug comes as a burst of events, and ddcutil needs the new
    // monitor's DDC to be up -- probe once it settles.
    property Timer _reprobe: Timer {
        interval: 2000
        onTriggered: root._probe.running = true
    }

    property Connections _events: Connections {
        target: Hyprland
        function onRawEvent(event) {
            if (!root.enabled) return
            switch (event.name) {
            case "activewindowv2":
            case "movewindowv2":
            case "closewindow":
            case "focusedmon":
                root._recheck.restart()
                break
            case "monitoradded":
            case "monitorremoved":
                root._recheck.restart()
                if (root.useBrightness) root._reprobe.restart()
            }
        }
    }
}
