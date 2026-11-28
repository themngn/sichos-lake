pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland

// Monitor configuration -- mode, scale, rotation, position, VRR -- applied live with
// hl.monitor() and written into the deployed monitors.lua by
// save-monitor-config.py so it survives a restart. Shared by the Display
// popup (DisplaySettings.qml, also the Control Center's Display page) and
// Settings > Displays > Display Configuration; it used to live inside the
// popup.
//
// `monitors` is `hyprctl monitors all -j`, re-read on refresh() and on
// Hyprland's monitor events -- not Quickshell's Hyprland.monitors.values,
// which gets stale/duplicated after repeated hl.monitor({mirror=...})
// toggling (confirmed live: the layout diagram broke after enough
// mirror/extend cycles from SUPER+P, while `hyprctl monitors` itself kept
// reporting the real state). "all" so a mirrored monitor still shows up.
Singleton {
    id: root

    property var monitors: []
    property var vrrEnabled: ({}) // monitor name -> bool, from monitors.lua

    function refresh() {
        _monitorsProc.running = true
        _vrrListProc.running = true
    }

    function monitorFor(name) {
        for (const m of root.monitors) if (m.name === name) return m
        return null
    }

    // A monitor's logical footprint (layout px) at a given scale --
    // width/height are unrotated pixels.
    function logicalSize(m, scale) {
        const rotated = (m.transform === 1 || m.transform === 3
            || m.transform === 5 || m.transform === 7)
        const w = rotated ? m.height : m.width, h = rotated ? m.width : m.height
        return { w: Math.round(w / scale), h: Math.round(h / scale) }
    }

    // Whether a monitor is worth offering VRR for at all. Neither hyprctl
    // nor wlr-randr expose real VRR *capability* here (checked live) -- only
    // whether adaptive sync is engaged -- and EDID has no standard VRR block,
    // so this uses a real-world proxy: a monitor that does adaptive sync
    // almost always lists more than one refresh rate at its native
    // resolution (the 165Hz Iiyama lists 4 at 2560x1440, the 60Hz Lenovo 1).
    function vrrCapable(m) {
        const modes = (m && m.availableModes) || []
        const prefix = m.width + "x" + m.height + "@"
        return modes.filter(s => s.startsWith(prefix)).length > 1
    }

    // modeSpec is "WxH@RR" (no "Hz" -- monitors.lua's own mode= format,
    // and what hl.monitor() expects). hl.monitor() only applies live, so
    // each change is also written into monitors.lua.
    function applyMode(name, modeSpec) {
        Quickshell.execDetached(["hyprctl", "eval",
            'hl.monitor({output="' + name + '",mode="' + modeSpec + '"})'])
        root.saveMonitorConfig(name, modeSpec, null)
        _refreshTimer.restart()
    }

    // A new scale or rotation changes the monitor's logical size, but
    // Hyprland leaves every other monitor where it was: DP-1 at 1.25x is
    // 2048px wide, so DP-2 at x=2560 would sit behind a 512px gap the cursor
    // can't cross (and growing it would overlap). So every live monitor that
    // starts at or past this one's old right/bottom edge moves by the size
    // difference, keeping the arrangement touching. One hyprctl eval for all
    // of it: separate detached calls could reach Hyprland in any order, and a
    // neighbour moved before the change lands overlaps for a moment and gets
    // shoved by Hyprland itself.
    function applyScale(name, scale) { root._applyFootprint(name, scale, null) }
    // transform: 0 normal, 1 90°, 2 180°, 3 270° (counter-clockwise, as
    // Hyprland/wl_output count them; 4-7 are the flipped ones)
    function applyTransform(name, transform) { root._applyFootprint(name, null, transform) }
    function _applyFootprint(name, scale, transform) {
        const m = root.monitorFor(name)
        const curScale = m && m.scale > 0 ? m.scale : 1
        const newScale = scale === null ? curScale : scale
        const newTransform = transform === null ? (m ? m.transform : 0) : transform
        let lua = 'hl.monitor({output="' + name + '"'
            + (scale !== null ? ',scale=' + scale : '')
            + (transform !== null ? ',transform=' + transform : '') + '})'
        const moved = []
        if (m) {
            const before = root.logicalSize(m, curScale)
            const after = root.logicalSize(Object.assign({}, m, { transform: newTransform }), newScale)
            const dw = after.w - before.w, dh = after.h - before.h
            const right = m.x + before.w, bottom = m.y + before.h
            for (const o of root.monitors) {
                if (o.name === name || o.disabled || (o.mirrorOf && o.mirrorOf !== "none")) continue
                // Only ones actually beside/below it: the laptop panel
                // under DP-1 mustn't move up when DP-2 shrinks.
                const os = root.logicalSize(o, o.scale > 0 ? o.scale : 1)
                const sideBySide = o.y < bottom && o.y + os.h > m.y
                const stacked = o.x < right && o.x + os.w > m.x
                const x = sideBySide && o.x >= right ? o.x + dw : o.x
                const y = stacked && o.y >= bottom ? o.y + dh : o.y
                if (x === o.x && y === o.y) continue
                moved.push({ name: o.name, x: x, y: y })
                lua += ' hl.monitor({output="' + o.name + '",position="' + x + "x" + y + '"})'
            }
        }
        root.monitors = root.monitors.map(o => {
            if (o.name === name) return Object.assign({}, o, { scale: newScale, transform: newTransform })
            const mv = moved.find(v => v.name === o.name)
            return mv ? Object.assign({}, o, { x: mv.x, y: mv.y }) : o
        })
        Quickshell.execDetached(["hyprctl", "eval", lua])
        if (scale !== null) {
            ShellState.rescaled(name)
            root.saveMonitorConfig(name, null, String(scale))
        }
        if (transform !== null)
            Quickshell.execDetached(["python3", Quickshell.env("HOME") + "/.config/quickshell/scripts/save-monitor-config.py",
                name, "--transform", String(transform)])
        for (const mv of moved) root.saveMonitorConfig(mv.name, null, null, mv.x + "x" + mv.y)
        _refreshTimer.restart()
    }

    // A dragged monitor's new spot (layout px). Shown right away by
    // patching `monitors`, then re-read from Hyprland once it has applied
    // it. Sichlink's headless SICHLINK-1 only moves live -- the save script
    // gives any other output without a block of its own one, but not
    // virtual ones (see its header).
    function applyPosition(name, x, y) {
        root.monitors = root.monitors.map(m => m.name === name ? Object.assign({}, m, { x: x, y: y }) : m)
        Quickshell.execDetached(["hyprctl", "eval",
            'hl.monitor({output="' + name + '",position="' + x + "x" + y + '"})'])
        root.saveMonitorConfig(name, null, null, x + "x" + y)
        _refreshTimer.restart()
    }

    function saveMonitorConfig(name, modeSpec, scale, position) {
        const args = ["python3", Quickshell.env("HOME") + "/.config/quickshell/scripts/save-monitor-config.py", name]
        if (modeSpec) args.push("--mode", modeSpec)
        if (scale) args.push("--scale", scale)
        if (position) args.push("--position", position)
        Quickshell.execDetached(args)
    }

    function isVrrEnabled(name) { return !!root.vrrEnabled[name] }
    function toggleVrr(name) {
        const next = Object.assign({}, root.vrrEnabled)
        next[name] = !next[name]
        root.vrrEnabled = next
        // vrr=2 (fullscreen-only), not 1 (always): with always-on VRR an
        // idle desktop only redraws on damage, so the iiyama GB2770QSU
        // (DP-3) sat at its 40Hz FreeSync floor and visibly flickered.
        Quickshell.execDetached(["hyprctl", "eval",
            'hl.monitor({output="' + name + '",vrr=' + (next[name] ? 2 : 0) + '})'])
        Quickshell.execDetached(["python3", Quickshell.env("HOME") + "/.config/quickshell/scripts/save-monitor-config.py",
            name, "--vrr", next[name] ? "2" : "0"])
    }

    property Process _monitorsProc: Process {
        command: ["hyprctl", "monitors", "all", "-j"]
        stdout: StdioCollector {
            onStreamFinished: {
                try { root.monitors = JSON.parse(text) } catch (e) { /* keep the last list */ }
            }
        }
    }
    // Any non-zero vrr counts as on (1 = always, 2 = fullscreen-only,
    // 3 = fullscreen games/video) -- a hand-edited monitors.lua may use any.
    property Process _vrrListProc: Process {
        command: ["python3", Quickshell.env("HOME") + "/.config/quickshell/scripts/save-monitor-config.py", "--list-vrr"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const configured = JSON.parse(text)
                    const next = {}
                    for (const name in configured) next[name] = configured[name] > 0
                    root.vrrEnabled = next
                } catch (e) { /* keep the last map */ }
            }
        }
    }
    property Timer _refreshTimer: Timer {
        interval: 400
        onTriggered: root._monitorsProc.running = true
    }
    // A monitor plugged in or out, the lid turning the panel off or on, a
    // reload: one hyprctl each, and they're rare
    property Connections _events: Connections {
        target: Hyprland
        function onRawEvent(event) {
            if (/^(monitoradded|monitorremoved|configreloaded)/.test(event.name))
                root._refreshTimer.restart()
        }
    }
    // Keep-or-revert for Settings > Displays: a resolution, rate, scale or
    // rotation change goes back after 10 s unless kept -- held here, not in the page,
    // so leaving the page or closing Settings doesn't strand it unconfirmed.
    // {name, mode, scale, transform, label}: what to go back to
    property var pending: null
    property int countdown: 0
    function remember(m, label) {
        if (root.pending) return // the first change's state is what to go back to
        root.pending = {
            name: m.name,
            mode: m.width + "x" + m.height + "@" + (m.refreshRate || 60).toFixed(2),
            scale: m.scale || 1,
            transform: m.transform || 0,
            label: label
        }
        root.countdown = 10
        _revertTick.restart()
    }
    function keep() { root.pending = null; _revertTick.stop() }
    function revert() {
        const p = root.pending
        root.keep()
        if (!p) return
        const m = root.monitorFor(p.name)
        if (m && (m.transform || 0) !== p.transform) root.applyTransform(p.name, p.transform)
        if (m && Math.abs((m.scale || 1) - p.scale) > 0.001) root.applyScale(p.name, p.scale)
        if (m && m.width + "x" + m.height + "@" + (m.refreshRate || 60).toFixed(2) !== p.mode) root.applyMode(p.name, p.mode)
    }
    property Timer _revertTick: Timer {
        interval: 1000
        repeat: true
        onTriggered: {
            root.countdown--
            if (root.countdown <= 0) root.revert()
        }
    }
    Component.onCompleted: root.refresh()
}
