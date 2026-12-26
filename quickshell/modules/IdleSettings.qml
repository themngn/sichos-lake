pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

// The idle timers: lock, the software dim before it, screen off -- the
// listeners in hypridle.conf, which is where they live (update.sh's
// patch_like_deployed carries them over on updates). Shared by the toggle
// row's Stay Awake popup, the Control Center's page (both IdlePopup.qml)
// and Settings > Power > Lock & Idle, so all three show and write the same
// values. Changes save themselves a moment after the last step and restart
// hypridle, which reads its config only at startup.
Singleton {
    id: root

    property bool lockNever: false
    property int lockTotal: 5      // minutes
    property bool dimNever: false
    property int dimSeconds: 15    // lead time before the lock, not an absolute idle time
    property bool offNever: false
    property int offTotal: 10      // minutes

    // -1 = never
    function setLock(m) { root.lockNever = m < 0; if (m >= 0) root.lockTotal = m; _save.restart() }
    function setDim(s) { root.dimNever = s < 0; if (s >= 0) root.dimSeconds = s; _save.restart() }
    function setOff(m) { root.offNever = m < 0; if (m >= 0) root.offTotal = m; _save.restart() }

    // The steps a duration row walks through, minutes (or seconds for
    // dim), with whatever is configured now slotted in if it isn't one --
    // a hand-edited hypridle.conf keeps its exact value until stepped.
    readonly property var minuteSteps: [1, 2, 3, 5, 10, 15, 20, 30, 45, 60, 90, 120, 180]
    readonly property var secondSteps: [5, 10, 15, 20, 30, 45]
    function stepsWith(list, cur) {
        return list.includes(cur) ? list : list.concat([cur]).sort((x, y) => x - y)
    }
    function minutesText(m) {
        if (m < 60) return m + " min"
        const h = Math.floor(m / 60), r = m % 60
        return h + " h" + (r ? " " + r + " min" : "")
    }

    property FileView _conf: FileView {
        path: Quickshell.env("HOME") + "/.config/hypr/hypridle.conf"
        printErrors: false
        watchChanges: true
        onFileChanged: reload()
        onLoaded: root._load()
    }

    function _load() {
        const text = _conf.text()
        const dimMatch = /listener\s*\{\s*timeout\s*=\s*(\d+)\s*\n\s*on-timeout\s*=\s*quickshell ipc call idledim/.exec(text)
        const lockMatch = /listener\s*\{\s*timeout\s*=\s*(\d+)\s*\n\s*on-timeout\s*=\s*pidof hyprlock/.exec(text)
        const offMatch = /listener\s*\{\s*timeout\s*=\s*(\d+)\s*\n\s*on-timeout\s*=\s*hyprctl eval[^\n]*[dD]pms/.exec(text)
        root.lockNever = !lockMatch
        if (lockMatch) root.lockTotal = Math.floor(+lockMatch[1] / 60)
        root.offNever = !offMatch
        if (offMatch) root.offTotal = Math.floor(+offMatch[1] / 60)
        root.dimNever = !dimMatch
        if (dimMatch && lockMatch) root.dimSeconds = Math.max(0, +lockMatch[1] - +dimMatch[1])
    }

    readonly property int lockedOffSeconds: 30
    // hypr/screen_sleep.lua: dpms, or black where standby doesn't hold
    function _dpms(action) {
        return "hyprctl eval 'SichosDpms." + action + "()'"
    }
    // pgrep, not pidof: _load() finds the lock timer by "pidof hyprlock"
    function _lockedOff(seconds, ignoreInhibit) {
        return "listener {\n    timeout = " + seconds
            + (ignoreInhibit ? "\n    ignore_inhibit = true" : "")
            + "\n    on-timeout = pgrep -x hyprlock >/dev/null && " + root._dpms("off")
            + "\n    on-resume = " + root._dpms("on") + "\n}\n"
    }

    // Each save restarts hypridle, so not one per click
    property Timer _save: Timer { interval: 700; onTriggered: root._write() }
    function _write() {
        let listeners = ""
        if (!root.lockNever) {
            const lockSec = root.lockTotal * 60
            if (!root.dimNever) {
                // Software dim (IdleDimOverlay.qml), not brightnessctl -- a
                // backlight write only ever dims the laptop panel, leaving
                // external/DDC-less monitors undimmed. See
                // IdleDimOverlay.qml's header for the full rationale.
                listeners += "listener {\n    timeout = " + Math.max(0, lockSec - root.dimSeconds)
                    + "\n    on-timeout = quickshell ipc call idledim dim\n    on-resume = quickshell ipc call idledim undim\n}\n\n"
            }
            listeners += "listener {\n    timeout = " + lockSec
                + "\n    on-timeout = pidof hyprlock || hyprlock\n}\n\n"
        }
        if (!root.offNever) {
            listeners += "listener {\n    timeout = " + root.offTotal * 60
                + "\n    on-timeout = " + root._dpms("off")
                + "\n    on-resume = " + root._dpms("on") + "\n}\n\n"
        }
        // Screens off 30s into the lock screen, whatever the timers above
        // say -- why it takes two listeners: hypridle.conf's comment.
        listeners += root._lockedOff(root.lockedOffSeconds, true)
        if (!root.lockNever)
            listeners += "\n" + root._lockedOff(root.lockTotal * 60 + root.lockedOffSeconds, false)
        const text = _conf.text()
        _conf.setText(/listener\s*\{/.test(text)
            ? text.replace(/listener\s*\{[\s\S]*/, listeners)
            : text.replace(/\s*$/, "\n") + listeners)
        // hypridle reads its config only at startup
        Quickshell.execDetached(["systemctl", "--user", "restart", "hypridle.service"])
    }
}
