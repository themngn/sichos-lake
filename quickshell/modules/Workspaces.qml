import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io

Pill {
    id: root
    horizontalPadding: 0
    // This bar's monitor. Every bar lists the whole pool (ids are global:
    // SUPER+N reaches any of them), so what's per-bar is only the emphasis:
    // workspaces shown or parked on *other* monitors are dimmed, and the one
    // showing on this monitor is underlined (accent while it has focus).
    property string screenName: ""
    readonly property bool monitorFocused: !!Hyprland.focusedMonitor && Hyprland.focusedMonitor.name === root.screenName

    // Cosmetic-only placeholder pills for the dynamic workspace pool
    // (hypr/workspaces.lua, workspaces.md) so pool workspace ids are
    // always visible even before anything's been put on them, without
    // Hyprland's own workspace_rule persistent=true -- that actively
    // broke the pool (see the comment in workspaces.lua where that block
    // used to be) because it made Hyprland force-reassign persistent
    // workspaces onto whichever monitor has focus on every monitor
    // connect. This file is written by workspaces.lua and is otherwise
    // unused -- Lua stays the sole source of truth for anything that
    // actually dispatches or binds.
    FileView {
        id: poolSizeFile
        path: Quickshell.env("HOME") + "/.local/state/sichos/pool-size"
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
    }
    readonly property int poolSize: {
        const n = parseInt(poolSizeFile.text())
        return Number.isFinite(n) && n > 0 ? n : 6
    }

    // Bumped on every window lifecycle event so the `windows` list below
    // (which the icon Repeater's identity depends on) always re-evaluates
    // promptly, since a brand-new toplevel's `workspace` property doesn't
    // reliably emit its own change notification the instant Hyprland
    // assigns it.
    property int windowEpoch: 0

    // For a genuinely new window, Quickshell's own `lastIpcObject.class`
    // can stay permanently empty for that toplevel object — not just
    // briefly unset, but never populated for the rest of its lifetime
    // (reproduced with Firefox's IPC-forked --new-window). The openwindow
    // IPC event itself carries the class directly in its payload though
    // ("<address>,<workspace>,<class>,<title>"), so that's cached here and
    // used ahead of the (possibly-broken) lastIpcObject as the source of
    // truth for the icon.
    //
    // This cache alone isn't enough: it's plain QML state, so a quickshell
    // hot-reload wipes it, while the Hyprland toplevel objects (a C++
    // singleton) survive the reload with their lastIpcObject still empty --
    // every window opened since quickshell started then resolved to class ""
    // and its icon vanished until restart. Hence the refreshToplevels() on
    // load (repopulates lastIpcObject for everything already open, XWayland
    // included) and the wayland.appId fallback in classForToplevel().
    property var addressClassMap: ({})

    Component.onCompleted: Hyprland.refreshToplevels()

    function normalizedAddress(addr) {
        return addr ? addr.toLowerCase().replace(/^0x/, "") : ""
    }

    Connections {
        target: Hyprland
        function onRawEvent(event) {
            if (event.name === "openwindow") {
                const parts = event.data.split(",")
                if (parts.length >= 3) {
                    const map = Object.assign({}, root.addressClassMap)
                    map[root.normalizedAddress(parts[0])] = parts[2]
                    root.addressClassMap = map
                    // Poll a new kitty window now instead of on the next
                    // 1s tick, so one launched straight into a CLI (e.g.
                    // `kitty claude`) gets its real icon promptly.
                    if (parts[2].toLowerCase() === "kitty" && !kittyCliProc.running) kittyCliProc.running = true
                }
            }
            if (event.name === "openwindow" || event.name === "closewindow"
                || event.name === "movewindow" || event.name === "movewindowv2") {
                root.windowEpoch++
            }
        }
    }

    function classForToplevel(t) {
        const cached = root.addressClassMap[root.normalizedAddress(t.address)]
        if (cached) return cached
        // wayland.appId is the same string Hyprland reports as the class
        // for native Wayland clients, and is live (no IPC refresh needed);
        // it's null for XWayland windows.
        return (t.lastIpcObject && t.lastIpcObject.class) || (t.wayland && t.wayland.appId) || ""
    }

    // Nerd Font glyphs for kitty windows whose foreground process is a known
    // CLI agent, keyed by kitty-cli-icons.py's icon-key output. Real brand
    // glyphs (Codicons' cod-claude/cod-openai, confirmed present in
    // JetBrainsMono Nerd Font's cmap via fontTools) rather than AiModelUsage's
    // generic md-robot/md-robot_excited placeholders, which render as an
    // unrecognizable blob at 12px. No Google/Antigravity-branded glyph exists
    // in this font, so agy falls back to the plain Google "G" (dev-google).
    //
    // `size` is each glyph pre-scaled (targeting ~12px ink height, same as
    // the 12x12 app-icon Image box below) to its own measured glyph ink
    // ratio (fontTools glyf yMax-yMin / unitsPerEm: ~0.6 for claude/chatgpt,
    // 0.614 for agy, 0.72 for nvim) -- Nerd Font glyphs don't share a
    // consistent ink-to-em ratio, so one flat pixelSize renders them at
    // visibly different sizes (same technique as Theme.barIconInkHeight /
    // BarIcon.qml elsewhere in this bar). `color` is each tool's own brand
    // color rather than Theme.text, since the whole point is to tell these
    // apart from each other (and from a plain shell) at a glance.
    // "shell" (Devicons nf-dev-terminal, U+E795, ink ratio ~0.515 via
    // fontTools) replaces the raster kitty-icon-theme lookup for a
    // confirmed-idle kitty window (kitty-cli-icons.py's "" key), so a
    // plain shell gets a crisp glyph instead of whatever fuzzy
    // 12px-scaled kitty cat icon the system theme provides.
    readonly property var cliIcons: ({
        "claude": { glyph: "", size: 18, color: "#D97757" },
        "agy": { glyph: "", size: 17, color: "#4285F4" },
        "chatgpt": { glyph: "", size: 18, color: "#10A37F" },
        "nvim": { glyph: "", size: 15, color: "#57A143" },
        "shell": { glyph: "", size: 21, color: Theme.accent },
    })

    // kitty window address (normalizedAddress) -> icon key, refreshed
    // periodically by polling each open kitty window's own remote-control
    // socket for its foreground process (see kitty-cli-icons.py's header
    // comment for why the window title isn't used instead).
    property var kittyCliMap: ({})

    function cliIconForToplevel(t) {
        const cls = root.classForToplevel(t)
        if (!cls || cls.toLowerCase() !== "kitty") return null
        // Keyed by address, not lastIpcObject.pid: that's empty for a window
        // opened after quickshell started (see kitty-cli-icons.py).
        const key = root.kittyCliMap[root.normalizedAddress(t.address)]
        // undefined means the window hasn't been polled successfully yet
        // (brand-new window, its socket not up yet). Shown as a shell too
        // rather than the raster kitty icon: a new kitty window is a shell
        // until something's launched in it, and falling back to the raster
        // icon made every new terminal flash the kitty cat for up to a poll
        // interval before turning into the terminal glyph. "" means a
        // confirmed-idle plain shell.
        return root.cliIcons[key || "shell"] || null
    }

    Process {
        id: kittyCliProc
        command: ["python3", Quickshell.env("HOME") + "/.config/quickshell/scripts/kitty-cli-icons.py"]
        stdout: StdioCollector {
            onStreamFinished: {
                // Merge, don't replace: kitty-cli-icons.py omits a window
                // whose query failed this tick (socket briefly not ready,
                // timeout) rather than reporting it idle, specifically so a
                // transient failure doesn't flicker that window's icon back
                // to the generic kitty one for a tick before the next poll
                // recovers it.
                try {
                    const parsed = JSON.parse(text)
                    const merged = Object.assign({}, root.kittyCliMap)
                    for (const addr in parsed) merged[addr] = parsed[addr]
                    root.kittyCliMap = merged
                } catch (e) {
                    // Keep the previous map on a parse failure.
                }
            }
        }
    }

    Timer {
        interval: 1000
        running: true
        repeat: true
        triggeredOnStart: true
        // Guard against pile-up: each tick spawns `kitty @ ls` per open
        // kitty window, so if that ever takes longer than the 1s interval
        // (many windows, a stuck kitty socket) this skips the tick instead
        // of stacking overlapping Process runs.
        onTriggered: if (!kittyCliProc.running) kittyCliProc.running = true
    }

    // Windows on workspace `id`, re-read on every window event (see
    // windowEpoch). Shared with WorkspaceMapPopup, which shows the same icons.
    function windowsOn(id) {
        const epoch = root.windowEpoch
        return Hyprland.toplevels.values.filter(t => t.workspace && t.workspace.id === id)
    }

    // Special workspaces sort after normal ones, id-ascending within each group
    readonly property var sortedWorkspaces: {
        const list = Hyprland.workspaces.values.slice()
        const liveIds = new Set(list.map(w => w.id))
        // Placeholder pills for pool ids Hyprland hasn't materialized (an
        // empty/unsummoned pool workspace doesn't exist as a live object --
        // see workspaces.lua). Plain JS objects, not real HyprlandWorkspace
        // instances, so they have no .activate() -- the click handler below
        // falls back to Hyprland.dispatch() for those.
        for (let i = 1; i <= root.poolSize; i++) {
            if (!liveIds.has(i))
                list.push({ id: i, name: String(i), focused: false, urgent: false, placeholder: true })
        }
        list.sort((a, b) => {
            const aSpecial = a.name.startsWith("special:")
            const bSpecial = b.name.startsWith("special:")
            if (aSpecial !== bSpecial) return aSpecial ? 1 : -1
            return a.id - b.id
        })
        return list
    }

    // Right-click menu: move/swap a workspace across monitors. Shows nothing
    // (stays closed) for a workspace where no such option is possible.
    WorkspaceMenu {
        id: workspaceMenu
        poolSize: root.poolSize
    }

    Row {
        spacing: 2

        Repeater {
            model: root.sortedWorkspaces

            delegate: Item {
                id: wsItem
                required property var modelData

                readonly property var windows: root.windowsOn(modelData.id)
                // `active` = the workspace its monitor is showing. A hidden
                // one with windows stays pinned to its monitor (workspaces.lua's
                // "Background Workflow"); a hidden empty one is free pool, on no
                // monitor in effect. Special workspaces float over a monitor
                // and keep their old look.
                readonly property bool special: modelData.name.startsWith("special:")
                readonly property bool shownNow: !modelData.placeholder && !special && modelData.active === true
                readonly property string monitorName: (!modelData.placeholder && !special && modelData.monitor) ? modelData.monitor.name : ""
                readonly property bool onOtherMonitor: monitorName !== "" && monitorName !== root.screenName
                    && (shownNow || windows.length > 0)
                readonly property bool shownHere: shownNow && monitorName === root.screenName
                // Other monitors' workspaces and empty ones (free pool, or shown
                // empty elsewhere) share one dim look, so only what's on this
                // monitor and has windows -- or is showing here -- stands out.
                readonly property bool dimmed: onOtherMonitor || (!special && !shownHere && windows.length === 0)

                width: content.implicitWidth + 12
                height: Theme.barHeight

                Row {
                    id: content
                    anchors.centerIn: parent
                    spacing: 4
                    // Hover brings a dimmed one back up, so what's being
                    // pointed at is always readable.
                    opacity: wsItem.dimmed && !wsMouse.containsMouse ? 0.25 : 1
                    Behavior on opacity { NumberAnimation { duration: 120 } }

                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        // An empty workspace is just its number (no colon:
                        // nothing follows it). Dimmed ones all take one colour,
                        // so their dimness matches whatever their state.
                        readonly property bool empty: wsItem.windows.length === 0
                        text: (modelData.name.startsWith("special:") ? modelData.name.substring(8) : modelData.name)
                            + (empty ? "" : ":")
                        font.family: Theme.fontFamily
                        font.pixelSize: Theme.fontSize
                        color: wsItem.shownHere || modelData.focused ? Theme.text
                             : modelData.urgent ? Theme.urgent
                             : wsMouse.containsMouse ? Theme.text
                             : wsItem.dimmed ? Theme.textMuted
                             : empty ? Theme.textDim : Theme.textMuted
                    }

                    Row {
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 2
                        visible: wsItem.windows.length > 0

                        Repeater {
                            model: wsItem.windows

                            delegate: Item {
                                id: appIcon
                                required property var modelData
                                readonly property var cliIcon: root.cliIconForToplevel(modelData)
                                readonly property string resolved: DesktopIcons.iconPathForClass(root.classForToplevel(modelData))

                                width: 12
                                height: 12

                                Text {
                                    anchors.centerIn: parent
                                    visible: appIcon.cliIcon !== null
                                    text: appIcon.cliIcon ? appIcon.cliIcon.glyph : ""
                                    font.family: Theme.fontFamily
                                    font.pixelSize: appIcon.cliIcon ? appIcon.cliIcon.size : 12
                                    color: appIcon.cliIcon ? appIcon.cliIcon.color : Theme.text
                                }

                                Image {
                                    visible: appIcon.cliIcon === null && appIcon.resolved.length > 0
                                    source: appIcon.cliIcon === null ? appIcon.resolved : ""
                                    width: 12
                                    height: 12
                                    sourceSize: Qt.size(12, 12)
                                    fillMode: Image.PreserveAspectFit
                                }
                            }
                        }
                    }
                }

                // "Showing now" mark: under this monitor's own workspace
                // (accent while this monitor has focus, muted otherwise) and,
                // fainter, under what the other monitors are showing.
                Rectangle {
                    visible: wsItem.shownNow && wsItem.monitorName !== ""
                    anchors.horizontalCenter: parent.horizontalCenter
                    anchors.bottom: parent.bottom
                    anchors.bottomMargin: 1
                    width: content.implicitWidth
                    height: 2
                    radius: 1
                    color: !wsItem.shownHere ? Theme.track
                         : root.monitorFocused ? Theme.accent : Theme.textMuted
                }

                // What's on it, one window title per line (the icons alone
                // don't tell two browser windows apart).
                BarTooltip {
                    id: wsTip
                    target: wsItem
                    hovered: wsMouse.containsMouse
                    text: wsItem.windows.length === 0 ? "Empty"
                        : wsItem.windows.map(t => {
                            // The Wayland toplevel's title: HyprlandToplevel's
                            // own lagged behind (two Firefox windows both
                            // read "Mozilla Firefox" while hyprctl had the
                            // page title for one).
                            const title = (t.wayland && t.wayland.title) || t.title || ""
                            return title.length > 60 ? title.slice(0, 59) + "…" : title
                        }).filter(t => t).join("\n")
                }

                MouseArea {
                    id: wsMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    acceptedButtons: Qt.LeftButton | Qt.RightButton
                    onClicked: mouse => {
                        wsTip.hide()
                        if (mouse.button === Qt.RightButton) {
                            // Fresh model names for the menu's monitor labels.
                            Hyprland.refreshMonitors()
                            // Close any hover popup first (one popup at a time).
                            ShellState.activePopup = ""
                            workspaceMenu.anchorItem = wsItem
                            workspaceMenu.workspace = modelData
                            return
                        }
                        modelData.placeholder ? Hyprland.dispatch("workspace " + modelData.id) : modelData.activate()
                    }
                }
            }
        }
    }
}
