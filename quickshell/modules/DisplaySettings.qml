import QtQuick
import QtQuick.Window
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland

// Display Settings indicator and popup: a top-down layout diagram of every
// connected monitor (doubles as a picker -- click a box to select it, current
// bar's own screen selected by default; drag one to rearrange the monitors,
// see MonitorArrangement.qml) plus a Settings section for whichever
// monitor is selected: name/description, a resolution/refresh-rate combo-box
// pair, a brightness slider (DDC for a desktop monitor, the laptop panel's
// own backlight otherwise), a Variable refresh rate checkbox, and a "Use this
// display for HDR" checkbox. Structured like BluetoothIndicator.qml
// (self-contained pill + popup, no persisted-settings singleton) rather than
// HdrToggle/HdrSettings/HdrPopup's three-file split -- brightness/layout are
// live hardware state, re-read fresh each time the popup opens rather than
// owned by this config.
//
// VRR is applied live with the same hl.monitor() mechanism HdrSettings.qml
// uses for cm/bitdepth (hl.monitor({output=name, vrr=N}) via `hyprctl
// eval`; /usr/share/hypr/stubs/hl.meta.lua lists `vrr? integer|boolean` on
// the monitor spec), and -- like mode/scale -- also written into the
// deployed monitors.lua via save-monitor-config.py so it survives a
// Hyprland restart. The live state can't be read back: `hyprctl monitors
// -j`'s "vrr" field reports whether VRR is *currently engaged* (gated on a
// fullscreen surface demanding it when vrr=2), not the configured mode, and
// there's no per-monitor getoption. So the checkbox initializes from
// monitors.lua itself (`save-monitor-config.py --list-vrr`) on every open --
// that file is what the next Hyprland start will apply, and every toggle
// here keeps it in step with what was just applied live.
//
// "Use this display for HDR" is a thin wrapper around
// HdrSettings.toggleMonitor -- it only edits which monitors HDR would apply
// to next, it does NOT turn HDR on for this popup's monitor (see
// HdrSettings.qml's own header for why that's opt-in and global-switched
// rather than direct). The VRR/HDR checkboxes always occupy the same space
// regardless of state (greyed-out PageRow.available, never
// visible:false) so picking a different monitor above never resizes the
// popup depending on what that monitor happens to support.
Pill {
    id: root
    property string screenName: ""

    readonly property bool anyVrrOn: Object.keys(popup.vrrEnabled).some(k => popup.vrrEnabled[k])

    BarIcon {
        glyph: "󰹑"
        // Ink 544/1000em (fontTools glyf bbox) -- scaled to the shared bar
        // icon target.
        pixelSize: Theme.barIconInkHeight * 1000 / 544
        color: root.anyVrrOn ? Theme.accent : Theme.text
    }

    // --- Hover Management with Trigger Delay, Immediate Switch & Stay on Hover ---
    // QuickSettings.qml embeds a hidden instance of this as a submenu of its
    // own card: it sets a distinct popupId (so it never opens together with
    // a standalone instance on the same screen), anchors the popup to its
    // own pill, and names the popup the header's back arrow returns to.
    property string popupId: "display"
    property Item popupAnchor: root
    property string backPopupId: ""
    // false inside the Control Center, which closes only on a click outside.
    property bool closeOnLeave: true
    property real popupContentWidth: 300
    readonly property bool popupOpen: ShellState.activePopup === root.popupId && ShellState.activePopupScreen === root.screenName
    readonly property bool popupHovered: popup.popupHovered

    Timer {
        id: openDelayTimer
        interval: 250
        onTriggered: {
            if (root.hovered) {
                ShellState.activePopup = root.popupId
                ShellState.activePopupScreen = root.screenName
            }
        }
    }

    Timer {
        id: closeDelayTimer
        interval: 300
        onTriggered: {
            if (!root.hovered && !root.popupHovered) {
                if (ShellState.activePopup === root.popupId) {
                    ShellState.activePopup = ""
                }
            }
        }
    }

    function _updateHoverState() {
        if (root.hovered) {
            closeDelayTimer.stop()
            if (ShellState.activePopup !== "" && !root.popupOpen) {
                openDelayTimer.stop()
                ShellState.activePopup = root.popupId
                ShellState.activePopupScreen = root.screenName
            } else if (ShellState.activePopup === "" && !openDelayTimer.running) {
                openDelayTimer.start()
            }
        } else if (root.popupHovered) {
            closeDelayTimer.stop()
            openDelayTimer.stop()
        } else {
            openDelayTimer.stop()
            if (root.popupOpen && root.closeOnLeave && !closeDelayTimer.running) {
                closeDelayTimer.start()
            }
        }
    }

    onHoveredChanged: _updateHoverState()
    // An embedded (QuickSettings) instance opens by a click inside the card
    // with no pill of its own to hover, so arm the close check on open too.
    onPopupOpenChanged: _updateHoverState()
    onPopupHoveredChanged: _updateHoverState()

    // Set by Bar.qml: the bar's MorphPopup card (see MorphContent.qml).
    property Item popupHost: null
    readonly property Item _popupContent: MorphContent {
        id: popup
        parent: root.popupHost
        anchorItem: root.popupAnchor
        shown: root.popupOpen

        implicitWidth: bg.implicitWidth
        implicitHeight: bg.implicitHeight

        // `popupHoverHandler` alone only sees the mouse while it's over
        // `bg` -- a ModePicker's open dropdown is drawn over the card but
        // isn't inside `bg` (see ModePicker's own comment), so this popup
        // could otherwise think the pointer left and close itself out from
        // under the open dropdown.
        // Each ModePicker bumps this while its own box or dropdown is
        // hovered (a plain counter rather than an OR of named siblings,
        // since there are two of them and neither needs to know about the
        // other).
        property int extraHoverCount: 0
        readonly property bool popupHovered: popupHoverHandler.hovered || popup.extraHoverCount > 0

        // Popup content width -- every fixed-width row below shares this
        // rather than its own literal 240/300 so resizing the popup is a
        // one-line change.
        readonly property real contentWidth: root.popupContentWidth

        property var ddcMonitors: []
        // Mode/scale/position/VRR and the fresh `hyprctl monitors all`
        // list are DisplayConfig's (shared with Settings > Displays)
        readonly property var vrrEnabled: DisplayConfig.vrrEnabled
        readonly property var freshMonitors: DisplayConfig.monitors
        function monitorFor(name) { return DisplayConfig.monitorFor(name) }
        function vrrCapable(m) { return DisplayConfig.vrrCapable(m) }
        function applyMode(name, modeSpec) { DisplayConfig.applyMode(name, modeSpec) }
        function applyScale(name, scale) { DisplayConfig.applyScale(name, scale) }
        function applyPosition(name, x, y) { DisplayConfig.applyPosition(name, x, y) }
        function isVrrEnabled(name) { return DisplayConfig.isVrrEnabled(name) }
        function toggleVrr(name) { DisplayConfig.toggleVrr(name) }

        // Which monitor the Settings section below the layout diagram is
        // showing -- defaults to (and resets to, on every reopen, same as
        // the DDC re-read below) this bar's own screen, since that's the
        // monitor the user is actually looking at when they open this
        // popup. Clicking a different box in the layout re-targets it.
        property string selectedMonitor: root.screenName

        readonly property var selectedMonitors: {
            const m = popup.monitorFor(popup.selectedMonitor)
            return m ? [m] : []
        }

        // A monitor's own name (eDP-1, LVDS-1, DSI-1) is how keybindings.lua
        // already tells the laptop's built-in panel apart from a desktop
        // output (see its own comment there) -- reused here since the panel
        // has no DDC/CI bus of its own to list in ddc-brightness.py's output.
        function isLaptopPanel(name) {
            return /^(eDP|LVDS|DSI)/.test(name)
        }

        // EDID "make" strings are the legal entity name, not the brand --
        // confirmed live: DP-2 reports "Lenovo Group Limited", DP-3 reports
        // "Iiyama North America", neither of which is what you'd call the
        // monitor. Table covers what's actually connected to this machine;
        // the regex fallback strips the same kind of corporate-suffix noise
        // from anything not listed so a monitor swap doesn't need this table
        // updated to still look reasonable.
        readonly property var makeAliases: ({
            "Lenovo Group Limited": "Lenovo",
            "Iiyama North America": "Iiyama"
        })

        function friendlyMake(make) {
            if (!make) return ""
            if (popup.makeAliases[make]) return popup.makeAliases[make]
            const stripped = make.replace(
                /\s*\b(Group Limited|North America|Corporation|Co\.,? Ltd\.?|Inc\.?|Technology|Electronics|Company)\b\s*/gi, " ").trim()
            return stripped || make
        }

        // The panel's backlight is a single global sysfs interface, not
        // addressed by output name -- same path Backlight.qml/BacklightOSD.qml
        // already read/write, so this mirrors their FileView + brightnessctl
        // pattern rather than inventing a second way to touch it.
        readonly property bool hasBacklight: _blMax.text().length > 0
        // GameFocus.shownFraction: the user's level even while Game Focus
        // runs the screen lower (same for DDC in each row's percent).
        readonly property int backlightPercent: popup.hasBacklight && _blBrightness.text().length > 0
            ? Math.round(GameFocus.shownFraction("", Number(_blBrightness.text()) / Number(_blMax.text())) * 100) : 0

        FileView {
            id: _blBrightness
            path: "/sys/class/backlight/amdgpu_bl1/brightness"
            watchChanges: true
            printErrors: false
            onFileChanged: reload()
        }
        FileView {
            id: _blMax
            path: "/sys/class/backlight/amdgpu_bl1/max_brightness"
            printErrors: false
        }

        // name -> true|false|null, see hdr-capable.py's own header for what
        // each value means. Re-run fresh on every open, same reasoning as
        // ddcListProc -- and the same script HdrPopup.qml uses, just queried
        // independently here rather than sharing its popup-local state.
        property var hdrCapability: ({})

        Process {
            id: hdrCapableProc
            command: ["python3", Quickshell.env("HOME") + "/.config/quickshell/scripts/hdr-capable.py"]
            stdout: StdioCollector {
                onStreamFinished: {
                    try {
                        popup.hdrCapability = JSON.parse(text)
                    } catch (e) { /* leave the previous (or empty) map in place */ }
                }
            }
        }

        onShownChanged: if (shown) {
            DisplayConfig.refresh()
            ddcListProc.running = true
            hdrCapableProc.running = true
            TabletSettings.refresh()
            popup.selectedMonitor = root.screenName
        }

        Process {
            id: ddcListProc
            command: ["python3", Quickshell.env("HOME") + "/.config/quickshell/scripts/ddc-brightness.py", "list"]
            stdout: StdioCollector {
                onStreamFinished: {
                    try {
                        popup.ddcMonitors = JSON.parse(text)
                    } catch (e) { /* leave the previous (or empty) list in place */ }
                }
            }
        }

        function ddcFor(name) {
            for (const d of popup.ddcMonitors) {
                if (d.output === name) return d
            }
            return null
        }

        function setBrightness(bus, value) {
            Quickshell.execDetached(["python3", Quickshell.env("HOME") + "/.config/quickshell/scripts/ddc-brightness.py",
                "set", String(bus), String(value)])
        }

        Item {
            id: bg
            implicitWidth: column.implicitWidth + 2 * Theme.surfacePadding
            implicitHeight: column.implicitHeight + 2 * Theme.surfacePadding

            HoverHandler {
                id: popupHoverHandler
            }

            Column {
                id: column
                anchors.centerIn: parent
                spacing: Theme.sectionSpacing

                PageHeader {
                    width: popup.contentWidth
                    title: "Display"
                    showBack: root.backPopupId !== ""
                    onBack: ShellState.activePopup = root.backPopupId
                }

                Column {
                    width: popup.contentWidth
                    spacing: 6
                    Item {
                        width: popup.contentWidth
                        height: layoutLabel.implicitHeight
                        SectionLabel {
                            id: layoutLabel
                            text: "Arrangement"
                        }
                        Text {
                            visible: layoutBox.rects.filter(r => r.movable).length > 1
                            anchors.right: parent.right
                            anchors.baseline: layoutLabel.baseline
                            text: "Drag to rearrange"
                            color: Theme.textDim
                            font.family: Theme.uiFontFamily
                            font.pixelSize: Theme.fontSize - 3
                        }
                    }

                    // How the built-in panel and the externals are used
                    // (DisplayMode, SUPER+P)
                    Segmented {
                        visible: DisplayMode.available
                        width: popup.contentWidth
                        options: DisplayMode.modes.map(o => ({ value: o.value, label: o.short }))
                        current: DisplayMode.mode
                        onPicked: v => DisplayMode.set(v)
                    }
                }

                // The map (MonitorArrangement.qml, shared with Settings >
                // Displays) doubles as the picker for the Settings section
                // below -- clicking a box selects it.
                MonitorArrangement {
                    id: layoutBox
                    width: popup.contentWidth
                    // Same cap as Settings > Displays. Uncapped, monitors
                    // stacked vertically made the map ~420px tall and this
                    // page 937px, which sizes the whole Controls card (it
                    // keeps one size across its pages, ControlsCard.qml).
                    maxHeight: 220
                    screenName: root.screenName
                    selected: popup.selectedMonitor
                    hdrCapability: popup.hdrCapability
                    onPicked: name => popup.selectedMonitor = name
                }

                Column {
                    width: popup.contentWidth
                    spacing: 10

                    Repeater {
                        model: popup.selectedMonitors

                        delegate: Column {
                            id: row
                            required property var modelData
                            width: popup.contentWidth
                            spacing: Theme.sectionSpacing

                            readonly property bool isLaptopPanel: popup.isLaptopPanel(row.modelData.name)
                            readonly property var ddc: popup.ddcFor(row.modelData.name)
                            readonly property bool hasDdc: row.ddc !== null
                            readonly property bool hasBrightness: row.hasDdc || (row.isLaptopPanel && popup.hasBacklight)
                            readonly property bool vrrCapable: popup.vrrCapable(row.modelData)
                            readonly property var hdrCapable: popup.hdrCapability[row.modelData.name]

                            // DDC brightness wins if both somehow applied (never
                            // does in practice -- a laptop panel has no DDC bus)
                            // -- otherwise seeded from sysfs for the panel, or 0
                            // when there's no brightness control at all.
                            property int percent: row.hasDdc && row.ddc.max > 0
                                ? Math.round(GameFocus.shownFraction(row.modelData.name, row.ddc.brightness / row.ddc.max) * 100)
                                : (row.isLaptopPanel ? popup.backlightPercent : 0)

                            // "WxH@RRRHz" strings straight from hyprctl monitors
                            // -j's own availableModes.
                            readonly property var modes: row.modelData.availableModes || []

                            // Common-name label for a WxH ratio (e.g. 16:9,
                            // 16:10, 4:3) rather than a raw GCD-reduced
                            // fraction -- exact reduction turns near-standard
                            // oddities like 1366x768 into ugly fractions
                            // (683:384) that would never group with the
                            // 1920x1080s and 2560x1440s that are visually the
                            // same ratio. Float-tolerant match against the
                            // common ratios so those still group together;
                            // anything genuinely nonstandard falls back to
                            // its own reduced fraction rather than being
                            // mislabeled as one of the known ones.
                            function aspectLabel(w, h) {
                                const ratio = w / h
                                const known = [
                                    [16 / 9, "16:9"], [16 / 10, "16:10"], [4 / 3, "4:3"],
                                    [5 / 4, "5:4"], [21 / 9, "21:9"], [3 / 2, "3:2"], [1, "1:1"]
                                ]
                                for (const [r, label] of known) {
                                    if (Math.abs(ratio - r) < 0.02) return label
                                }
                                function gcd(a, b) { return b === 0 ? a : gcd(b, a % b) }
                                const g = gcd(w, h) || 1
                                return (w / g) + ":" + (h / g)
                            }

                            // Only resolutions matching the panel's native
                            // aspect ratio -- availableModes lists every mode
                            // the panel supports at every ratio (16:9, 5:4,
                            // 4:3, ...), which is a lot of noise for a bar
                            // popup, and there's no Hyprland/DRM control (or
                            // any other actually available here) that
                            // changes how a monitor's own hardware handles an
                            // off-ratio mode (stretch, letterbox, or refuse
                            // it) -- confirmed live picking one always just
                            // stretches regardless of anything toggleable
                            // from software, so there's no real use in
                            // offering them at all, only in filtering them
                            // out.
                            readonly property var resolutions: {
                                const seen = new Set()
                                const list = []
                                for (const m of row.modes) {
                                    const wh = m.split("@")[0]
                                    if (!seen.has(wh)) { seen.add(wh); list.push(wh) }
                                }
                                const nativeLabel = row.aspectLabel(row.modelData.width, row.modelData.height)
                                return list.filter(wh => {
                                    const [w, h] = wh.split("x").map(Number)
                                    return row.aspectLabel(w, h) === nativeLabel
                                })
                            }

                            // Highest rate first -- availableModes' own order
                            // puts the EDID-preferred mode first regardless of
                            // rate (confirmed live: the 165Hz Iiyama lists its
                            // 59.95Hz mode before 165.15Hz), which reads as
                            // random in a dropdown meant to be sorted by rate.
                            function ratesFor(res) {
                                return row.modes
                                    .filter(m => m.startsWith(res + "@"))
                                    .map(m => m.slice(res.length + 1).replace(/Hz$/, ""))
                                    .sort((a, b) => parseFloat(b) - parseFloat(a))
                            }

                            property string selectedRes: row.modelData.width + "x" + row.modelData.height
                            // Seeded to whichever listed rate is closest to the
                            // monitor's actual current refresh rate (exact
                            // float formatting can differ by a thousandth
                            // between what Hyprland reports live and what's in
                            // availableModes) -- pickResolution/pickRate below
                            // take over from here once the user touches either.
                            property string selectedRate: {
                                const cur = row.modelData.refreshRate || 0
                                const opts = row.ratesFor(row.selectedRes)
                                let best = opts[0] || ""
                                let bestDiff = Infinity
                                for (const r of opts) {
                                    const diff = Math.abs(parseFloat(r) - cur)
                                    if (diff < bestDiff) { bestDiff = diff; best = r }
                                }
                                return best
                            }

                            // Live one-off mode change via hl.monitor(), same
                            // mechanism/rationale as popup.toggleVrr and
                            // HdrSettings.apply -- this Lua-config build has no
                            // legacy `hyprctl keyword monitor`.
                            function pickResolution(res) {
                                const rate = row.ratesFor(res)[0] || ""
                                row.selectedRes = res
                                row.selectedRate = rate
                                popup.applyMode(row.modelData.name, res + "@" + rate)
                            }

                            function pickRate(rate) {
                                row.selectedRate = rate
                                popup.applyMode(row.modelData.name, row.selectedRes + "@" + rate)
                            }

                            // Displayed/picked as whole Hz (nobody cares that
                            // it's really 165.153) but hl.monitor() needs the
                            // precise value to actually match one of the
                            // panel's real modes -- this resolves a rounded
                            // label from the dropdown back to it.
                            function preciseRateFor(roundedLabel) {
                                const target = parseInt(roundedLabel)
                                const opts = row.ratesFor(row.selectedRes)
                                for (const r of opts) if (Math.round(parseFloat(r)) === target) return r
                                return opts[0] || ""
                            }

                            // Candidate stops -- there's no equivalent of
                            // availableModes for scale, monitors.lua just
                            // takes any float. This used to be cut down to
                            // just 1x: the bar's flag glyph (Language pill)
                            // drew the wrong size and drifted low at other
                            // scales under Noto Color Emoji. Since the emoji
                            // font is Twemoji (vector, fontconfig/conf.d/
                            // 55-sichos-twemoji.conf) it renders the same at
                            // 1, 1.25, 1.6 and 2x (checked offscreen with
                            // QT_SCALE_FACTOR, flag vs. Nerd Font icons).
                            // 1.5 only survives the clean-division filter
                            // below on 1080/1200-line panels, 1.6 on 1440.
                            readonly property var scaleCandidates: [1, 1.25, 1.5, 1.6, 2, 2.5, 3]

                            // Actually-offered stops for this monitor: capped
                            // by native resolution (even 2x is already too
                            // much on a 1920x1200 panel -- a ~960x600 logical
                            // desktop is too cramped to be worth it, so that
                            // tier caps at 1.6x instead, and 1440p at 2x: 2.5x
                            // leaves a 1024x576 desktop) and filtered to only
                            // those that divide this panel's real resolution
                            // into a clean integer logical size, the same
                            // property that makes 2.5 vs. 3 matter above,
                            // generalized to whatever's connected.
                            readonly property var scaleOptions: {
                                const w = row.modelData.width
                                const h = row.modelData.height
                                const maxScale = h <= 1200 ? 1.6 : (h <= 1440 ? 2 : 3)
                                return row.scaleCandidates.filter(s => {
                                    if (s > maxScale) return false
                                    const lw = w / s, lh = h / s
                                    return Math.abs(lw - Math.round(lw)) < 0.01
                                        && Math.abs(lh - Math.round(lh)) < 0.01
                                })
                            }

                            property real selectedScale: {
                                const cur = row.modelData.scale || 1
                                let best = row.scaleOptions[0]
                                let bestDiff = Infinity
                                for (const s of row.scaleOptions) {
                                    const diff = Math.abs(s - cur)
                                    if (diff < bestDiff) { bestDiff = diff; best = s }
                                }
                                return best
                            }

                            // popup.applyScale is its own hl.monitor() call
                            // (plus persisting to monitors.lua, see its own
                            // comment), same as VRR and HDR's cm/bitdepth --
                            // scale isn't part of the mode string
                            // pickResolution/pickRate apply, and confirmed by
                            // HdrSettings.apply's own comment that
                            // hl.monitor() only touches the fields given,
                            // leaving everything else (including the current
                            // mode) exactly as it was.
                            function pickScale(scale) {
                                row.selectedScale = scale
                                popup.applyScale(row.modelData.name, scale)
                            }

                            // The selected monitor, as the Control Center's
                            // tiles draw a thing: what it is, and how it runs.
                            PageRow {
                                clickable: false
                                glyph: row.isLaptopPanel ? "\u{f0322}" : "\u{f0e51}"
                                active: true
                                title: row.isLaptopPanel ? "Built-in Display"
                                    : (popup.friendlyMake(row.modelData.make) + " " + (row.modelData.model || "")).trim()
                                subtitle: row.modelData.name + " · "
                                    + row.modelData.width + "×" + row.modelData.height + " · "
                                    + Math.round(row.modelData.refreshRate || 0) + " Hz"
                                    + (row.modelData.name === root.screenName ? " · this screen" : "")
                            }

                            Column {
                                width: parent.width
                                spacing: 2

                                SectionLabel {
                                    text: "Resolution · " + row.aspectLabel(row.modelData.width, row.modelData.height)
                                }

                                // Side by side, 3:2 -- "2560x1440" needs more
                                // room than "165Hz" does. Split from contentWidth
                                // (wider when embedded in QuickSettings).
                                Row {
                                    width: parent.width
                                    spacing: 6

                                    ModePicker {
                                        boxWidth: Math.floor((popup.contentWidth - 6) * 3 / 5)
                                        current: row.selectedRes.replace("x", " × ")
                                        options: row.resolutions.map(r => r.replace("x", " × "))
                                        onPicked: (value) => row.pickResolution(value.replace(" × ", "x"))
                                    }

                                    ModePicker {
                                        boxWidth: Math.floor((popup.contentWidth - 6) * 2 / 5)
                                        current: Math.round(parseFloat(row.selectedRate)) + " Hz"
                                        options: row.ratesFor(row.selectedRes)
                                            .map(r => Math.round(parseFloat(r)) + " Hz")
                                        onPicked: (value) => row.pickRate(row.preciseRateFor(value))
                                    }
                                }
                            }

                            // Fixed, individually meaningful stops (not a
                            // continuous range), few enough to all show.
                            Column {
                                width: parent.width
                                spacing: 2

                                SectionLabel {
                                    text: "Scale"
                                }
                                Segmented {
                                    width: parent.width
                                    options: row.scaleOptions.map(s => ({ value: s, label: s + "×" }))
                                    current: row.selectedScale
                                    onPicked: (value) => row.pickScale(value)
                                }
                            }

                            // DDC for a desktop monitor, the laptop panel's
                            // own backlight otherwise (see popup.hasBacklight/
                            // backlightPercent above). The "none" line is as
                            // tall as the slider, so the card keeps its size
                            // between monitors.
                            Column {
                                width: parent.width
                                spacing: 2

                                SectionLabel {
                                    text: "Brightness"
                                }
                                SliderRow {
                                    visible: row.hasBrightness
                                    width: parent.width
                                    glyph: "\u{f00e0}" // nf-md-brightness_6
                                    hasMore: false
                                    value: row.percent / 100
                                    onMoved: (v) => {
                                        row.percent = Math.round(v * 100)
                                        commitTimer.restart()
                                    }
                                }
                                Text {
                                    visible: !row.hasBrightness
                                    height: Theme.controlHeight + 4
                                    verticalAlignment: Text.AlignVCenter
                                    text: "No brightness control"
                                    color: Theme.textDim
                                    font.family: Theme.uiFontFamily
                                    font.pixelSize: Theme.fontSize - 1
                                }
                            }

                            // Debounced same reasoning as ShellState's sunset
                            // kelvin commit -- each ddcutil setvcp/brightnessctl
                            // call is a slow-ish round-trip, so this waits for
                            // the drag to settle rather than firing one per pixel.
                            Timer {
                                id: commitTimer
                                interval: 200
                                onTriggered: {
                                    if (GameFocus.setUserBrightness(row.modelData.name, row.percent / 100)) return
                                    if (row.hasDdc) popup.setBrightness(row.ddc.bus, Math.round(row.percent / 100 * row.ddc.max))
                                    else if (row.isLaptopPanel) Quickshell.execDetached(["brightnessctl", "set", row.percent + "%"])
                                }
                            }

                            // Greyed (never hidden) when this monitor can't
                            // do it, so picking another monitor above never
                            // changes how many rows there are.
                            Column {
                                width: parent.width
                                spacing: 6

                                // The monitor's own color preset / contrast /
                                // white balance over DDC/CI, on its own page
                                // (DisplayColorPage.qml) -- only in the Control
                                // Center, which hosts that page. Greyed for a
                                // monitor without DDC (the laptop panel).
                                PageRow {
                                    visible: root.backPopupId !== ""
                                    glyph: "\u{f03d8}" // nf-md-palette
                                    title: "Color"
                                    subtitle: row.hasDdc ? "Preset, contrast, white balance"
                                        : row.isLaptopPanel ? "Not adjustable on the built-in display"
                                        : "Monitor doesn't answer over DDC/CI"
                                    available: row.hasDdc
                                    chevron: row.hasDdc
                                    function openColor() {
                                        MonitorColor.open(row.modelData.name, row.ddc.bus,
                                            (popup.friendlyMake(row.modelData.make) + " " + (row.modelData.model || "")).trim())
                                        ShellState.activePopup = "qs-display-color"
                                    }
                                    onClicked: if (row.hasDdc) openColor()
                                    onMore: if (row.hasDdc) openColor()
                                }

                                PageRow {
                                    glyph: "\u{f04c5}" // nf-md-speedometer
                                    title: "Variable refresh rate"
                                    subtitle: !row.vrrCapable ? "Not supported by this display"
                                        : popup.isVrrEnabled(row.modelData.name) ? "In fullscreen games and video" : "Off"
                                    available: row.vrrCapable
                                    active: popup.isVrrEnabled(row.modelData.name)
                                    onClicked: popup.toggleVrr(row.modelData.name)
                                    Switch {
                                        checked: popup.isVrrEnabled(row.modelData.name)
                                        onToggled: popup.toggleVrr(row.modelData.name)
                                    }
                                }

                                // Undefined (capability check hasn't returned
                                // yet) or null (EDID unreadable/no CTA-861
                                // block) both mean "can't tell", not
                                // "unsupported" -- treated as capable, same
                                // reasoning as HdrPopup.qml's own use of this
                                // script. Only a confirmed `false` greys it.
                                // This only picks which monitors HDR applies
                                // to; HDR itself is switched on its own page.
                                PageRow {
                                    glyph: "\u{f02f5}"
                                    glyphInkWidth: 28 * 0.8
                                    title: "Use for HDR"
                                    subtitle: row.hdrCapable === false ? "Not supported by this display"
                                        : !HdrSettings.isSelected(row.modelData.name) ? "Off"
                                        : HdrSettings.active ? "HDR is on" : "When HDR is turned on"
                                    available: row.hdrCapable !== false
                                    active: HdrSettings.isSelected(row.modelData.name)
                                    onClicked: HdrSettings.toggleMonitor(row.modelData.name)
                                    Switch {
                                        checked: HdrSettings.isSelected(row.modelData.name)
                                        onToggled: HdrSettings.toggleMonitor(row.modelData.name)
                                    }
                                }

                                // Only while a tablet is connected -- that
                                // doesn't depend on the picked monitor, so
                                // switching monitors still never resizes the
                                // page. Off = the pen spans every monitor.
                                PageRow {
                                    id: tabletRow
                                    readonly property bool here: TabletSettings.output === row.modelData.name
                                    visible: TabletSettings.tablets.length > 0
                                    glyph: "\u{f04f7}" // nf-md-tablet
                                    title: "Pen Tablet"
                                    subtitle: tabletRow.here ? "Draws on this display"
                                        : TabletSettings.output === "" ? "Spans all displays"
                                        : "On " + TabletSettings.friendly(TabletSettings.output)
                                    active: tabletRow.here
                                    // The rest (area, rotation, pressure) on its own page.
                                    chevron: root.backPopupId !== ""
                                    onMore: ShellState.activePopup = "qs-tablet"
                                    onClicked: TabletSettings.setOutput(tabletRow.here ? "" : row.modelData.name)
                                    Switch {
                                        checked: tabletRow.here
                                        onToggled: TabletSettings.setOutput(tabletRow.here ? "" : row.modelData.name)
                                    }
                                }
                            }
                        }
                    }

                    Text {
                        visible: popup.selectedMonitors.length === 0
                        text: "No monitors detected"
                        color: Theme.textDim
                        font.family: Theme.uiFontFamily
                        font.pixelSize: Theme.fontSize - 1
                    }
                }
            }
        }

        // Click-to-expand combo box, hand-rolled since there's no such widget
        // available here (same reasoning as every other custom control in
        // this popup). `current` is shown in the closed box; `options` is a
        // flat array of display strings, one of which should equal `current`
        // so it gets highlighted in the open list.
        //
        // The option list is drawn over the card itself (parented to `popup`,
        // high z), not inside this Item's own layout, so opening it never
        // resizes the popup or shoves its other rows around. It used to be a
        // second PopupWindow anchored to the bar (a popup nested under the
        // card's own never rendered), but that made it a sibling of the bar's
        // MorphPopup, whose surface stacked above it with an input region
        // covering the card -- so the pointer never reached the list
        // (confirmed live: its HoverHandler never reported hovered) and the
        // picker closed it ~200ms after leaving the box. The card clips, so a
        // list must fit inside it -- the pickers sit near the top of a tall
        // card, which leaves room for every resolution/rate list seen here.
        component ModePicker: Item {
            id: picker
            property string current: ""
            property var options: []
            property bool expanded: false
            property int boxWidth: 100
            signal picked(string value)

            width: picker.boxWidth
            height: box.height

            // Collapses the dropdown when the Display popup itself closes
            // (hover-out), so the arrow glyph doesn't stay stuck on "▲" for
            // next time this reopens.
            Connections {
                target: popup
                function onShownChanged() { if (!popup.shown) picker.expanded = false }
            }

            // True while the pointer is over this picker's own box or its
            // open dropdown (see listHover below).
            // Bumps popup.extraHoverCount so the Display popup doesn't close
            // out from under an open dropdown (point 1), and closes the
            // dropdown itself, debounced, once neither is hovered any more
            // (point 2) -- same debounce reasoning as root's own
            // open/closeDelayTimer: box and the dropdown are two separate
            // hit areas with a small gap between them, so closing
            // immediately on every hover flicker while crossing that gap
            // would make the dropdown impossible to actually use.
            readonly property bool selfHovered: boxHover.containsMouse || listHover.hovered
            onSelfHoveredChanged: {
                popup.extraHoverCount += picker.selfHovered ? 1 : -1
                if (picker.selfHovered) closeTimer.stop()
                else closeTimer.restart()
            }

            Timer {
                id: closeTimer
                interval: 200
                onTriggered: picker.expanded = false
            }

            // mapToItem isn't reactive, so the list is placed on each open.
            onExpandedChanged: if (picker.expanded) {
                const p = box.mapToItem(popup, 0, box.height + 2)
                listBg.x = p.x
                listBg.y = p.y
            }

            Rectangle {
                id: box
                width: picker.boxWidth
                height: Theme.controlHeight + 4
                radius: Theme.controlRadius
                // Fill only, like the page's other controls.
                color: picker.expanded ? Theme.selectedFill
                    : boxHover.containsMouse ? Theme.hoverFill : "transparent"
                border.color: Theme.controlBorder
                border.width: 1

                Text {
                    anchors.left: parent.left
                    anchors.leftMargin: 10
                    anchors.right: arrowBox.left
                    anchors.rightMargin: 6
                    anchors.verticalCenter: parent.verticalCenter
                    elide: Text.ElideRight
                    text: picker.current
                    color: Theme.text
                    font.family: Theme.uiFontFamily
                    font.pixelSize: Theme.fontSize - 1
                }

                Item {
                    id: arrowBox
                    anchors.right: parent.right
                    width: 26
                    height: parent.height

                    Text {
                        anchors.centerIn: parent
                        text: "\u{f078}" // nf-fa-chevron_down
                        rotation: picker.expanded ? 180 : 0
                        Behavior on rotation { NumberAnimation { duration: Theme.dur(120) } }
                        color: boxHover.containsMouse || picker.expanded ? Theme.text : Theme.textMuted
                        font.family: Theme.fontFamily
                        font.pixelSize: Theme.fontSize - 4
                    }
                }

                MouseArea {
                    id: boxHover
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: picker.expanded = !picker.expanded
                }
            }

            // Its own bordered panel (not bare rows loose on a transparent
            // window) so it actually reads as a dropdown rather than plain
            // text floating in space.
            Rectangle {
                id: listBg
                parent: popup
                z: 100
                visible: picker.expanded && popup.shown
                SurfaceAppear { target: listBg; shown: listBg.visible }
                implicitWidth: picker.boxWidth
                implicitHeight: optionsColumn.implicitHeight + 4
                radius: Theme.controlRadius
                // Solid even under glass: it covers the card's own rows.
                color: Theme.surfaceRaised
                border.width: 1
                border.color: Theme.surfaceBorder

                // Covers the whole card (padding included, not just the
                // option rows' own MouseAreas) so picker.selfHovered stays
                // true while the pointer is anywhere over the dropdown.
                HoverHandler {
                    id: listHover
                }
                // Keeps the rows underneath from reacting through the gaps
                // between options.
                MouseArea {
                    anchors.fill: parent
                    hoverEnabled: true
                }

                Column {
                    id: optionsColumn
                    x: 2
                    y: 2
                    width: parent.width - 4

                    Repeater {
                        model: picker.options

                        delegate: Rectangle {
                            id: optionRow
                            required property string modelData
                            readonly property bool isCurrent: optionRow.modelData === picker.current
                            width: optionsColumn.width
                            height: Theme.controlHeight
                            radius: Theme.controlRadius - 1
                            color: optionRow.isCurrent ? Theme.selectedFill
                                : optionHover.containsMouse ? Theme.hoverFill : "transparent"

                            Text {
                                anchors.centerIn: parent
                                width: optionRow.width - 8
                                elide: Text.ElideRight
                                font.bold: optionRow.isCurrent
                                leftPadding: 6
                                text: optionRow.modelData
                                color: optionRow.isCurrent ? Theme.text : Theme.textMuted
                                font.family: Theme.uiFontFamily
                                font.pixelSize: Theme.fontSize - 1
                            }
                            MouseArea {
                                id: optionHover
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    picker.expanded = false
                                    picker.picked(optionRow.modelData)
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
