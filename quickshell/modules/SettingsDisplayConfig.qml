import QtQuick
import Quickshell
import Quickshell.Hyprland

// Settings > Displays > Display Configuration, laid out the way other
// desktops do it: the arrangement map on top (MonitorArrangement, shared
// with the Display popup -- click a monitor to pick it, drag to move it),
// then the picked monitor's settings -- brightness (Displays: backlight or
// DDC), resolution, refresh rate, scale, orientation as dropdowns
// (SettingsChoiceRow), VRR -- applied live and saved into monitors.lua by
// DisplayConfig. A resolution, rate, scale or orientation change asks to be
// kept: unanswered for 10 seconds, it goes back (a mode the monitor can't
// show leaves nothing on screen to click).
Column {
    id: cfg
    spacing: Theme.sectionSpacing + 6

    Component.onCompleted: DisplayConfig.refresh()

    // Monitors that have settings of their own: not off, not mirroring
    // another, not sichlink's virtual phone screen
    readonly property var configurable: DisplayConfig.monitors.filter(m => !m.disabled
        && !(m.mirrorOf && m.mirrorOf !== "none") && !/^SICHLINK/.test(m.name))
    // The picked monitor: the one with the focus to begin with
    property string selected: ""
    readonly property var m: cfg.configurable.find(x => x.name === cfg.selected)
        ?? cfg.configurable.find(x => x.name === Hyprland.focusedMonitor?.name)
        ?? cfg.configurable[0] ?? null
    readonly property var info: cfg.m ? Displays.monitors.find(d => d.name === cfg.m.name) ?? null : null
    readonly property var hdrCapability: {
        const out = {}
        for (const d of Displays.monitors) out[d.name] = d.hdrCapable === true
        return out
    }

    function friendly(m) {
        if (Displays.isLaptopPanel(m.name)) return "Built-in Display"
        return (Displays.friendlyMake(m.make) + " " + (m.model || "")).trim() || m.name
    }
    function aspectLabel(w, h) {
        const ratio = w / h
        const known = [[16 / 9, "16:9"], [16 / 10, "16:10"], [4 / 3, "4:3"], [5 / 4, "5:4"],
            [21 / 9, "21:9"], [32 / 9, "32:9"], [3 / 2, "3:2"], [1, "1:1"]]
        for (const [r, label] of known) if (Math.abs(ratio - r) < 0.02) return label
        const gcd = (a, b) => b === 0 ? a : gcd(b, a % b)
        const g = gcd(w, h) || 1
        return (w / g) + ":" + (h / g)
    }

    // ── The picked monitor's modes ──
    readonly property var modes: cfg.m ? (cfg.m.availableModes || []) : []
    readonly property string res: cfg.m ? cfg.m.width + "x" + cfg.m.height : ""
    // The panel's own mode: Hyprland lists the preferred mode first
    readonly property string nativeRes: cfg.modes.length ? cfg.modes[0].split("@")[0] : cfg.res
    // Every resolution, largest first
    readonly property var resolutions: {
        const seen = new Set(), list = []
        for (const s of cfg.modes) {
            const wh = s.split("@")[0]
            if (!seen.has(wh)) { seen.add(wh); list.push(wh) }
        }
        if (cfg.res && !seen.has(cfg.res)) list.push(cfg.res)
        return list.sort((a, b) => {
            const [aw, ah] = a.split("x").map(Number), [bw, bh] = b.split("x").map(Number)
            return bw * bh - aw * ah || bw - aw
        })
    }
    function ratesFor(res) {
        return cfg.modes.filter(s => s.startsWith(res + "@"))
            .map(s => s.slice(res.length + 1).replace(/Hz$/, ""))
            .sort((a, b) => parseFloat(b) - parseFloat(a))
    }
    // One option per whole Hz (modes list 59.94 and 60.00 apart)
    function wholeRates(res) {
        const seen = new Set(), out = []
        for (const r of cfg.ratesFor(res)) {
            const k = Math.round(parseFloat(r))
            if (!seen.has(k)) { seen.add(k); out.push(r) }
        }
        return out
    }
    readonly property var rates: cfg.res ? cfg.wholeRates(cfg.res) : []
    function nearest(list, v) {
        let best = list[0], d = Infinity
        for (const x of list) if (Math.abs(parseFloat(x) - v) < d) { d = Math.abs(parseFloat(x) - v); best = x }
        return best
    }
    readonly property var scales: {
        if (!cfg.m) return []
        const w = cfg.m.width, h = cfg.m.height
        const maxScale = h <= 1200 ? 1.6 : (h <= 1440 ? 2 : 3)
        // Only scales that give whole logical pixels -- Hyprland rejects
        // (and replaces) the others
        const list = [1, 1.25, 1.5, 1.6, 2, 2.5, 3].filter(s => s <= maxScale
            && Math.abs(w / s - Math.round(w / s)) < 0.01 && Math.abs(h / s - Math.round(h / s)) < 0.01)
        const cur = cfg.m.scale || 1
        if (!list.some(s => Math.abs(s - cur) < 0.001)) list.push(cur)
        return list.sort((a, b) => a - b)
    }


    // ── Keep / revert (DisplayConfig holds it) ──
    Rectangle {
        visible: !!DisplayConfig.pending
        width: parent.width
        height: 56
        radius: Theme.controlRadius
        color: Theme.settingsTint(Theme.selectedFill)
        Text {
            anchors.left: parent.left
            anchors.leftMargin: 14
            anchors.right: keepRow.left
            anchors.rightMargin: 8
            anchors.verticalCenter: parent.verticalCenter
            wrapMode: Text.WordWrap
            text: "Keep the new " + (DisplayConfig.pending?.label ?? "setting") + "? Going back in " + DisplayConfig.countdown + " s"
            color: Theme.text
            font.family: Theme.uiFontFamily
            font.pixelSize: Theme.fontSize
            font.bold: true
        }
        Row {
            id: keepRow
            anchors.right: parent.right
            anchors.rightMargin: 10
            anchors.verticalCenter: parent.verticalCenter
            spacing: 8
            SettingsButton { label: "Go back"; onClicked: DisplayConfig.revert() }
            SettingsButton {
                label: "Keep"
                accent: true
                onClicked: DisplayConfig.keep()
            }
        }
    }

    // ── Arrangement ──
    Column {
        width: cfg.width
        spacing: 6
        SectionLabel { text: "Arrangement" }
        Rectangle {
            width: parent.width
            height: arrangement.height + 32
            radius: Theme.controlRadius
            color: Theme.settingsFill
            MonitorArrangement {
                id: arrangement
                x: 16
                y: 16
                width: parent.width - 32
                maxHeight: 220
                selected: cfg.m ? cfg.m.name : ""
                hdrCapability: cfg.hdrCapability
                onPicked: name => cfg.selected = name
            }
        }
        SettingsCaption {
            text: (arrangement.rects.filter(r => r.movable).length > 1 ? "Click a display to change its settings below, drag it to move it. " : "")
                + (DisplayMode.available ? "" : "SUPER+P picks how several displays are used.")
            visible: text !== ""
        }
    }

    // ── Multiple displays ──
    SettingsCard {
        visible: DisplayMode.available
        glyph: "\u{f0379}"
        title: "Multiple displays"
        subtitle: DisplayMode.describe(DisplayMode.mode) + " · SUPER+P"
        SettingsSegmented {
            width: parent.width
            options: DisplayMode.modes
            current: DisplayMode.mode
            onPicked: v => DisplayMode.set(v)
        }
    }

    // ── The picked monitor ──
    Column {
        visible: !!cfg.m
        width: cfg.width
        spacing: 6

        SectionLabel { text: "Display" }
        SettingsRow {
            clickable: false
            active: true
            glyph: cfg.m && Displays.isLaptopPanel(cfg.m.name) ? "\u{f0322}" : "\u{f0379}"
            title: cfg.m ? cfg.friendly(cfg.m) : ""
            subtitle: !cfg.m ? "" : cfg.m.name
                + (!Displays.isLaptopPanel(cfg.m.name) && cfg.m.make ? " · " + Displays.friendlyMake(cfg.m.make) : "")
                + (cfg.m.name === Hyprland.focusedMonitor?.name ? " · has the focus" : "")
        }
        // One card whether or not the monitor takes brightness commands,
        // so picking another monitor doesn't move the rows below
        SettingsSlider {
            readonly property bool can: !!cfg.info && cfg.info.brightnessKind !== ""
            visible: !!cfg.info && (can || !cfg.info.laptop)
            available: can
            note: can ? "" : "This monitor doesn't take brightness commands (DDC/CI) -- use its own buttons"
            title: "Brightness"
            glyph: "\u{f00df}" // nf-md-brightness_6
            value: can ? cfg.info.brightness : 0
            valueText: can ? Math.round(cfg.info.brightness * 100) + "%" : "—"
            onMoved: v => Displays.setBrightness(cfg.m.name, v)
        }
    }

    Column {
        visible: !!cfg.m
        width: cfg.width
        spacing: 6
        SectionLabel { text: "Screen" }
        SettingsChoiceRow {
            glyph: "\u{f0a24}" // nf-md-aspect_ratio
            title: "Resolution"
            options: cfg.resolutions.map(r => {
                const [w, h] = r.split("x").map(Number)
                return { value: r, label: w + " × " + h + "  (" + cfg.aspectLabel(w, h) + ")",
                    note: r === cfg.nativeRes ? "Recommended" : "" }
            })
            current: cfg.res
            onPicked: v => {
                // Keep the refresh rate if the new resolution has it
                const rates = cfg.ratesFor(v)
                const rate = rates.length ? cfg.nearest(rates, cfg.m.refreshRate || 60) : "60"
                DisplayConfig.remember(cfg.m, "resolution")
                DisplayConfig.applyMode(cfg.m.name, v + "@" + rate)
            }
        }
        SettingsChoiceRow {
            glyph: "\u{f04c5}"
            title: "Refresh rate"
            options: cfg.rates.map(r => ({ value: r, label: Math.round(parseFloat(r)) + " Hz",
                note: r === cfg.rates[0] && cfg.rates.length > 1 ? "Smoothest" : "" }))
            current: cfg.rates.length ? cfg.nearest(cfg.rates, cfg.m ? cfg.m.refreshRate || 0 : 0) : ""
            onPicked: v => {
                DisplayConfig.remember(cfg.m, "refresh rate")
                DisplayConfig.applyMode(cfg.m.name, cfg.res + "@" + v)
            }
        }
        SettingsChoiceRow {
            glyph: "\u{f0255}" // nf-md-format_size
            title: "Scale"
            subtitle: "Size of text, apps and the bar"
            options: cfg.scales.map(s => ({ value: s, label: Math.round(s * 100) + "%",
                note: s === 1 ? "Sharpest" : "" }))
            current: cfg.m ? cfg.nearest(cfg.scales, cfg.m.scale || 1) : ""
            onPicked: v => {
                DisplayConfig.remember(cfg.m, "scale")
                DisplayConfig.applyScale(cfg.m.name, v)
            }
        }
        SettingsChoiceRow {
            glyph: "\u{f0467}" // nf-md-rotate_right
            title: "Orientation"
            // Hyprland's transform turns the picture counter-clockwise:
            // 1 = 90°, which stands a monitor turned clockwise upright
            options: [
                { value: 0, label: "Landscape" },
                { value: 1, label: "Portrait" },
                { value: 2, label: "Landscape (flipped)" },
                { value: 3, label: "Portrait (flipped)" }
            ]
            current: cfg.m ? cfg.m.transform || 0 : 0
            onPicked: v => {
                DisplayConfig.remember(cfg.m, "orientation")
                DisplayConfig.applyTransform(cfg.m.name, v)
            }
        }
        SettingsRow {
            readonly property bool capable: !!cfg.m && DisplayConfig.vrrCapable(cfg.m)
            clickable: false
            available: capable
            glyph: "\u{f04c5}"
            active: !!cfg.m && DisplayConfig.isVrrEnabled(cfg.m.name)
            title: "Variable refresh rate"
            subtitle: !capable ? "Not supported by this display"
                : DisplayConfig.isVrrEnabled(cfg.m.name) ? "In fullscreen games and video" : "Off"
            Switch {
                checked: !!cfg.m && DisplayConfig.isVrrEnabled(cfg.m.name)
                onToggled: DisplayConfig.toggleVrr(cfg.m.name)
            }
        }
        SettingsCaption {
            text: "Changes are saved to monitors.lua."
        }
    }
}
