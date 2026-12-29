import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Widgets
import Quickshell.Hyprland
import Quickshell.Networking
import Quickshell.Bluetooth
import Quickshell.Services.Pipewire
import Quickshell.Services.Mpris
// Qualified: UPower's own PowerProfile enum would otherwise shadow this
// directory's PowerProfile.qml widget.
import Quickshell.Services.UPower as UP

// Control Center: one bar pill (network + battery icons) standing in for the
// Network, Bluetooth, Volume, Backlight, Power Profile, Battery, Display and
// Phone Mirror widgets, with a hover card holding all of them plus the
// toggle row's switches (Night Light, Silence, Mic, Stay Awake, Game Focus,
// HDR, Opaque -- the row next to the clock stays too; both drive the same
// ShellState/HdrSettings/GameFocus state), the media list and sliders.
//
// The bar icons are the standalone widgets themselves, `interactive: false`
// so their own MouseAreas (tooltips, clicks) stay out of the way and this
// pill's MouseArea gets all input -- no second copy of their icon/ink-size
// logic. Every page renders into popupHost, which Bar.qml sets to the Controls
// card's slot (ControlsCard.qml), so pages cross-fade inside that fixed card:
// Bluetooth and Display are hidden instances of BluetoothIndicator/
// DisplaySettings with their own popupIds (their header's back arrow
// returns here); Sound (output/input devices, mic level) is this file's own
// second page, `qs-audio`.
Pill {
    id: root
    property string screenName: ""
    // Set by Bar.qml: the bar's MorphPopup card (see MorphContent.qml).
    property Item popupHost: null
    // MorphPopup.overlay (Bar.qml): where the footer tooltips are drawn.
    property Item popupOverlay: null
    // The tallest a card may get (the screen below the bar): the Now playing
    // card grows up to this, then scrolls.
    property real maxCardHeight: 100000
    // The Now playing card ("hub-media"): the media list's own card in this
    // host (the bar's MorphPopup slot), hanging from mediaAnchor (Bar.qml's
    // NowPlayingButton, right of the workspaces).
    property Item mediaHost: null
    property Item mediaAnchor: null
    readonly property bool mediaOpen: ShellState.activePopup === "hub-media" && ShellState.activePopupScreen === root.screenName

    readonly property real cardWidth: 360

    readonly property var sink: Pipewire.defaultAudioSink
    readonly property var source: Pipewire.defaultAudioSource
    readonly property var adapter: Bluetooth.defaultAdapter
    readonly property var battery: UP.UPower.displayDevice

    readonly property var audioNodes: Pipewire.nodes.values.filter(n => n.audio && !n.isStream)
    readonly property var sinks: root.audioNodes.filter(n => n.isSink)
    readonly property var sources: root.audioNodes.filter(n => !n.isSink)

    PwObjectTracker {
        objects: [root.sink, root.source].filter(n => !!n)
    }

    // Every MPRIS player with something loaded, playing ones first (then
    // Spotify, NowPlayingState's) -- one card each; the list scrolls.
    // playerctld (playerctl's daemon) is itself an MPRIS player mirroring
    // whichever one is active, so it showed every track twice.
    readonly property var players: Mpris.players.values
        .filter(p => (p.isPlaying || !!p.trackTitle) && !NowPlayingState.isProxy(p))
        .sort((a, b) => {
            // The last one to start playing (NowPlayingState.lastActive) leads
            // -- but a paused source only while nothing plays: once anything
            // is playing the large card is a playing one. Then playing ones.
            const anyPlaying = Mpris.players.values.some(p => p.isPlaying && !NowPlayingState.isProxy(p))
            const lastP = NowPlayingState.lastActive
            const last = lastP && (lastP.isPlaying || !anyPlaying) ? lastP : null
            if ((a === last) !== (b === last)) return a === last ? -1 : 1
            if (a.isPlaying !== b.isPlaying) return a.isPlaying ? -1 : 1
            return (b === NowPlayingState.spotify) - (a === NowPlayingState.spotify)
        })
    // Apps playing with no player to go with them (a game, a call), after the
    // players. Names, not AudioInfo's group objects: those are rebuilt on every
    // stream change, and the Repeater would rebuild a card under a fader's drag.
    readonly property var streamOnlyNames: AudioInfo.outputStreams
        .filter(a => !root.players.some(p => { const g = AudioInfo.appForPlayer(p); return g && g.name === a.name }))
        .map(a => a.name)
    // Only ever a local file:// cover: a remote https art URL loaded by an
    // Image in every bar's card is the crash NowPlayingState.artPath exists
    // to avoid. Spotify's gets downloaded there; browsers already hand out
    // file:// URLs, and Telegram embeds its cover as a data: URL (no
    // network reply either; NowPlayingState.localArt turns it into a file);
    // anything else shows the music glyph instead.
    function artFor(p) {
        if (!p) return ""
        if (p === NowPlayingState.spotify) return NowPlayingState.artPath
        const u = p.trackArtUrl || ""
        if (u.startsWith("data:image/")) return NowPlayingState.localArt(u)
        return u.startsWith("file://") ? u : ""
    }

    // --- Bar icons: network and battery; everything else lives in the card ---
    NetworkIndicator { id: net; interactive: false; horizontalPadding: 0 }
    // Not a bar icon -- just the Bluetooth submenu (and connected-device
    // state for the card's tile).
    BluetoothIndicator {
        id: bt
        visible: false
        screenName: root.screenName
        popupHost: root.popupHost
        popupId: "qs-bluetooth"
        closeOnLeave: false
        // Same width as this card, so the submenu doesn't shrink under the cursor.
        popupWidth: root.cardWidth + 2 * Theme.surfacePadding
        popupAnchor: root
        backPopupId: root.popupId
    }
    // Hidden: no bar icon, kept for the pill's scroll-to-change-volume and
    // the card slider's glyph.
    Volume { id: vol; visible: false }
    Battery { interactive: false; horizontalPadding: 0 }
    DisplaySettings {
        id: disp
        visible: false
        screenName: root.screenName
        popupHost: root.popupHost
        popupId: "qs-display"
        closeOnLeave: false
        popupContentWidth: root.cardWidth
        popupAnchor: root
        backPopupId: root.popupId
    }
    // For the Controls card's system strip (its update cell; the tile is gone).
    readonly property var updater: upd
    // System Update's state (the system strip's update cell) and its "qs-update" page (same embedding as
    // Bluetooth/Display above). Its own pending-update poll runs here too.
    SystemUpdate {
        id: upd
        visible: false
        screenName: root.screenName
        popupHost: root.popupHost
        popupId: "qs-update"
        popupWidth: root.cardWidth + 2 * Theme.surfacePadding
        closeOnLeave: false
        popupAnchor: root
        backPopupId: root.popupId
    }

    onClicked: (mouse) => {
        if (mouse.button === Qt.RightButton) {
            if (root.sink && root.sink.audio) root.sink.audio.muted = !root.sink.audio.muted
        } else {
            // Opens or closes the Controls card, like the other hub cards'
            // bar items (a click outside closes it too, see the focus grab).
            ShellState.toggleHubCard(root.popupId, root.screenName)
        }
    }
    onWheel: (event) => vol.wheel(event)
    // While another card of the split hub is open, hovering these icons
    // moves it here (ShellState.hoverHubCard; opening still takes a click).
    onHoveredChanged: if (root.hovered) ShellState.hoverHubCard("quicksettings", root.screenName)

    function openPopup(id) {
        ShellState.activePopup = id
        ShellState.activePopupScreen = root.screenName
    }

    // --- Opens on click only (hover just outlines the pill, below) and
    // closes only on a click outside: unlike a glance-and-go popup, this
    // card gets worked in, and drifting off its edge shouldn't throw it
    // away. ---
    readonly property string popupId: "quicksettings"
    readonly property bool popupOpen: ShellState.activePopup === root.popupId && ShellState.activePopupScreen === root.screenName
    readonly property bool audioOpen: ShellState.activePopup === "qs-audio" && ShellState.activePopupScreen === root.screenName

    // macOS-menu-bar-style hover highlight: the only sign this pill is
    // clickable now that hovering doesn't open anything. Hidden while the
    // card is open. Assigned to a property with an explicit parent, not
    // declared as a child -- Pill's default property would lay it out in
    // the icon Row.
    readonly property Item _highlight: Rectangle {
        parent: root
        z: -1
        anchors.fill: parent
        anchors.topMargin: 2
        anchors.bottomMargin: 2
        radius: Theme.barItemRadius
        color: Theme.barItemHover
        opacity: root.hovered && !root.anyOpen ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: 120; easing.type: Easing.OutQuad } }
    }

    // Any page of this card, including the embedded Bluetooth/Display ones.
    readonly property bool anyOpen: ShellState.activePopupScreen === root.screenName
        && root.pageIds.includes(ShellState.activePopup)

    // Click-outside close. Activated a tick after opening, not bound
    // straight to anyOpen -- see WorkspaceMenu.qml: bound directly, the grab
    // can silently fail to take. The bar is whitelisted so clicking the pill
    // (or the bar around it) doesn't count as outside.
    property bool grabbing: false
    readonly property bool typing: ShellState.keySink !== null && ShellState.keySinkScreen === root.screenName
    readonly property var pageIds: ["quicksettings", "qs-audio", "qs-wifi", "qs-bluetooth", "qs-display",
        "qs-update", "qs-hdr", "qs-sunset", "qs-idle", "qs-gamefocus", "qs-phone", "qs-vpn", "qs-hotspot", "qs-sync", "qs-tablet", "qs-music", "qs-display-color"]
    // Every card of the split hub: this card's pages plus Notifications,
    // Today, Weather and Now playing (ShellState.hubCardIds). One group with
    // one lock and this one focus grab, so moving between the cards (a click
    // or hover on their bar items, ShellState.toggleHubCard/hoverHubCard) never drops the lock or
    // hands off between two grabs -- a hand-off is where "closes on a click
    // inside" comes from.
    readonly property var groupIds: root.pageIds.concat(ShellState.hubCardIds)
    readonly property bool groupOpen: ShellState.activePopupScreen === root.screenName
        && root.groupIds.includes(ShellState.activePopup)
    onGroupOpenChanged: {
        if (!root.groupOpen) ShellState.controlCenterKeys = false
        root.grabbing = false
        if (root.groupOpen) grabTimer.restart()
        // While open, no other bar popup may take over (see
        // ShellState.popupLockGroup). Released only once no screen's card
        // is open -- moving it to another screen flips two instances'
        // groupOpen in either order.
        if (root.groupOpen) ShellState.lockPopups(root.groupIds, ShellState.activePopup, root.screenName)
        else if (!root.groupIds.includes(ShellState.activePopup)) ShellState.popupLockGroup = []
    }
    Timer {
        id: grabTimer
        interval: 50
        onTriggered: root.grabbing = root.groupOpen
    }

    // Keyboard mode: opened with SUPER+N (ShellState.controlCenterKeys), the
    // card takes the keyboard -- KeyNav as ShellState.keySink, so the bar
    // holds exclusive keyboard focus and forwards keys (KeyNav.qml has the
    // keys). Not on a click-open: the bar's keyboard focus and the focus
    // grab don't mix (tested 2026-12-11: any keyboard focus on the bar while
    // the grab covers bar + card clears the grab, which closes the card), so
    // while in this mode the grab is off -- `typing` -- and a click outside
    // doesn't close the card; Esc and SUPER+N do. A click inside ends the
    // mode (panel's PointHandler) and the grab re-arms as for a closed
    // password field. A page field that takes the keySink (Wi-Fi password)
    // has it while open; it's claimed back once that lets go.
    readonly property bool kbMode: root.anyOpen && ShellState.controlCenterKeys
    property KeyNav keyNav: KeyNav {
        space: panel
        active: root.kbMode && ShellState.keySink === root.keyNav
        // Back from a page to the main page, then closed.
        onBackRequested: {
            if (ShellState.activePopup === "quicksettings") ShellState.activePopup = ""
            else root.openPopup("quicksettings")
        }
    }
    function _claimKeys() {
        if (root.kbMode && ShellState.keySink === null) {
            ShellState.keySinkScreen = root.screenName
            ShellState.keySink = root.keyNav
        } else if (!root.kbMode && ShellState.keySink === root.keyNav) {
            ShellState.keySink = null
        }
    }
    onKbModeChanged: root._claimKeys()
    Connections {
        target: ShellState
        function onKeySinkChanged() { Qt.callLater(root._claimKeys) }
    }
    HyprlandFocusGrab {
        windows: [root.QsWindow.window, root.popupHost ? root.popupHost.QsWindow.window : null].filter(w => !!w)
        // Off while a field in one of its pages (PIN, Wi-Fi password) has the
        // keyboard: the bar taking exclusive keyboard focus (ShellState.keySink)
        // makes Hyprland clear the grab, and onCleared closed the whole card
        // the moment the field opened. Re-armed when the field lets go.
        active: root.grabbing && !root.typing && !ShellState.popupRemapping
        // Not while the pointer is over the card: a click on the footer's
        // switches cleared the grab (every one of them closed the card,
        // reported 2026-10-31) though it landed inside -- re-armed instead.
        onCleared: {
            if (cardHover.hovered && root.groupOpen) {
                root.grabbing = false
                grabTimer.restart()
                return
            }
            if (root.groupOpen && !root.typing && !ShellState.popupRemapping) ShellState.activePopup = ""
        }
    }

    function nodeName(n) {
        return n ? (n.description || n.nickname || n.name || "") : ""
    }

    // --- Now playing card ("hub-media") ---
    // Its own card in the bar's MorphPopup, so it morphs to and from the
    // other cards like any bar popup; mediaSection (the list) is parented
    // into mediaHolder. Grows with its sources up to maxCardHeight, and
    // doesn't shrink while open (panel._fitMediaList).
    readonly property Item _mediaCard: MorphContent {
        id: mediaCard
        parent: root.mediaHost
        anchorItem: root.mediaAnchor || root
        shown: root.mediaOpen
        implicitWidth: root.cardWidth + 2 * Theme.surfacePadding
        implicitHeight: mediaHolder.height + 2 * Theme.surfacePadding
        // Swallows clicks on the card's empty areas.
        MouseArea { anchors.fill: parent }
        Item {
            id: mediaHolder
            x: Theme.surfacePadding
            y: Theme.surfacePadding
            width: root.cardWidth
            height: nowPlayingLabel.implicitHeight + 6 + panel.mediaListShown
        }
    }

    // --- Main page ---
    readonly property Item _popupContent: MorphContent {
        id: panel
        // ControlsCard sizes itself to this page (see there).
        objectName: "cc-main"
        parent: root.popupHost
        anchorItem: root
        shown: root.popupOpen

        implicitWidth: root.cardWidth + 2 * Theme.surfacePadding
        implicitHeight: panel.pageHeight
        // At least its host's height (the Controls card, sized to its
        // tallest page), so the footer sits at the bottom edge. Only
        // `height`: the card sizes itself from implicitHeight, so this
        // doesn't feed back into it.
        height: parent ? Math.max(implicitHeight, parent.height) : implicitHeight

        // The Now playing card's list height: as tall as its sources need,
        // until the card reaches maxCardHeight (then it scrolls). It only
        // grows while that card is open -- a source stopping doesn't move
        // the card's edge under the pointer -- and settles to what's playing
        // once it's closed.
        property real mediaListHeight: 0
        property real mediaListShown: panel.mediaListHeight
        Behavior on mediaListShown {
            enabled: root.mediaOpen
            NumberAnimation { duration: Theme.dur(Theme.morphDuration); easing.type: Easing.OutCubic }
        }
        // The page's height, kept from the last time it was visible: Column
        // doesn't lay out while hidden, so its implicitHeight is stale
        // whenever the card is closed, and the Controls card sizes itself
        // from it to open. (393: about its usual value, until a screen's
        // card has been opened once.)
        property real pageHeight: 393
        Binding {
            target: panel
            property: "pageHeight"
            when: panel.visible
            restoreMode: Binding.RestoreNone
            // While editing tiles, belowTiles is hidden (its y/height go
            // stale) and the spare-tiles list takes its place -- and that
            // list can be taller (one row per few unused tiles), so the card
            // grows to it instead of letting it run under the footer. Never
            // shorter than the normal page, so toggling Edit doesn't jump.
            value: (panel.editing
                ? Math.max(belowTiles.y + belowTiles.height, spareSection.y + spareSection.height)
                : belowTiles.y + belowTiles.height)
                + Theme.sectionSpacing + footerColumn.implicitHeight + 2 * Theme.surfacePadding
        }
        function _fitMediaList() {
            // Its padding and the "Now playing" heading around the list.
            const room = root.maxCardHeight - nowPlayingLabel.implicitHeight - 6 - 2 * Theme.surfacePadding
            // "No apps are playing" when there's nothing, for a card reached
            // just as the last source stops.
            const content = mediaStack.count === 0 ? noSources.implicitHeight : mediaStack.height
            const wanted = root.mediaOpen ? Math.max(panel.mediaListHeight, content) : content
            panel.mediaListHeight = Math.min(wanted, room)
        }
        Connections {
            target: root
            function onMediaOpenChanged() { panel._fitMediaList() }
            function onMaxCardHeightChanged() { panel._fitMediaList() }
        }
        Component.onCompleted: panel._fitMediaList()

        // The tiles' data sources poll only while the card is open.
        Binding { target: NetInfo; property: "active"; value: panel.shown }

        // Tooltips for the icon-only controls (footer switches, power
        // profile, edit / power buttons), drawn in the card.
        CardTooltip {
            id: cardTip
            // In the popup window itself, not the card: it hangs below
            // the hovered control, and the footer's is past the card's
            // bottom edge (MorphPopup leaves room there).
            parent: root.popupOverlay || panel
        }
        // Whether the pointer is on the Control Center column (see the
        // focus grab's onCleared).
        HoverHandler { id: cardHover }
        // A press anywhere on the card hands it back to the pointer (see kbMode).
        PointHandler {
            acceptedButtons: Qt.AllButtons
            onActiveChanged: if (active && root.kbMode) ShellState.controlCenterKeys = false
        }
        Binding { target: PowerInfo; property: "active"; value: panel.shown }
        Binding { target: Displays; property: "active"; value: panel.shown }
        // Also for the Now playing card: its faders are these streams'
        // volumes, which read 0 while untracked -- every source showed 0%
        // when that card was opened on its own (the hub had it beside this).
        Binding { target: AudioInfo; property: "active"; value: panel.shown || root.audioOpen || root.mediaOpen }

        // Same sysfs node Backlight.qml/BacklightOSD.qml read.
        readonly property bool hasBacklight: blMax.text().length > 0
        // The user's level even while Game Focus runs the panel lower.
        readonly property real backlight: panel.hasBacklight && blBrightness.text().length > 0
            ? GameFocus.shownFraction("", Number(blBrightness.text()) / Number(blMax.text())) : 0
        FileView {
            id: blBrightness
            path: "/sys/class/backlight/amdgpu_bl1/brightness"
            watchChanges: true
            printErrors: false
            onFileChanged: reload()
        }
        FileView {
            id: blMax
            path: "/sys/class/backlight/amdgpu_bl1/max_brightness"
            printErrors: false
        }
        // A drag fires far more position changes than brightnessctl calls
        // are worth; only the latest value per tick gets written.
        property int pendingBacklight: -1
        Timer {
            id: backlightTimer
            interval: 40
            onTriggered: {
                if (panel.pendingBacklight < 0) return
                Quickshell.execDetached(["brightnessctl", "-n2", "set", panel.pendingBacklight + "%"])
                panel.pendingBacklight = -1
            }
        }
        function setBacklight(v) {
            if (GameFocus.setUserBrightness("", v)) return
            panel.pendingBacklight = Math.round(Math.max(0.01, Math.min(1, v)) * 100)
            if (!backlightTimer.running) backlightTimer.start()
        }

        // Short battery text for the footer chip: "74% · 3h" (time left, or
        // to full while charging -- the chip turns green then), "100%".
        function batteryShort() {
            const d = root.battery
            if (!d || !d.isPresent) return ""
            const pct = Math.round(d.percentage * 100) + "%"
            if (d.state === UP.UPowerDeviceState.FullyCharged) return pct
            const secs = d.state === UP.UPowerDeviceState.Charging ? d.timeToFull : d.timeToEmpty
            if (!(secs > 0)) return pct
            return pct + " · " + (secs >= 3600 ? Math.round(secs / 3600) + "h" : Math.max(1, Math.round(secs / 60)) + "m")
        }
        function batteryText() {
            const d = root.battery
            if (!d || !d.isPresent) return ""
            const pct = Math.round(d.percentage * 100) + "%"
            if (d.state === UP.UPowerDeviceState.FullyCharged) return pct + " · full"
            const secs = d.state === UP.UPowerDeviceState.Charging ? d.timeToFull : d.timeToEmpty
            if (!(secs > 0)) return pct + (d.state === UP.UPowerDeviceState.Charging ? " · charging" : "")
            const h = Math.floor(secs / 3600)
            const m = Math.round((secs % 3600) / 60)
            const t = (h > 0 ? h + "h " : "") + m + "m"
            return pct + " · " + t + (d.state === UP.UPowerDeviceState.Charging ? " to full" : " left")
        }

        readonly property string wifiSubtitle: !net.wifiDevice ? (net.wiredUp ? "Ethernet" : "No adapter")
            : !Networking.wifiEnabled ? "Off"
            : net.wifiUp && net.wifiNetwork ? net.wifiNetwork.name
            : net.wiredUp ? "Ethernet" : "Not connected"
        readonly property string btSubtitle: !root.adapter ? "No adapter"
            : !root.adapter.enabled ? "Off"
            : bt.connectedDevices.length > 1 ? bt.connectedDevices.length + " connected"
            : bt.connectedDevices.length === 1 ? bt.connectedDevices[0].name || bt.connectedDevices[0].deviceName
            : "On"

        readonly property bool micMuted: !!(root.source && root.source.audio && root.source.audio.muted)

        // Android-style edit mode (pencil in the header): drag tiles to
        // reorder, drag an edge/corner to resize, remove, add spare ones.
        // Layout lives in ControlCenterTiles.
        property bool editing: false
        onShownChanged: if (!panel.shown) {
            panel.editing = false
            cardTip.hover(cardTip.target, false)
        }

        readonly property bool airplane: !Networking.wifiEnabled && !(root.adapter && root.adapter.enabled)

        function onOff(b) { return b ? "On" : "Off" }

        // Everything a tile shows, by id. `more` is the page its chevron
        // (wide) or long-press/right-click (small) opens, "" for none;
        // `opens`: a tap opens that page too, so no chevron. `short`: the
        // 1-column label, when `label` doesn't fit or say enough there.
        // `extraSub`: the status line once its control/body shows (1 row:
        // none, 2 rows: this), when those repeat `sub`. `detail`: a 2-row
        // tile's line above its control.
        function tileInfo(id) {
            switch (id) {
            case "wifi": return {
                glyph: Networking.wifiEnabled || !net.wifiDevice ? (net.wiredUp && !net.wifiUp ? "\u{f0200}" : "\u{f05a9}") : "\u{f05aa}",
                label: net.wifiDevice ? "Wi-Fi" : "Network", sub: panel.wifiSubtitle,
                extraSub: net.wifiUp && net.wifiNetwork ? "Signal " + Math.round(net.wifiNetwork.signalStrength * 100) + "%" : panel.wifiSubtitle,
                active: net.wifiDevice ? Networking.wifiEnabled : net.wiredUp, more: net.wifiDevice ? "qs-wifi" : "" }
            case "bluetooth": return {
                glyph: root.adapter && root.adapter.enabled ? "\u{f00af}" : "\u{f00b2}",
                label: "Bluetooth", sub: panel.btSubtitle,
                extraSub: bt.connectedDevices.length > 0 ? bt.connectedDevices.length + " connected" : panel.btSubtitle,
                active: !!(root.adapter && root.adapter.enabled), more: root.adapter ? "qs-bluetooth" : "" }
            case "airplane": return {
                glyph: "\u{f001d}", label: "Airplane", sub: panel.onOff(panel.airplane),
                active: panel.airplane, more: "" }
            case "nightlight": return {
                glyph: "\u{f0594}", label: "Night Light",
                sub: ShellState.sunsetWarm ? ShellState.sunsetKelvin + "K" : "Off", extraSub: panel.onOff(ShellState.sunsetWarm),
                detail: ShellState.sunsetScheduleFollow ? "Follows the sunset schedule" : "Manual, schedule off",
                active: ShellState.sunsetWarm, more: "qs-sunset" }
            case "silence": return {
                glyph: ShellState.notificationsMuted ? "\u{f009b}" : "\u{f009a}", label: "Do Not Disturb",
                sub: !ShellState.notificationsMuted ? "Off"
                    : ShellState.notificationsMutedUntil > 0 ? "Until " + Qt.formatTime(new Date(ShellState.notificationsMutedUntil), "HH:mm")
                    : "Notifications muted",
                detail: ShellState.notificationsMuted ? "" : "Mute notifications for",
                active: ShellState.notificationsMuted, more: "" }
            // The input device, like Sound is the output: lit while live,
            // the tap mutes. (Id kept from "Mic Mute" so saved layouts hold.)
            case "micmute": return {
                glyph: panel.micMuted ? "\u{f036d}" : "\u{f036c}", label: "Mic",
                sub: panel.micMuted ? "Muted" : root.nodeName(root.source),
                active: !!root.source && !panel.micMuted, more: "qs-audio" }
            case "awake": return {
                glyph: "\u{f0176}", label: "Stay Awake", sub: ShellState.idleActive ? "Screen stays on" : "Off",
                detail: ShellState.idleActive ? "No dimming, locking or sleep" : "Locks when idle",
                active: ShellState.idleActive, more: "qs-idle" }
            case "gamefocus": return {
                glyph: "\u{f02b4}", label: "Game Focus",
                sub: GameFocus.enabled ? (GameFocus.dimming ? "Dimming" : "Armed") : "Off",
                detail: "Dims the other screens", active: GameFocus.enabled, more: "qs-gamefocus" }
            case "hdr": return {
                // nf-md-hdr / hdr_off: the letters "HDR" (was the mountains,
                // nf-md-image_filter_hdr). Wide and short: `wideGlyph` gets it
                // a bigger font in the footer switch.
                glyph: HdrSettings.active ? "\u{f0d7d}" : "\u{f0d7e}", wideGlyph: true,
                label: "HDR", sub: panel.onOff(HdrSettings.active),
                detail: "On these monitors", active: HdrSettings.active, more: "qs-hdr" }
            case "opaque": return {
                glyph: "", label: "Solid Background",
                sub: ShellState.transparencyOpaque ? "Solid" : Math.round(BarSettings.terminalOpacity * 100) + "%",
                extraSub: ShellState.transparencyOpaque ? "Solid" : "Translucent",
                detail: "Terminal background",
                active: ShellState.transparencyOpaque, more: "" }
            case "powerprofile": {
                const p = UP.PowerProfiles.profile
                return {
                    glyph: p === UP.PowerProfile.Performance ? "" : p === UP.PowerProfile.PowerSaver ? "\u{f032a}" : "",
                    label: "Power Mode", sub: p === UP.PowerProfile.Performance ? "Performance" : p === UP.PowerProfile.PowerSaver ? "Saver" : "Balanced",
                    extraSub: "", detail: panel.batteryText() ? "Battery " + panel.batteryText() : "",
                    active: p !== UP.PowerProfile.Balanced, more: "" }
            }
            case "sound": return {
                glyph: vol.icon(), label: "Sound", sub: root.nodeName(root.sink),
                active: !!(root.sink && root.sink.audio && !root.sink.audio.muted), more: "qs-audio" }
            case "vpn": return {
                glyph: "\u{f0565}", label: "Proton VPN",
                sub: VpnStatus.busy ? "Disconnecting…" : VpnStatus.connected ? VpnStatus.server : VpnStatus.connecting ? "Connecting…" : "Off",
                active: VpnStatus.connected, busy: VpnStatus.busy || VpnStatus.connecting, more: "qs-vpn" }
            // Folder Sync (FolderSync.qml, Syncthing): the tap starts or
            // stops its user unit, the chevron opens its page. Lit while it
            // runs; spins while a folder is catching up.
            case "foldersync": return {
                glyph: FolderSync.problemFolders.length > 0 && FolderSync.running ? "\u{f04e7}" : "\u{f0d0b}",
                label: "Folder Sync", short: "Sync",
                sub: FolderSync.summary,
                detail: FolderSync.running ? [FolderSync.foldersText(), FolderSync.devicesText()].filter(t => t).join(" · ") : "",
                active: FolderSync.running,
                busy: FolderSync.busy || (FolderSync.running && FolderSync.syncingFolders.length > 0), more: "qs-sync" }
            // What closing the lid does with another monitor connected
            // (LidSettings.qml, hypr/keybindings.lua). `short`: the 1x1
            // tile's label, which has to carry the state on its own.
            case "lid": return {
                glyph: LidSettings.sleep ? "\u{f04b2}" : "\u{f0322}", label: "When lid closes",
                short: LidSettings.sleep ? "Lid: Sleep" : "Lid: Keep on",
                extraSub: "", detail: "With another monitor",
                sub: LidSettings.sleep ? "Sleep" : "Screen off, keep working",
                active: LidSettings.sleep, more: "" }
            // Multiple displays (DisplayMode.qml): the tap opens the SUPER+P
            // picker -- cycling modes in place would blank screens on the way
            // -- and the chevron the Display page. With nothing but one
            // display there's nothing to pick, so the tap opens the page too.
            case "displays": return {
                glyph: DisplayMode.available && DisplayMode.mode === "internal" ? "\u{f0322}" : "\u{f0379}",
                label: "Displays",
                sub: DisplayMode.available ? DisplayMode.labelOf(DisplayMode.mode) : "One display",
                detail: DisplayMode.available ? DisplayMode.describe(DisplayMode.mode) : "",
                active: DisplayMode.available && DisplayMode.mode !== "extend", more: "qs-display" }
            // Pen tablet (TabletSettings.qml): the tap opens its page --
            // there's no one obvious thing to switch.
            case "tablet": return {
                glyph: "\u{f04f7}", label: "Pen Tablet", short: "Tablet",
                sub: !TabletSettings.connected ? "Not connected" : TabletSettings.friendly(TabletSettings.output),
                detail: [TabletSettings.relative ? "Mouse mode" : "Pen mode",
                    TabletSettings.rotation ? TabletSettings.rotation + "°" : ""].filter(t => t).join(" · "),
                active: TabletSettings.connected, more: "qs-tablet", opens: true }
            // Music Search (Shazam.qml): tap listens; the chevron opens its history page and asks Shazam; the
            // result stays in the status line until the next one.
            case "shazam": return {
                glyph: "\u{f036c}", label: "Music Search", short: "Music",
                sub: Shazam.listening ? "Listening…" : Shazam.error === "nomatch" ? "No match"
                    : Shazam.error ? "Failed" : Shazam.last ? Shazam.last.title : Shazam.source === "mic" ? "Microphone" : "System audio",
                detail: Shazam.last && !Shazam.listening ? Shazam.last.artist : "",
                active: Shazam.listening, busy: Shazam.listening, more: "qs-music" }
            // LocalSend (LocalSend.qml): the tap opens the drop shelf under
            // the bar (the Control Center makes way); lit while sending.
            case "localsend": {
                const who = LocalSend.target ? LocalSend.target.alias : ""
                const n = LocalSend.devices.length
                return {
                    glyph: "\u{f048a}", label: "LocalSend", short: "Send",
                    sub: LocalSend.rphase === "request" ? LocalSend.incoming.alias + " wants to send"
                        : LocalSend.rphase === "receiving" ? "Receiving from " + LocalSend.incoming.alias
                        : LocalSend.phase === "waiting" ? "Waiting for " + who + "…"
                        : LocalSend.phase === "sending" ? who + " · " + (LocalSend.total > 0 ? Math.round(100 * LocalSend.sent / LocalSend.total) : 0) + "%"
                        : LocalSend.phase === "done" ? "Sent to " + who
                        : LocalSend.files.length ? (LocalSend.files.length === 1 ? "1 file ready" : LocalSend.files.length + " files ready")
                        : n ? (n === 1 ? LocalSend.devices[0].alias : n + " devices nearby")
                        : LocalSend.receiving ? "Visible as " + LocalSend.alias
                        : "Send files nearby",
                    detail: "Drop files onto the bar",
                    active: LocalSend.busy || LocalSend.rphase === "receiving",
                    busy: LocalSend.phase === "waiting" || LocalSend.rphase === "request", more: "", opens: true }
            }
            // Screen Recording (ScreenRecord.qml, scripts/screen-record.py):
            // the tap starts (pick a monitor or region) or stops; lit with
            // the elapsed time while recording. Settings live on Settings >
            // Apps > Screen Recording, so no page of its own.
            case "record": return {
                glyph: "\u{f044a}", label: "Screen Recording", short: "Record",
                sub: ScreenRecord.recording ? "Recording · " + ScreenRecord.elapsedText
                    : ScreenRecord.audioLabels[ScreenRecord.settings.audio] || "Off",
                detail: ScreenRecord.recording ? "Tap to stop"
                    : ScreenRecord.settings.area === "ask" ? "Click a screen or drag an area" : "The screen under the pointer",
                active: ScreenRecord.recording, more: "" }
            }
            return { glyph: "", label: id, sub: "", active: false, more: "" }
        }

        // Scrolling over a level tile changes its level, like the bar pill.
        function tileWheel(id, wheel) {
            const step = wheel.angleDelta.y > 0 ? 0.05 : wheel.angleDelta.y < 0 ? -0.05 : 0
            switch (id) {
            case "sound": vol.wheel(wheel); return
            case "micmute":
                if (root.source && root.source.audio) root.source.audio.volume = Math.max(0, Math.min(Math.max(1, root.source.audio.volume), root.source.audio.volume + step))
                return
            }
            wheel.accepted = false
        }

        function tileToggle(id) {
            switch (id) {
            case "wifi": if (net.wifiDevice) Networking.wifiEnabled = !Networking.wifiEnabled; break
            case "bluetooth": if (root.adapter) ShellState.setBluetooth(!root.adapter.enabled); break
            // Turning it off puts the radios back as they were.
            case "airplane": ShellState.setAirplane(!panel.airplane); break
            case "nightlight": ShellState.forceSunsetWarm(!ShellState.sunsetWarm); break
            case "silence": ShellState.setNotificationsMuted(!ShellState.notificationsMuted, 0); break
            case "micmute": if (root.source && root.source.audio) root.source.audio.muted = !root.source.audio.muted; break
            case "awake": ShellState.setIdleActive(!ShellState.idleActive, 0); break
            case "gamefocus": GameFocus.enabled = !GameFocus.enabled; break
            case "hdr": HdrSettings.toggleActive(); break
            case "opaque": ShellState.setTransparencyOpaque(!ShellState.transparencyOpaque); break
            case "powerprofile": {
                const p = UP.PowerProfiles.profile
                UP.PowerProfiles.profile = p === UP.PowerProfile.PowerSaver ? UP.PowerProfile.Balanced
                    : p === UP.PowerProfile.Balanced ? UP.PowerProfile.Performance : UP.PowerProfile.PowerSaver
                break
            }
            case "sound": if (root.sink && root.sink.audio) root.sink.audio.muted = !root.sink.audio.muted; break
            case "vpn": VpnStatus.toggle(); break
            // Not installed: the page says how.
            case "foldersync":
                if (!FolderSync.installed) root.openPopup("qs-sync")
                else FolderSync.toggle()
                break
            // Network's own <-> the last Mullvad resolver used.
            case "lid": LidSettings.setSleep(!LidSettings.sleep); break
            case "tablet": root.openPopup("qs-tablet"); break
            case "displays":
                if (!DisplayMode.available) { root.openPopup("qs-display"); break }
                // The Control Center makes way for the picker
                ShellState.activePopup = ""
                Quickshell.execDetached(["quickshell", "ipc", "call", "displaymenu", "toggle"])
                break
            case "shazam": Shazam.listening ? Shazam.cancel() : Shazam.identify(); break
            case "localsend":
                ShellState.activePopup = ""
                LocalSend.open()
                break
            // The Control Center makes way: slurp's overlay would come up
            // over it, and it would be in the recording.
            case "record":
                ShellState.activePopup = ""
                ScreenRecord.toggle()
                break
            }
        }

        // Grid: 4 columns of tileUnit x tileHeight cells.
        readonly property real tileSpacing: 10
        readonly property real tileUnit: (root.cardWidth - 3 * panel.tileSpacing) / 4
        readonly property real tileHeight: 52

        // --- Per-size content. tileView(id, w, h): tileInfo plus what the
        // tile shows at that size:
        //   title / sub -- the header lines (title defaults to the label);
        //   short -- 1x1 label; lines -- 1x2 status lines (default: sub
        //     split at " · ");
        //   control -- a Component (slider/buttons/readout) shown at 1 row
        //     under the title (`under`, with `tag` on the title line) or
        //     beside the header, and at 2 rows under the `detail` line;
        //   body -- a 2-row tile's whole lower half instead (lists, graphs).
        // Components read `parent.cols`/`parent.tall` (their Loader's) to
        // adapt -- three buttons at 3 wide, presets at 2 rows.
        // 1-row controls that go under the title at 3 wide too: beside it
        // they'd get ~110px (buttons elided, the stats ran out of the tile).
        readonly property var underAt3: ["powerprofile", "lid", "silence", "hdr", "awake"]
        // ...and at 4 wide: rows of four buttons.
        readonly property var underAt4: ["silence"]
        function clock(ms) {
            return Qt.formatTime(new Date(ms), TimeRegion.use24Hour ? "HH:mm" : "h:mm AP")
        }
        function pct(v) { return Math.round(v * 100) + "%" }
        function tileView(id, w, h) {
            const v = Object.assign({ title: "", tag: "", titleTail: "", lines: null, control: null, body: null, detail: "", under: undefined, besideWidth: 0, subTail: "" },
                panel.tileInfo(id))
            v.title = v.label
            const tall = h === 2
            switch (id) {
            case "wifi": {
                const n = net.wifiUp ? net.wifiNetwork : null
                const link = n ? panel.pct(n.signalStrength) + (NetInfo.wifiBand ? " · " + NetInfo.wifiBand : "") : ""
                if (n) v.short = n.name
                else if (net.wifiDevice && !Networking.wifiEnabled) v.short = "Wi-Fi off"
                if (NetInfo.connectivity) v.sub = (n ? n.name + " · " : "") + NetInfo.connectivity
                // 1-row tiles 2+ wide: the band beside the title, so the
                // name keeps the whole status line (at 2 wide it fills it).
                if (!tall && w >= 2 && n) v.titleTail = NetInfo.wifiBand
                v.lines = n ? [n.name, link, NetInfo.connectivity].filter(t => t) : [v.sub]
                if (w >= 3 && !tall && (n || net.wiredUp)) { v.control = meterNet; v.under = false }
                if (tall) {
                    v.body = bodyWifi
                    if (n) v.sub = w >= 3 && NetInfo.ipv4 ? link + " · " + NetInfo.ipv4 : link
                }
                break
            }
            case "bluetooth": {
                const devs = bt.connectedDevices
                const batt = d => d.batteryAvailable && d.battery > 0 ? panel.pct(d.battery) : ""
                if (devs.length === 1) v.short = devs[0].name || devs[0].deviceName
                else if (devs.length > 1) v.short = devs.length + " devices"
                v.lines = devs.length === 0 ? [v.sub]
                    : devs.length > 1 ? [devs.length + " connected"]
                    : [devs[0].name || devs[0].deviceName, batt(devs[0])].filter(t => t)
                // 4 wide: a readout with names. 3 wide, one device: its level
                // right after its name on the status line (the name elides,
                // not the level) -- as a separate readout centred on the tile
                // it read as Bluetooth's own level. Several devices at 3 wide:
                // bare percentages can't say whose they are, so none.
                if (w >= 4 && !tall && devs.some(d => batt(d))) {
                    v.control = meterBt
                    v.under = false
                    v.sub = devs.length + " connected"
                } else if (w === 3 && !tall && devs.length === 1) v.subTail = batt(devs[0])
                if (tall) {
                    v.body = bodyBt
                    v.sub = devs.length > 0 ? devs.length + " connected" : v.sub
                }
                break
            }
            case "airplane":
                v.sub = panel.airplane ? "On" : [Networking.wifiEnabled ? "Wi-Fi on" : "Wi-Fi off",
                    root.adapter && root.adapter.enabled ? "BT on" : "BT off"].join(" · ")
                v.lines = panel.airplane ? ["On"] : [Networking.wifiEnabled ? "Wi-Fi on" : "Wi-Fi off",
                    root.adapter && root.adapter.enabled ? "BT on" : "BT off"]
                break
            case "nightlight": {
                v.control = tall ? bodyNight : extraWarmth
                const next = ShellState.sunsetScheduleFollow && ShellState.sunsetNextChange() > 0
                    ? (ShellState.sunsetWarm ? "Until " : "At ") + panel.clock(ShellState.sunsetNextChange()) : ""
                v.tag = next || (ShellState.sunsetWarm ? ShellState.sunsetKelvin + "K" : "")
                if (!tall && !v.under && w >= 4) v.sub = ShellState.sunsetScheduleFollow ? "Auto" : panel.onOff(ShellState.sunsetWarm)
                if (tall) {
                    v.body = bodyNight
                    v.sub = (ShellState.sunsetWarm ? ShellState.sunsetKelvin + "K" : "Off")
                        + (ShellState.sunsetScheduleFollow ? " · auto" : "")
                }
                v.lines = [ShellState.sunsetWarm ? ShellState.sunsetKelvin + "K" : "Off", ShellState.sunsetScheduleFollow ? "Auto" : ""].filter(t => t)
                break
            }
            case "silence": {
                const until = ShellState.notificationsMutedUntil
                if (ShellState.notificationsMuted) v.short = until > 0 ? "Until " + panel.clock(until) : "Silenced"
                v.control = extraSilence
                const missed = NotificationHistory.missedCount > 0 ? NotificationHistory.missedCount + " missed" : ""
                v.tag = [ShellState.notificationsMuted && until > 0 ? "Until " + panel.clock(until) : "", missed].filter(t => t).join(" · ")
                if (ShellState.notificationsMuted) v.sub = [until > 0 ? "Until " + panel.clock(until) : "Until turned off", missed].filter(t => t).join(" · ")
                if (tall && w >= 2) v.body = bodySilence
                v.detail = ShellState.notificationsMuted ? "" : "Mute notifications for"
                v.lines = !ShellState.notificationsMuted ? ["Off"]
                    : (until > 0 ? ["Until", panel.clock(until)] : ["Until you", "turn it off"]).concat(missed ? [missed] : [])
                break
            }
            case "micmute": {
                const level = root.source && root.source.audio ? panel.pct(root.source.audio.volume) : ""
                v.short = panel.micMuted ? "Muted" : "Mic " + level
                v.control = extraMic
                v.tag = panel.micMuted ? "Muted" : AudioInfo.shortName(root.source)
                // Just the level, like Sound: inputs are on the Sound page.
                v.sub = panel.micMuted ? "Muted" : AudioInfo.shortName(root.source)
                if (w >= 3) v.under = true
                v.lines = [panel.micMuted ? "Muted" : level, AudioInfo.shortName(root.source)].filter(t => t)
                break
            }
            case "awake":
                if (ShellState.idleActive && ShellState.idleActiveUntil > 0) {
                    v.short = "Until " + panel.clock(ShellState.idleActiveUntil)
                    v.sub = v.short
                }
                v.tag = ShellState.idleActive ? (ShellState.idleActiveUntil > 0 ? "Until " + panel.clock(ShellState.idleActiveUntil) : "On") : ""
                v.control = extraAwake
                v.detail = ShellState.idleActive ? "No dimming, locking or sleep" : "Locks when idle"
                v.lines = !ShellState.idleActive ? ["Off"]
                    : ShellState.idleActiveUntil > 0 ? ["Until", panel.clock(ShellState.idleActiveUntil)] : ["On"]
                break
            case "gamefocus":
                v.control = extraDim
                v.tag = GameFocus.enabled ? (GameFocus.dimming ? "Dimming" : "Armed") : ""
                v.detail = GameFocus.dimming && Hyprland.activeToplevel ? Hyprland.activeToplevel.title : "Dims the screens without the game"
                v.lines = [v.sub, GameFocus.enabled ? "Dim " + panel.pct(GameFocus.dimAmount) : ""].filter(t => t)
                break
            // HDR: every size but 1x1 shows which monitors it's on (buttons
            // or the 2-row list), so the status line only adds what they
            // can't -- a selected monitor that stayed SDR.
            case "hdr": {
                const on = Displays.monitors.filter(m => HdrSettings.isSelected(m.name))
                const sdr = HdrSettings.active ? on.filter(m => !m.disabled && !m.hdrApplied) : []
                v.short = HdrSettings.active ? "HDR on" : "HDR off"
                v.control = extraHdrMonitors
                v.tag = panel.onOff(HdrSettings.active)
                v.sub = sdr.length ? "On · " + sdr.map(m => m.name).join(", ") + " SDR" : panel.onOff(HdrSettings.active)
                v.detail = on.length === 0 ? "Pick the monitors it applies to"
                    : sdr.length ? sdr.map(m => m.friendly).join(", ") + " stayed SDR" : "On these monitors"
                if (tall && w >= 3) v.body = bodyHdr
                v.lines = [panel.onOff(HdrSettings.active), on.map(m => m.name).join(", ")].filter(t => t)
                break
            }
            case "opaque":
                v.short = ShellState.transparencyOpaque ? "Solid" : "Glass " + Math.round(BarSettings.terminalOpacity * 100) + "%"
                v.control = tall ? bodyOpaque : extraOpacity
                v.tag = ShellState.transparencyOpaque ? "Solid" : "Glass"
                v.sub = ShellState.transparencyOpaque ? "Solid" : "Bar + terminals"
                if (tall) v.body = bodyOpaque
                v.lines = [ShellState.transparencyOpaque ? "Solid" : "Glass " + Math.round(BarSettings.terminalOpacity * 100) + "%"]
                break
            case "powerprofile": {
                const bat = PowerInfo.present
                const pctText = bat && root.battery ? panel.pct(root.battery.percentage) : ""
                v.short = v.sub
                v.control = extraProfiles
                v.tag = pctText
                const time = PowerInfo.timeText()
                v.sub = [pctText, time].filter(t => t).join(" · ") || v.sub
                const watts = PowerInfo.watts !== 0 ? (PowerInfo.watts > 0 ? "+" : "−") + Math.abs(PowerInfo.watts).toFixed(1) + " W"
                    : SystemStats.apuWatts > 0 ? "On AC · APU " + Math.round(SystemStats.apuWatts) + " W" : ""
                v.detail = [watts, w >= 3 && PowerInfo.healthPercent > 0 ? "health " + Math.round(PowerInfo.healthPercent) + "%" : "",
                    w >= 3 && PowerInfo.cycles > 0 ? PowerInfo.cycles + " cycles" : ""].filter(t => t).join(" · ")
                v.lines = [v.short, pctText, time].filter(t => t)
                break
            }
            case "sound":
                v.short = root.sink && root.sink.audio && root.sink.audio.muted ? "Muted" : "Sound " + (root.sink && root.sink.audio ? panel.pct(root.sink.audio.volume) : "")
                // Just the volume: outputs and apps are on the Sound page.
                v.control = extraVolume
                v.tag = AudioInfo.shortName(root.sink)
                v.sub = AudioInfo.shortName(root.sink)
                if (w >= 3) v.under = true
                v.lines = [root.sink && root.sink.audio ? panel.pct(root.sink.audio.volume) : "", AudioInfo.shortName(root.sink)].filter(t => t)
                break
            case "vpn": {
                const where = [VpnStatus.countryFlag, VpnStatus.city].filter(t => t).join(" ")
                v.short = VpnStatus.connected ? (VpnStatus.countryFlag + " " + VpnStatus.server).trim() : VpnStatus.connecting ? "Connecting…" : "VPN off"
                // Below 4 wide "flag city · server" cut the server off: the
                // server keeps the status line, the city moves to the detail.
                const roomy = w >= 4
                v.sub = VpnStatus.connecting && !VpnStatus.connected ? "Connecting…"
                    : !VpnStatus.connected ? "Off"
                    : roomy ? [where, VpnStatus.server].filter(t => t).join(" · ")
                    : [VpnStatus.countryFlag, VpnStatus.server].filter(t => t).join(" ")
                if (w >= 3 || tall) v.control = extraVpn
                if (w >= 3 && !tall) v.under = false
                v.detail = VpnStatus.connected ? [roomy ? "" : VpnStatus.city, VpnStatus.load >= 0 ? "Load " + VpnStatus.load + "%" : "",
                    VpnStatus.secureCore ? "Secure Core" : ""].filter(t => t).join(" · ")
                    : VpnStatus.error || (VpnStatus.lastServer ? "Tap to reconnect to " + VpnStatus.lastServer : "Tap for the fastest server")
                v.lines = VpnStatus.connected ? [VpnStatus.server, VpnStatus.city].filter(t => t) : ["Off"]
                break
            }
            case "foldersync":
                v.short = FolderSync.running ? "Sync" : "Sync off"
                v.lines = FolderSync.running ? [FolderSync.summary, FolderSync.devicesText()].filter(t => t) : [v.sub]
                break
            case "lid": {
                if (w <= 2) { v.title = "Lid closes"; v.label = "Lid closes" }
                v.control = extraLid
                v.tag = Displays.docked ? Displays.externalCount + (Displays.externalCount === 1 ? " monitor" : " monitors") : "Undocked"
                v.sub = LidSettings.sleep ? "Sleep" : "Keep working"
                v.detail = !Displays.docked ? "Undocked it always sleeps"
                    : LidSettings.sleep ? "Suspends the laptop" : "Panel off, others keep running"
                v.lines = [LidSettings.sleep ? "Sleep" : "Keep on", v.tag]
                break
            }
            }
            if (w === 1) { v.control = null; v.body = null }
            if (!v.lines) v.lines = v.sub.split(" · ")
            if (v.under === undefined)
                v.under = w === 2 || (w === 3 && panel.underAt3.includes(id)) || (w >= 4 && panel.underAt4.includes(id))
            // The detail line only says what the header doesn't.
            if (v.detail === v.sub) v.detail = ""
            return v
        }
        // --- Tile controls and bodies (see tileView). `parent` is the
        // Loader: parent.cols = tile width in columns, parent.tall = 2 rows.

        // VPN: 1 row shows where it's connected (the tap already toggles);
        // 2 rows get the buttons.
        Component {
            id: extraVpn
            Item {
                Readout2 {
                    visible: !parent.parent.tall
                    width: parent.width
                    line1: VpnStatus.connected ? (VpnStatus.connectedSince > 0
                        ? SystemStats.durationText((Date.now() - VpnStatus.connectedSince) / 1000) : "")
                        : VpnStatus.connecting ? "Connecting…" : ""
                    line2: VpnStatus.connected && VpnStatus.load >= 0 ? "Load " + VpnStatus.load + "%" : ""
                }
                ButtonRow {
                    visible: !!parent.parent.tall
                    width: parent.width
                    height: parent.height
                    buttons: [
                        { label: VpnStatus.connected || VpnStatus.connecting ? "Disconnect" : "Connect", selected: VpnStatus.connected, action: () => VpnStatus.toggle() },
                        { label: "Servers", action: () => root.openPopup("qs-vpn") }
                    ]
                }
            }
        }
        Component {
            id: extraVolume
            TileSlider {
                value: root.sink && root.sink.audio ? root.sink.audio.volume : 0
                onMoved: (v) => { if (root.sink && root.sink.audio) root.sink.audio.volume = v }
            }
        }
        Component {
            id: extraMic
            TileSlider {
                value: root.source && root.source.audio ? root.source.audio.volume : 0
                onMoved: (v) => { if (root.source && root.source.audio) root.source.audio.volume = v }
            }
        }
        // SunsetPopup's range.
        Component {
            id: extraWarmth
            TileSlider {
                value: (ShellState.sunsetKelvin - 2000) / 3000
                label: "Warmth"
                valueText: ShellState.sunsetKelvin + "K"
                onMoved: (v) => ShellState.setSunsetKelvin(Math.round((2000 + v * 3000) / 100) * 100)
            }
        }
        // 2-row Night Light: warmth, then Auto (follow the schedule) and,
        // 3+ wide, presets.
        Component {
            id: bodyNight
            Column {
                spacing: 8
                anchors.verticalCenter: parent ? parent.verticalCenter : undefined
                TileSlider {
                    width: parent.width
                    height: 24
                    value: (ShellState.sunsetKelvin - 2000) / 3000
                    valueText: ShellState.sunsetKelvin + "K"
                    onMoved: (v) => ShellState.setSunsetKelvin(Math.round((2000 + v * 3000) / 100) * 100)
                }
                ButtonRow {
                    width: parent.width
                    height: Theme.controlHeight
                    buttons: [{ label: parent.parent.cols >= 4 ? "Auto " + ShellState.sunsetNightTime + "–" + ShellState.sunsetDayTime : "Auto",
                                selected: ShellState.sunsetScheduleFollow,
                                action: () => ShellState.setScheduleFollow(!ShellState.sunsetScheduleFollow) }]
                        .concat(parent.parent.cols >= 3 ? [2700, 3400, 4500].map(k => ({
                            label: k + "K", selected: ShellState.sunsetWarm && ShellState.sunsetKelvin === k,
                            action: () => { ShellState.setSunsetKelvin(k); if (!ShellState.sunsetWarm) ShellState.forceSunsetWarm(true) } })) : [])
                }
            }
        }
        // TransparencyPopup's range. Moving it while Solid switches to glass
        // -- otherwise the drag changes nothing visible.
        Component {
            id: extraOpacity
            TileSlider {
                value: (BarSettings.terminalOpacity - 0.5) / 0.45
                valueText: Math.round(BarSettings.terminalOpacity * 100) + "%"
                opacity: ShellState.transparencyOpaque ? 0.5 : 1
                onMoved: (v) => {
                    ShellState.setTerminalOpacity(0.5 + v * 0.45)
                    if (ShellState.transparencyOpaque) ShellState.setTransparencyOpaque(false)
                }
            }
        }
        Component {
            id: bodyOpaque
            Column {
                spacing: 8
                anchors.verticalCenter: parent ? parent.verticalCenter : undefined
                Loader { width: parent.width; height: 24; sourceComponent: extraOpacity }
                ButtonRow {
                    width: parent.width
                    height: Theme.controlHeight
                    buttons: (parent.parent.cols >= 3 ? [60, 80, 90].map(p => ({
                        label: p + "%", selected: !ShellState.transparencyOpaque && Math.round(BarSettings.terminalOpacity * 100) === p,
                        action: () => { ShellState.setTerminalOpacity(p / 100); if (ShellState.transparencyOpaque) ShellState.setTransparencyOpaque(false) } }))
                        : [{ label: "Glass", selected: !ShellState.transparencyOpaque, action: () => ShellState.setTransparencyOpaque(false) }])
                        .concat([{ label: "Solid", selected: ShellState.transparencyOpaque, action: () => ShellState.setTransparencyOpaque(true) }])
                }
            }
        }
        Component {
            id: extraDim
            TileSlider {
                value: (GameFocus.dimAmount - GameFocus.minDim) / (GameFocus.maxDim - GameFocus.minDim)
                label: "Dim"
                valueText: Math.round(GameFocus.dimAmount * 100) + "%"
                onMoved: (v) => GameFocus.setDimAmount(GameFocus.minDim + v * (GameFocus.maxDim - GameFocus.minDim))
            }
        }
        // Power: profiles (full names at 3+ wide); a 4-wide 2-row tile adds
        // the battery charge limit.
        Component {
            id: extraProfiles
            ButtonRow {
                readonly property bool long: parent.cols >= 3
                buttons: [
                    { profile: UP.PowerProfile.PowerSaver, label: "Saver" },
                    { profile: UP.PowerProfile.Balanced, label: "Balanced" },
                    { profile: UP.PowerProfile.Performance, label: long ? "Performance" : "Perf" }
                ].map(p => ({ label: p.label, selected: UP.PowerProfiles.profile === p.profile,
                              action: () => UP.PowerProfiles.profile = p.profile }))
                    .concat(parent.tall && parent.cols >= 4 && PowerInfo.chargeLimitSupported ? [{
                        label: "Limit " + PowerInfo.chargeLimitEnd + "%", selected: PowerInfo.chargeLimitEnabled,
                        available: !PowerInfo.chargeLimitBusy, action: () => PowerInfo.setChargeLimit(!PowerInfo.chargeLimitEnabled) }] : [])
            }
        }
        Component {
            id: extraLid
            ButtonRow {
                buttons: [
                    { label: "Sleep", selected: LidSettings.sleep, action: () => LidSettings.setSleep(true) },
                    { label: parent.cols >= 3 ? "Keep working" : "Keep on", selected: !LidSettings.sleep, action: () => LidSettings.setSleep(false) }
                ]
            }
        }
        // Wi-Fi body: the connected network, then saved, then the strongest
        // (WifiMenu's order); a tap connects, or opens the Wi-Fi page for a
        // password. Scans while the card is open. 4 wide: a traffic graph
        // beside the list.
        Component {
            id: bodyWifi
            Row {
                id: wifiBody
                spacing: 12
                readonly property bool graph: parent.cols >= 4
                Column {
                    id: wifiList
                    width: wifiBody.graph ? wifiBody.width * 0.6 : wifiBody.width
                    spacing: 2
                    readonly property var networks: {
                        if (!net.wifiDevice || !Networking.wifiEnabled) return []
                        const byName = {}
                        for (const n of net.wifiDevice.networks.values) {
                            if (!n.name) continue
                            const cur = byName[n.name]
                            if (!cur || n.connected || (!cur.connected && n.signalStrength > cur.signalStrength)) byName[n.name] = n
                        }
                        return Object.values(byName).sort((a, b) => {
                            if (a.connected !== b.connected) return a.connected ? -1 : 1
                            if (a.known !== b.known) return a.known ? -1 : 1
                            return b.signalStrength - a.signalStrength
                        }).slice(0, 3)
                    }
                    Binding {
                        target: net.wifiDevice
                        property: "scannerEnabled"
                        value: true
                        when: panel.shown && !!net.wifiDevice
                    }
                    Repeater {
                        model: wifiList.networks
                        delegate: TileListRow {
                            required property var modelData
                            name: modelData.name
                            current: modelData.connected
                            status: modelData.state === ConnectionState.Connecting ? "Connecting…"
                                : modelData.connected && NetInfo.connectivity ? NetInfo.connectivity
                                : (modelData.known && !modelData.connected && wifiBody.parent.cols >= 3 ? "Saved · " : "")
                                  + panel.pct(modelData.signalStrength)
                            onClicked: {
                                const n = modelData
                                if (n.connected) return
                                if (n.known || n.security === WifiSecurityType.Open || n.security === WifiSecurityType.Owe) n.connect()
                                else root.openPopup("qs-wifi")
                            }
                        }
                    }
                    Text {
                        visible: wifiList.networks.length === 0
                        text: !net.wifiDevice ? (net.wiredUp ? "Ethernet connected" : "No Wi-Fi adapter")
                            : !Networking.wifiEnabled ? "Wi-Fi is off" : "Searching…"
                        color: Theme.textDim
                        font.family: Theme.uiFontFamily
                        font.pixelSize: Theme.fontSize - 2
                    }
                }
                Item {
                    visible: wifiBody.graph
                    width: wifiBody.width - wifiList.width - 12
                    height: wifiBody.height
                    Text {
                        id: trafficText
                        width: parent.width
                        elide: Text.ElideRight
                        text: "↓" + NetInfo.rateText(NetInfo.rxRate) + "  ↑" + NetInfo.rateText(NetInfo.txRate)
                        color: Theme.textMuted
                        font.family: Theme.uiFontFamily
                        font.pixelSize: Theme.fontSize - 3
                    }
                    MiniGraph {
                        anchors.top: trafficText.bottom
                        anchors.topMargin: 4
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.bottom: parent.bottom
                        maxValue: 0
                        history: NetInfo.rxHistory
                    }
                }
            }
        }
        // Wide 1-row Wi-Fi: traffic (3 wide), address and traffic (4).
        Component {
            id: meterNet
            Readout2 {
                line1: parent.cols >= 4 ? (NetInfo.ipv4 || "") : "↓ " + NetInfo.rateText(NetInfo.rxRate)
                line2: parent.cols >= 4 ? "↓" + NetInfo.rateText(NetInfo.rxRate) + "  ↑" + NetInfo.rateText(NetInfo.txRate)
                    : "↑ " + NetInfo.rateText(NetInfo.txRate)
            }
        }
        // Bluetooth body: paired devices, connected first; a tap connects or
        // disconnects (BluetoothIndicator.activate). The whole width, for
        // device names; pairing and Visible are on the page (the chevron).
        Component {
            id: bodyBt
            Column {
                id: btList
                spacing: 2
                readonly property var devices: root.adapter && root.adapter.enabled ? bt.pairedDevices.slice(0, 3) : []
                Repeater {
                    model: btList.devices
                    delegate: TileListRow {
                        required property var modelData
                        name: modelData.name || modelData.deviceName
                        current: modelData.connected
                        status: modelData.state === BluetoothDeviceState.Connecting ? "Connecting…"
                            : modelData.state === BluetoothDeviceState.Disconnecting ? "Disconnecting…"
                            : modelData.connected ? (modelData.batteryAvailable && modelData.battery > 0 ? panel.pct(modelData.battery) : "\u{f0337}")
                            : "Connect"
                        statusGlyph: status === "\u{f0337}"
                        onClicked: bt.activate(modelData)
                    }
                }
                // Off / no adapter: the header's status line already says so.
                Text {
                    visible: btList.devices.length === 0 && !!(root.adapter && root.adapter.enabled)
                    text: "No paired devices"
                    color: Theme.textDim
                    font.family: Theme.uiFontFamily
                    font.pixelSize: Theme.fontSize - 2
                }
            }
        }
        Component {
            id: meterBt
            TileReadout {
                text: bt.connectedDevices.filter(d => d.batteryAvailable && d.battery > 0)
                    .map(d => (parent.cols >= 4 ? (d.name || d.deviceName) + " " : "") + panel.pct(d.battery)).join("  ·  ")
            }
        }
        // Silence for a while; while on, extend it instead.
        function nextMorning() {
            const d = new Date()
            if (d.getHours() >= 8) d.setDate(d.getDate() + 1)
            d.setHours(8, 0, 0, 0)
            return d.getTime()
        }
        function extendMute(minutes) {
            const from = Math.max(Date.now(), ShellState.notificationsMutedUntil)
            ShellState.muteNotificationsUntil(from + minutes * 60000)
        }
        // One preset: minutes, or -1 for the next 08:00. While a timed mute
        // runs, the durations extend it instead.
        function silenceButton(m) {
            const timed = ShellState.notificationsMuted && ShellState.notificationsMutedUntil > 0
            if (m < 0) return { label: "Until 08:00", selected: timed && ShellState.notificationsMutedUntil === panel.nextMorning(),
                                action: () => ShellState.muteNotificationsUntil(panel.nextMorning()) }
            return { label: (timed ? "+" : "") + (m < 60 ? m + " min" : m === 60 ? "1 hour" : m / 60 + " hours"),
                     action: () => timed ? panel.extendMute(m) : ShellState.setNotificationsMuted(true, m) }
        }
        Component {
            id: extraSilence
            ButtonRow {
                buttons: (parent.cols >= 4 ? [30, 60, 120, -1] : parent.cols === 3 ? [60, 120, -1] : [60, -1])
                    .map(m => panel.silenceButton(m))
            }
        }
        // 2-row Silence, 2+ wide: two rows of presets, as many per row as
        // the tile has columns.
        Component {
            id: bodySilence
            Column {
                id: silenceRows
                spacing: 6
                anchors.verticalCenter: parent ? parent.verticalCenter : undefined
                readonly property var presets: parent.cols >= 4 ? [15, 30, 60, 120, 180, 240, 480, -1]
                    : parent.cols === 3 ? [30, 60, 120, 240, 480, -1] : [30, 60, 120, -1]
                Repeater {
                    model: 2
                    delegate: ButtonRow {
                        required property int index
                        width: silenceRows.width
                        height: Theme.controlHeight
                        equal: true
                        buttons: silenceRows.presets.slice(index * silenceRows.presets.length / 2, (index + 1) * silenceRows.presets.length / 2)
                            .map(m => panel.silenceButton(m))
                    }
                }
            }
        }
        // HDR: which monitors it applies to (HdrSettings); ones that can't
        // do HDR are dimmed but can still be unticked.
        Component {
            id: extraHdrMonitors
            ButtonRow {
                buttons: Displays.monitors.filter(m => !m.disabled).map(m => ({
                    // Model names only under the title at 3 wide: beside
                    // it at 4 they got cut to "Dell U2…".
                    label: parent.cols === 3 ? m.friendly : m.name, selected: HdrSettings.isSelected(m.name),
                    available: m.hdrCapable !== false || HdrSettings.isSelected(m.name),
                    action: () => HdrSettings.toggleMonitor(m.name) }))
            }
        }
        Component {
            id: bodyHdr
            Column {
                spacing: 2
                Repeater {
                    model: Displays.monitors.filter(m => !m.disabled).slice(0, 3)
                    delegate: TileListRow {
                        required property var modelData
                        name: modelData.friendly + "  " + modelData.name
                        current: HdrSettings.isSelected(modelData.name)
                        status: modelData.hdrCapable === false ? "No HDR"
                            : modelData.hdrApplied ? "HDR · 10-bit"
                            : HdrSettings.isSelected(modelData.name) ? (HdrSettings.active ? "SDR (didn't apply)" : "Selected") : "Tap to use"
                        opacity: modelData.hdrCapable === false && !current ? 0.5 : 1
                        onClicked: HdrSettings.toggleMonitor(modelData.name)
                    }
                }
            }
        }
        // Stay Awake: for a while, then lock/sleep now with room.
        Component {
            id: extraAwake
            ButtonRow {
                readonly property bool timed: ShellState.idleActive && ShellState.idleActiveUntil > 0
                buttons: (parent.cols >= 3 ? [60, 240] : [60]).map(m => ({
                    label: parent.cols >= 4 && !parent.tall ? m / 60 + " h" : m / 60 + (m === 60 ? " hour" : " hours"),
                    action: () => ShellState.setIdleActive(true, m) }))
                    .concat([{ label: parent.cols >= 4 && !parent.tall ? "Lock" : "Lock now",
                               action: () => { ShellState.activePopup = ""; Quickshell.execDetached(["hyprlock"]) } }])
                    .concat(parent.tall && parent.cols >= 4 ? [{ label: "Sleep",
                               action: () => { ShellState.activePopup = ""; Quickshell.execDetached(["systemctl", "suspend"]) } }] : [])
            }
        }

        Item {
            anchors.fill: parent

            Column {
                id: column
                anchors.top: parent.top
                anchors.topMargin: Theme.surfacePadding
                anchors.horizontalCenter: parent.horizontalCenter
                width: root.cardWidth
                spacing: Theme.sectionSpacing

                // Top row: the power profile (left) and the tiles' edit button;
                // while editing, its title with Reset / Done.
                Item {
                    width: parent.width
                    height: 28
                    // Power profile as three icon segments (Saver / Balanced /
                    // Performance), the current one lit -- picked from the
                    // placement studies (hub-studies/power-profile.html, 6).
                    // The lit pill slides between them (a slight overshoot,
                    // and the picked glyph pops), and moves on the click
                    // itself -- power-profiles-daemon takes a moment to
                    // report the change, which made the old swap feel late.
                    Rectangle {
                        id: profileTrack
                        visible: !panel.editing
                        readonly property var profiles: [UP.PowerProfile.PowerSaver, UP.PowerProfile.Balanced, UP.PowerProfile.Performance]
                        readonly property int currentIndex: profileTrack.profiles.indexOf(UP.PowerProfiles.profile)
                        // The clicked segment until the daemon confirms it.
                        property int pickedIndex: -1
                        readonly property int shownIndex: profileTrack.pickedIndex >= 0 ? profileTrack.pickedIndex : profileTrack.currentIndex
                        onCurrentIndexChanged: profileTrack.pickedIndex = -1
                        // A refused change (no daemon, polkit) falls back.
                        Timer {
                            running: profileTrack.pickedIndex >= 0
                            interval: 3000
                            onTriggered: profileTrack.pickedIndex = -1
                        }
                        anchors.left: parent.left
                        anchors.verticalCenter: parent.verticalCenter
                        width: profileRow.implicitWidth + 4
                        height: 28
                        radius: 14
                        color: "transparent"
                        border.color: Theme.controlBorder
                        border.width: 1
                        Rectangle {
                            id: profilePill
                            visible: profileTrack.shownIndex >= 0
                            x: profileRow.x + Math.max(0, profileTrack.shownIndex) * 32
                            anchors.verticalCenter: parent.verticalCenter
                            width: 30
                            height: 24
                            radius: 12
                            color: Theme.activeFill
                            Behavior on x {
                                NumberAnimation { duration: Theme.dur(320); easing.type: Easing.OutBack; easing.overshoot: 1.1 }
                            }
                        }
                        Row {
                            id: profileRow
                            anchors.centerIn: parent
                            spacing: 2
                            Repeater {
                                model: [
                                    { profile: UP.PowerProfile.PowerSaver, glyph: "\u{f032a}", name: "Power Saver" },  // nf-md-leaf
                                    { profile: UP.PowerProfile.Balanced, glyph: "\u{f05d1}", name: "Balanced" },       // nf-md-scale_balance
                                    { profile: UP.PowerProfile.Performance, glyph: "\u{f04c5}", name: "Performance" }  // nf-md-speedometer
                                ]
                                delegate: Rectangle {
                                    id: profileSeg
                                    required property var modelData
                                    required property int index
                                    readonly property bool current: profileTrack.shownIndex === profileSeg.index
                                    onCurrentChanged: if (profileSeg.current) glyphPop.restart()
                                    readonly property string tipText: profileSeg.modelData.name + (profileSeg.current ? " · current" : "")
                                    width: 30
                                    height: 24
                                    radius: 12
                                    // Selected = the sliding activeFill pill under it
                                    // with a dark glyph, like every other "on".
                                    color: !profileSeg.current && profileArea.containsMouse ? Theme.hoverFill : "transparent"
                                    Text {
                                        id: profileGlyph
                                        anchors.centerIn: parent
                                        text: profileSeg.modelData.glyph
                                        font.family: Theme.fontFamily
                                        font.pixelSize: Theme.fontSize + 3
                                        color: profileSeg.current ? Theme.activeText : Theme.textMuted
                                        Behavior on color { ColorAnimation { duration: 200 } }
                                        NumberAnimation {
                                            id: glyphPop
                                            target: profileGlyph
                                            property: "scale"
                                            from: 0.7
                                            to: 1
                                            duration: Theme.dur(360)
                                            easing.type: Easing.OutBack
                                            easing.overshoot: 2
                                        }
                                    }
                                    function pick() {
                                        if (profileSeg.index === profileTrack.currentIndex) return
                                        profileTrack.pickedIndex = profileSeg.index
                                        UP.PowerProfiles.profile = profileSeg.modelData.profile
                                    }
                                    MouseArea {
                                        id: profileArea
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        onContainsMouseChanged: cardTip.hover(profileSeg, containsMouse)
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: profileSeg.pick()
                                    }
                                    KeyFocus {
                                        nav: root.keyNav
                                        role: Accessible.RadioButton
                                        name: "Power mode: " + profileSeg.modelData.name
                                        checkable: true
                                        checked: profileSeg.current
                                        activate: () => profileSeg.pick()
                                    }
                                }
                            }
                        }
                    }
                    Text {
                        visible: panel.editing
                        anchors.left: parent.left
                        anchors.verticalCenter: parent.verticalCenter
                        text: "Edit tiles"
                        font.family: Theme.uiFontFamily
                        font.pixelSize: Theme.fontSize
                        font.bold: true
                        color: Theme.text
                    }
                    Row {
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 6
                        HeaderButton {
                            visible: panel.editing
                            label: "Reset"
                            onClicked: ControlCenterTiles.reset()
                            KeyFocus { nav: root.keyNav; name: "Reset tiles"; activate: () => ControlCenterTiles.reset() }
                        }
                        HeaderButton {
                            visible: panel.editing
                            label: "Done"
                            primary: true
                            onClicked: panel.editing = false
                            KeyFocus { nav: root.keyNav; name: "Done editing tiles"; activate: () => panel.editing = false }
                        }
                        HeaderButton {
                            visible: !panel.editing
                            round: true
                            tooltip: cardTip
                            tipText: "Edit tiles"
                            glyph: "\u{f03eb}" // nf-md-pencil
                            onClicked: panel.editing = true
                            KeyFocus { nav: root.keyNav; name: "Edit tiles"; activate: () => panel.editing = true }
                        }
                    }
                }


                // Tiles (ControlCenterTiles): w 1-4 columns x h 1-2 rows,
                // packed first-fit. Tap toggles; a wide tile's chevron -- or
                // long-press/right-click on any tile -- opens its page; a
                // 2-row tile at least 2 wide also gets extra controls
                // (slider, buttons, device list). In edit mode: drag to
                // reorder, drag the right/bottom edge or corner to resize.
                Item {
                    id: tileGrid
                    width: parent.width
                    height: Math.max(0, ControlCenterTiles.layout.rows * (panel.tileHeight + panel.tileSpacing) - panel.tileSpacing)
                    Behavior on height { NumberAnimation { duration: Theme.dur(160); easing.type: Easing.OutCubic } }
                    // Over the "Add tiles" section, which a dragged tile
                    // can be pulled across.
                    z: 1
                    readonly property real stepX: panel.tileUnit + panel.tileSpacing
                    readonly property real stepY: panel.tileHeight + panel.tileSpacing
                    // The tile being dragged, "" for none.
                    property string dragId: ""
                    // It's past the grid, over "Add tiles": dropping it
                    // there removes it.
                    property bool dragOut: false
                    // Grid y below which the pointer counts as over "Add
                    // tiles". Moves down when a tile dragged in from there
                    // opens a new row, and back up when it leaves -- so
                    // crossing it doesn't flip in and out.
                    readonly property real dropLimit: spareSection.y - tileGrid.y

                    // Where the dragged tile will land: the others already
                    // make room for it there while it follows the pointer.
                    Rectangle {
                        readonly property var cell: tileGrid.dragId !== "" ? ControlCenterTiles.layout.pos[tileGrid.dragId] : undefined
                        visible: !!cell
                        x: cell ? cell.c * tileGrid.stepX : 0
                        y: cell ? cell.r * tileGrid.stepY : 0
                        width: cell ? cell.w * panel.tileUnit + (cell.w - 1) * panel.tileSpacing : 0
                        height: cell ? cell.h * panel.tileHeight + (cell.h - 1) * panel.tileSpacing : 0
                        radius: Theme.controlRadius
                        color: "transparent"
                        border.color: Theme.accent
                        border.width: 1
                        opacity: 0.6
                        Behavior on x { NumberAnimation { duration: Theme.dur(160); easing.type: Easing.OutCubic } }
                        Behavior on y { NumberAnimation { duration: Theme.dur(160); easing.type: Easing.OutCubic } }
                        Behavior on width { NumberAnimation { duration: Theme.dur(160); easing.type: Easing.OutCubic } }
                        Behavior on height { NumberAnimation { duration: Theme.dur(160); easing.type: Easing.OutCubic } }
                    }

                    Repeater {
                        id: tileRepeater
                        model: ControlCenterTiles.model

                        delegate: Item {
                            id: tile
                            required property string tileId
                            readonly property var cell: ControlCenterTiles.layout.pos[tile.tileId] || { r: 0, c: 0, w: 1, h: 1 }
                            // What this tile shows at its size (panel.tileView).
                            readonly property var info: panel.tileView(tile.tileId, tile.cell.w, tile.cell.h)
                            readonly property bool small: tile.cell.w === 1
                            readonly property bool tall: tile.cell.h === 2
                            // One-row tiles are name + status only (every tile is
                            // 2x1 now, see ControlCenterTiles); controls stay
                            // on the tile's page.
                            readonly property Component control: tile.tall ? tile.info.control : null
                            readonly property Component body: tile.tall ? tile.info.body : null
                            // 1 row: the control under a title line (with
                            // `tag` on its right), or beside the header.
                            readonly property bool lowered: !tile.small && (tile.tileId === "sound" || tile.tileId === "micmute")
                            readonly property bool inlineNarrow: !tile.tall && !!tile.control && tile.info.under
                            readonly property bool inlineWide: !tile.tall && !!tile.control && !tile.info.under
                            readonly property bool partsShown: tile.tall ? !!(tile.body || tile.control) : !!tile.control
                            readonly property string subText: tile.info.sub
                            readonly property string detail: tile.tall ? tile.info.detail : ""
                            // Chevron strip: tiles whose tap doesn't already open their page.
                            readonly property bool hasMore: !tile.small && tile.info.more !== "" && !tile.info.opens
                            // Where the inline control starts: the same column
                            // in every tile of a width, past the longest label
                            // that gets one there ("When lid closes" at 4 wide,
                            // "Night Light" at 3 -- underAt3 go under).
                            // A narrow readout (`besideWidth`) sits at the right instead.
                            readonly property real inlineX: tile.info.besideWidth
                                ? tile.width - (tile.hasMore ? 38 : 14) - tile.info.besideWidth
                                : 52 + (tile.cell.w >= 4 ? 112 : 90)
                            readonly property bool resizing: rightEdge.pressed || bottomEdge.pressed || corner.pressed
                            readonly property bool dragging: tile.held || tile.resizing

                            // Dragged: the tile follows the pointer (dragX/Y)
                            // instead of its cell, then glides into the cell
                            // on release (settle). Not a Behavior toggled by
                            // `held`: whether it is re-enabled before or after
                            // x jumps back to the cell isn't defined.
                            property bool held: false
                            readonly property bool floating: tile.held || settle.running
                            property real dragX: 0
                            property real dragY: 0
                            property real grabX: 0
                            property real grabY: 0
                            // Cell the tile had when a resize started; sizes
                            // are measured from it, not from the tile's
                            // current (possibly moving) position.
                            property var resizeFrom: null

                            readonly property real cellX: tile.cell.c * tileGrid.stepX
                            readonly property real cellY: tile.cell.r * tileGrid.stepY
                            x: tile.floating ? tile.dragX : tile.cellX
                            y: tile.floating ? tile.dragY : tile.cellY
                            width: tile.cell.w * panel.tileUnit + (tile.cell.w - 1) * panel.tileSpacing
                            height: tile.cell.h * panel.tileHeight + (tile.cell.h - 1) * panel.tileSpacing
                            z: tile.floating ? 10 : tile.resizing ? 5 : 0
                            Behavior on x { enabled: !tile.floating; NumberAnimation { duration: Theme.dur(160); easing.type: Easing.OutCubic } }
                            Behavior on y { enabled: !tile.floating; NumberAnimation { duration: Theme.dur(160); easing.type: Easing.OutCubic } }
                            Behavior on width { NumberAnimation { duration: Theme.dur(160); easing.type: Easing.OutCubic } }
                            Behavior on height { NumberAnimation { duration: Theme.dur(160); easing.type: Easing.OutCubic } }

                            property alias settle: settle
                            ParallelAnimation {
                                id: settle
                                NumberAnimation { target: tile; property: "dragX"; to: tile.cellX; duration: Theme.dur(180); easing.type: Easing.OutCubic }
                                NumberAnimation { target: tile; property: "dragY"; to: tile.cellY; duration: Theme.dur(180); easing.type: Easing.OutCubic }
                            }

                            function startDrag(mx, my) {
                                settle.stop()
                                tile.dragX = tile.x
                                tile.dragY = tile.y
                                tile.grabX = mx
                                tile.grabY = my
                                tile.held = true
                                tileGrid.dragId = tile.tileId
                            }
                            // `item`/(mx, my): the pointer, in any item's
                            // coordinates -- a tile dragged in from "Add
                            // tiles" is driven by that spare's MouseArea.
                            function dragTo(item, mx, my) {
                                const p = item.mapToItem(tileGrid, mx, my)
                                tileGrid.dragOut = p.y > tileGrid.dropLimit
                                tile.dragX = Math.max(0, Math.min(tileGrid.width - tile.width, p.x - tile.grabX))
                                tile.dragY = tileGrid.dragOut ? p.y - tile.grabY : Math.max(0, Math.min(tileGrid.height, p.y - tile.grabY))
                                if (tileGrid.dragOut) return
                                const to = ControlCenterTiles.nearestIndex(tile.tileId, tile.cell.w, tile.cell.h,
                                    tile.dragY / tileGrid.stepY, tile.dragX / tileGrid.stepX,
                                    tileGrid.stepY / tileGrid.stepX, 0.2)
                                ControlCenterTiles.move(tile.tileId, to)
                            }
                            // Settle starts before `held` drops so `floating`
                            // never goes false in between (that would start
                            // the x/y Behavior towards the cell).
                            function endDrag() {
                                if (!tile.held) return
                                const out = tileGrid.dragOut
                                if (!out) settle.restart()
                                tile.held = false
                                tileGrid.dragOut = false
                                if (tileGrid.dragId === tile.tileId) tileGrid.dragId = ""
                                // Later: this destroys the delegate whose
                                // MouseArea is still in its release handler.
                                if (out) { const id = tile.tileId; Qt.callLater(() => ControlCenterTiles.remove(id)) }
                            }
                            Connections {
                                target: panel
                                function onEditingChanged() { if (!panel.editing) tile.endDrag() }
                            }

                            // Resize from an edge: the size that puts the
                            // tile's edge nearest the pointer (snaps once the
                            // pointer is past half a cell), measured from the
                            // cell the tile started in. Wider than the columns
                            // right of that cell isn't offered -- drag the tile
                            // further left first.
                            function resizeTo(item, mx, my, horizontal, vertical) {
                                const from = tile.resizeFrom || tile.cell
                                const p = item.mapToItem(tileGrid, mx, my)
                                const w = horizontal ? Math.round((p.x - from.c * tileGrid.stepX + panel.tileSpacing) / tileGrid.stepX) : tile.cell.w
                                const h = vertical ? Math.round((p.y - from.r * tileGrid.stepY + panel.tileSpacing) / tileGrid.stepY) : tile.cell.h
                                ControlCenterTiles.resizeAt(tile.tileId,
                                    Math.max(1, Math.min(ControlCenterTiles.columns - from.c, w)),
                                    Math.max(1, Math.min(ControlCenterTiles.maxRows, h)), from.r, from.c)
                            }
                            function startResize() { tile.resizeFrom = { r: tile.cell.r, c: tile.cell.c } }

                            Rectangle {
                                id: face
                                anchors.fill: parent
                                radius: Theme.tileRadius
                                // Grows while dragged in edit mode, dips on
                                // a press otherwise; faded while it's over
                                // "Add tiles" (dropping removes it).
                                scale: tile.dragging ? 1.03 : tapArea.pressed ? 0.96 : 1
                                opacity: tile.held && tileGrid.dragOut ? 0.5 : 1
                                Behavior on opacity { NumberAnimation { duration: 120 } }
                                Behavior on scale { NumberAnimation { duration: Theme.dur(120) } }
                                // Pro look: on = activeFill with dark text; off =
                                // just a hairline (controlBorder), filled only
                                // on hover. The accent ring is kept for edit
                                // mode and a switch that's still working.
                                color: tile.info.active ? (tapArea.containsMouse && !panel.editing ? Theme.activeFillHover : Theme.activeFill)
                                    : (tapArea.containsMouse && !panel.editing) || tile.dragging ? Theme.hoverFill : "transparent"
                                border.color: tile.info.busy || panel.editing ? Theme.accent : Theme.controlBorder
                                border.width: tile.info.active && !tile.info.busy && !panel.editing ? 0 : 1

                                MouseArea {
                                    id: tapArea
                                    anchors.fill: parent
                                    enabled: !panel.editing
                                    hoverEnabled: true
                                    acceptedButtons: Qt.LeftButton | Qt.RightButton
                                    cursorShape: Qt.PointingHandCursor
                                    pressAndHoldInterval: 450
                                    property bool held: false
                                    onPressed: tapArea.held = false
                                    onPressAndHold: {
                                        tapArea.held = true
                                        if (tile.info.more) root.openPopup(tile.info.more)
                                    }
                                    onWheel: (wheel) => panel.tileWheel(tile.tileId, wheel)
                                    onClicked: (mouse) => {
                                        if (tapArea.held) return
                                        if (mouse.button === Qt.RightButton) { if (tile.info.more) root.openPopup(tile.info.more) }
                                        else panel.tileToggle(tile.tileId)
                                    }
                                }
                                // Enter = tap, Shift+Enter = its page (the
                                // chevron / right-click). Not in edit mode:
                                // that's pointer-only.
                                KeyFocus {
                                    nav: root.keyNav
                                    keyEnabled: !panel.editing
                                    name: tile.info.title || tile.info.label || tile.tileId
                                    description: tile.info.sub || ""
                                    checkable: !tile.info.opens
                                    checked: !!tile.info.active
                                    activate: () => panel.tileToggle(tile.tileId)
                                    openPage: tile.info.more ? () => root.openPopup(tile.info.more) : null
                                }

                                // Top row: the whole tile when 1 row tall.
                                Item {
                                    id: head
                                    // 2x1 with a control under the label: the
                                    // pair sat high (more space under the
                                    // slider than over the label) -- nudged
                                    // down to center the pair. 2 rows with
                                    // nothing under it: centered, as is the
                                    // 1-wide icon/label/status stack; with
                                    // something, a shorter header (the body
                                    // below starts at 54 either way).
                                    // Sound/Mic (a lone slider under the
                                    // label) sit lower still: `lowered`.
                                    y: tile.inlineNarrow ? (tile.lowered ? 8 : 3)
                                        : tile.small && tile.tall ? Math.max(0, (tile.height - 74 - smallSub.height) / 2)
                                        : tile.tall && !tile.partsShown && tile.detail === "" ? (tile.height - panel.tileHeight) / 2
                                        : tile.tall && !tile.small && tile.lowered ? 7 : 0
                                    width: parent.width
                                    height: tile.inlineNarrow ? 30 : tile.tall && !tile.small && (tile.partsShown || tile.detail !== "") ? 54 : panel.tileHeight

                                    // HeaderIcon sizes by measured ink, so
                                    // every icon -- and swaps like mic/mic-off
                                    // -- comes out the same size.
                                    // Wide tiles: centered in a fixed 30px slot
                                    // (the ink-width cap) so wide glyphs like
                                    // HDR don't run into the label, and labels
                                    // line up across tiles.
                                    // Badge behind the icon (controlRadius corners, like the chips), only while on
                                    // (a dark tint on activeFill); off tiles show the
                                    // plain icon, fewer shapes on the card.
                                    Rectangle {
                                        visible: !tile.small && !!tile.info.active
                                        x: 10
                                        anchors.verticalCenter: parent.verticalCenter
                                        width: 32
                                        height: 32
                                        radius: Theme.controlRadius
                                        color: Qt.rgba(0, 0, 0, 0.14)
                                    }
                                    HeaderIcon {
                                        x: tile.small ? (parent.width - width) / 2 : 10 + (32 - width) / 2
                                        anchors.verticalCenterOffset: tile.small ? -9 : 0
                                        glyph: tile.info.glyph
                                        inkHeight: tile.small ? 19 : 15
                                        // Width capped at ~1.3x the height so
                                        // wide-and-short glyphs (gamepad)
                                        // don't read bigger than the rest --
                                        // a little more for HDR's mountains,
                                        // flatter still, or they'd shrink to
                                        // a sliver.
                                        inkWidth: (tile.info.glyph === "\u{f02f5}" ? 28 : 24) * (tile.small ? 1 : 0.8)
                                        color: tile.info.active ? Theme.activeText : Theme.textMuted
                                        opacity: tile.info.busy ? 0.5 : 1
                                        SequentialAnimation on opacity {
                                            running: !!tile.info.busy
                                            loops: Animation.Infinite
                                            NumberAnimation { from: 1; to: 0.35; duration: 500 }
                                            NumberAnimation { from: 0.35; to: 1; duration: 500 }
                                        }
                                    }
                                    Text {
                                        visible: tile.small
                                        anchors.left: parent.left
                                        anchors.right: parent.right
                                        anchors.bottom: parent.bottom
                                        anchors.bottomMargin: 9
                                        anchors.leftMargin: 4
                                        anchors.rightMargin: 4
                                        horizontalAlignment: Text.AlignHCenter
                                        // 1x2: the lines below carry the specifics.
                                        text: tile.tall ? tile.info.label : (tile.info.short || tile.info.label)
                                        elide: Text.ElideRight
                                        color: tile.info.active ? Theme.activeText : Theme.textMuted
                                        font.family: Theme.uiFontFamily
                                        font.pixelSize: Theme.fontSize - 2
                                    }
                                    Column {
                                        visible: !tile.small
                                        x: 52
                                        // Up to the inline control (3+ wide;
                                        // not a sibling, so no anchor) or the
                                        // chevron strip (or edit mode's badge).
                                        width: (tile.inlineWide ? inlineExtra.x - 10
                                            : moreStrip.visible ? moreStrip.x // the strip has its own margin round the chevron
                                            : head.width - (panel.editing ? 26 : 0) - 6) - 52
                                            - (tagText.visible ? tagText.width + 8 : 0)
                                        anchors.verticalCenter: parent.verticalCenter
                                        spacing: 2
                                        // titleTail: a short muted note after
                                        // the title (Wi-Fi's band); the title
                                        // elides first.
                                        Row {
                                            width: parent.width
                                            spacing: 6
                                            Text {
                                                id: titleText
                                                width: Math.min(implicitWidth, parent.width - (titleTailText.visible ? titleTailText.implicitWidth + parent.spacing : 0))
                                                text: tile.info.title
                                                elide: Text.ElideRight
                                                color: tile.info.active ? Theme.activeText : Theme.text
                                                font.family: Theme.uiFontFamily
                                                font.pixelSize: Theme.fontSize
                                                font.bold: true
                                            }
                                            Text {
                                                id: titleTailText
                                                visible: text !== ""
                                                // Centred, not on the baseline: the
                                                // smaller text sat low beside the title.
                                                anchors.verticalCenter: titleText.verticalCenter
                                                text: tile.info.titleTail || ""
                                                color: tile.info.active ? Theme.activeTextMuted : Theme.textMuted
                                                font.family: Theme.uiFontFamily
                                                font.pixelSize: Theme.fontSize - 2
                                            }
                                        }
                                        // subTail: kept whole after the
                                        // status (a device's battery level).
                                        Row {
                                            visible: !tile.inlineNarrow && tile.subText !== ""
                                            width: parent.width
                                            spacing: 6
                                            Text {
                                                width: Math.min(implicitWidth, parent.width - (subTailText.visible ? subTailText.implicitWidth + parent.spacing : 0))
                                                text: tile.subText
                                                elide: Text.ElideRight
                                                color: tile.info.active ? Theme.activeTextMuted : Theme.textMuted
                                                font.family: Theme.uiFontFamily
                                                font.pixelSize: Theme.fontSize - 2
                                            }
                                            Text {
                                                id: subTailText
                                                visible: text !== ""
                                                text: tile.info.subTail || ""
                                                color: tile.info.active ? Theme.activeTextMuted : Theme.textMuted
                                                font.family: Theme.uiFontFamily
                                                font.pixelSize: Theme.fontSize - 2
                                            }
                                        }
                                    }
                                    // A short status on the title line when the
                                    // control took the status line's place.
                                    // The title keeps its room; the tag shows
                                    // only if it fits whole.
                                    Text {
                                        id: tagText
                                        readonly property real room: (moreStrip.visible ? moreStrip.x - 4 : head.width - (panel.editing ? 30 : 14))
                                            - 52 - titleText.implicitWidth - 10
                                        visible: tile.inlineNarrow && tile.info.tag !== "" && room >= implicitWidth
                                        anchors.right: moreStrip.visible ? moreStrip.left : parent.right
                                        anchors.rightMargin: moreStrip.visible ? 4 : (panel.editing ? 30 : 14)
                                        anchors.verticalCenter: parent.verticalCenter
                                        width: Math.min(implicitWidth, room)
                                        horizontalAlignment: Text.AlignRight
                                        elide: Text.ElideRight
                                        text: tile.info.tag
                                        color: tile.info.active ? Theme.activeTextMuted : Theme.textMuted
                                        font.family: Theme.uiFontFamily
                                        font.pixelSize: Theme.fontSize - 2
                                    }
                                    // Kept (empty) in edit mode, so the label
                                    // and controls don't shift under the badge.
                                    Rectangle {
                                        id: moreStrip
                                        visible: tile.hasMore
                                        anchors.right: parent.right
                                        anchors.top: parent.top
                                        anchors.bottom: parent.bottom
                                        anchors.margins: 1
                                        width: 30
                                        radius: Theme.controlRadius
                                        color: moreArea.containsMouse ? Theme.hoverFill : "transparent"
                                        Text {
                                            visible: !panel.editing
                                            anchors.centerIn: parent
                                            text: "" // nf-fa-chevron_right
                                            color: tile.info.active ? Theme.activeText : moreArea.containsMouse ? Theme.text : Theme.textMuted
                                            font.family: Theme.fontFamily
                                            font.pixelSize: Theme.fontSize - 3
                                        }
                                        MouseArea {
                                            id: moreArea
                                            enabled: !panel.editing
                                            anchors.fill: parent
                                            hoverEnabled: true
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: root.openPopup(tile.info.more)
                                        }
                                    }
                                }

                                // 1 column x 2 rows: status under the label,
                                // a line per " · " part.
                                Text {
                                    id: smallSub
                                    visible: tile.small && tile.tall
                                    anchors.top: head.bottom
                                    anchors.left: parent.left
                                    anchors.right: parent.right
                                    anchors.margins: 6
                                    anchors.topMargin: -4
                                    horizontalAlignment: Text.AlignHCenter
                                    wrapMode: Text.WordWrap
                                    maximumLineCount: 3
                                    elide: Text.ElideRight
                                    text: tile.info.lines.join("\n")
                                    color: tile.info.active ? Theme.activeTextMuted : Theme.textMuted
                                    font.family: Theme.uiFontFamily
                                    font.pixelSize: Theme.fontSize - 3
                                }

                                // 1 row, 2+ columns: the control under (2
                                // wide) or beside (3+ wide) the label, or the
                                // meter beside it.
                                Loader {
                                    id: inlineExtra
                                    active: tile.inlineNarrow || tile.inlineWide
                                    sourceComponent: tile.control
                                    // Read by the components, which adapt to the tile.
                                    property int cols: tile.cell.w
                                    property bool tall: false
                                    enabled: !panel.editing
                                    x: tile.inlineWide ? tile.inlineX : 14
                                    // Clear of edit mode's resize grip.
                                    width: (tile.inlineWide && moreStrip.visible ? moreStrip.x - 8 : parent.width - (panel.editing ? 24 : 14)) - x
                                    y: tile.inlineWide ? (parent.height - height) / 2 : tile.lowered ? 35 : 33
                                    height: tile.inlineWide ? 28 : 24
                                }

                                // 2+ columns x 2 rows: the body, or the
                                // detail line over the control, centered
                                // under the header.
                                Item {
                                    visible: tile.tall && !tile.small
                                    anchors.top: parent.top
                                    anchors.topMargin: 54
                                    anchors.left: parent.left
                                    anchors.right: parent.right
                                    anchors.bottom: parent.bottom
                                    anchors.leftMargin: 14
                                    // Clear of edit mode's resize grip.
                                    anchors.rightMargin: panel.editing ? 24 : 14
                                    anchors.bottomMargin: 10
                                    enabled: !panel.editing
                                    Loader {
                                        active: !!tile.body
                                        anchors.fill: parent
                                        sourceComponent: tile.body
                                        property int cols: tile.cell.w
                                        property bool tall: true
                                    }
                                    Column {
                                        visible: !tile.body
                                        width: parent.width
                                        anchors.verticalCenter: parent.verticalCenter
                                        spacing: 6
                                        Text {
                                            visible: tile.detail !== ""
                                            width: parent.width
                                            elide: Text.ElideRight
                                            text: tile.detail
                                            color: tile.info.active ? Theme.activeTextMuted : Theme.textMuted
                                            font.family: Theme.uiFontFamily
                                            font.pixelSize: Theme.fontSize - 2
                                        }
                                        // A slider alone gets its label/value row.
                                        Loader {
                                            active: !tile.body && !!tile.control
                                            visible: active
                                            width: parent.width
                                            height: tile.detail !== "" ? Theme.controlHeight : 40
                                            sourceComponent: tile.control
                                            property int cols: tile.cell.w
                                            property bool tall: true
                                        }
                                    }
                                }

                                // Edit mode: the tile body drags (reorders
                                // live while the pointer crosses other
                                // tiles); edges/corner resize.
                                MouseArea {
                                    id: editArea
                                    anchors.fill: parent
                                    enabled: panel.editing
                                    preventStealing: true
                                    cursorShape: pressed ? Qt.ClosedHandCursor : Qt.OpenHandCursor
                                    onPressed: (mouse) => {
                                        const p = editArea.mapToItem(tile, mouse.x, mouse.y)
                                        tile.startDrag(p.x, p.y)
                                    }
                                    onPositionChanged: (mouse) => { if (tile.held) tile.dragTo(editArea, mouse.x, mouse.y) }
                                    onReleased: tile.endDrag()
                                    onCanceled: tile.endDrag()
                                }
                                MouseArea {
                                    id: rightEdge
                                    enabled: panel.editing && ControlCenterTiles.resizable(tile.tileId)
                                    anchors.right: parent.right
                                    anchors.top: parent.top
                                    anchors.bottom: parent.bottom
                                    anchors.rightMargin: -4
                                    width: 12
                                    preventStealing: true
                                    cursorShape: Qt.SizeHorCursor
                                    onPressed: tile.startResize()
                                    onPositionChanged: (mouse) => { if (pressed) tile.resizeTo(rightEdge, mouse.x, mouse.y, true, false) }
                                }
                                MouseArea {
                                    id: bottomEdge
                                    enabled: panel.editing && ControlCenterTiles.resizable(tile.tileId)
                                    anchors.left: parent.left
                                    anchors.right: parent.right
                                    anchors.bottom: parent.bottom
                                    anchors.bottomMargin: -4
                                    height: 12
                                    preventStealing: true
                                    cursorShape: Qt.SizeVerCursor
                                    onPressed: tile.startResize()
                                    onPositionChanged: (mouse) => { if (pressed) tile.resizeTo(bottomEdge, mouse.x, mouse.y, false, true) }
                                }
                                MouseArea {
                                    id: corner
                                    enabled: panel.editing && ControlCenterTiles.resizable(tile.tileId)
                                    anchors.right: parent.right
                                    anchors.bottom: parent.bottom
                                    anchors.rightMargin: -4
                                    anchors.bottomMargin: -4
                                    width: 18
                                    height: 18
                                    preventStealing: true
                                    cursorShape: Qt.SizeFDiagCursor
                                    onPressed: tile.startResize()
                                    onPositionChanged: (mouse) => { if (pressed) tile.resizeTo(corner, mouse.x, mouse.y, true, true) }
                                }
                                // Corner grip, so the resize handle is visible.
                                // Tucked into the corner, under the baseline of
                                // a 1-wide tile's label.
                                Rectangle {
                                    visible: corner.enabled
                                    anchors.right: parent.right
                                    anchors.bottom: parent.bottom
                                    anchors.margins: 3
                                    width: 8
                                    height: 8
                                    radius: 3
                                    color: corner.containsMouse || corner.pressed ? Theme.accentHover : Theme.accent
                                    opacity: 0.8
                                }

                                EditBadge {
                                    visible: panel.editing
                                    anchors.right: parent.right
                                    anchors.top: parent.top
                                    anchors.margins: 4
                                    glyph: "\u{f0374}" // nf-md-minus
                                    onClicked: ControlCenterTiles.remove(tile.tileId)
                                }
                            }
                        }
                    }
                }

                // Edit mode: spare tiles to add -- click, or drag one into
                // the grid. A grid tile dragged down here is removed.
                Column {
                    id: spareSection
                    visible: panel.editing
                    width: parent.width
                    spacing: 8
                    // While a spare is dragged its list stays as it was:
                    // adding the tile changes `unused`, and the Repeater
                    // would rebuild the very delegate holding the drag.
                    property bool frozen: false
                    property var frozenIds: []

                    Text {
                        text: tileGrid.dragOut ? "Release to remove"
                            : ControlCenterTiles.unused.length > 0 ? "Add tiles" : "All tiles are in use"
                        color: Theme.textMuted
                        font.family: Theme.uiFontFamily
                        font.pixelSize: Theme.fontSize - 2
                    }
                    Flow {
                        width: parent.width
                        spacing: panel.tileSpacing
                        Repeater {
                            model: spareSection.frozen ? spareSection.frozenIds : ControlCenterTiles.unused
                            delegate: Rectangle {
                                id: spare
                                required property string modelData
                                readonly property var info: panel.tileInfo(spare.modelData)
                                // Dragged past the threshold; inGrid: the
                                // tile is in the grid (its own delegate
                                // follows the pointer, this one hides).
                                property bool dragging: false
                                property bool inGrid: false
                                // Press point: in the spare (= grab offset)
                                // and in the Flow, which the Translate below
                                // doesn't move -- local mouse coordinates do
                                // move with it, so they can't measure the drag.
                                property real pressX: 0
                                property real pressY: 0
                                property point pressAt: Qt.point(0, 0)
                                width: panel.tileUnit
                                height: panel.tileHeight
                                radius: Theme.controlRadius
                                z: spare.dragging ? 10 : 0
                                opacity: spare.inGrid ? 0 : 1
                                color: spare.dragging ? Theme.controlFill : spareArea.containsMouse ? Theme.hoverFill : "transparent"
                                transform: Translate { id: spareShift }

                                function gridTile() {
                                    const i = ControlCenterTiles.indexOf(spare.modelData)
                                    return i === -1 ? null : tileRepeater.itemAt(i)
                                }
                                function dragTo(mx, my) {
                                    const p = spareArea.mapToItem(tileGrid, mx, my)
                                    const over = p.y <= tileGrid.dropLimit
                                    if (over && !spare.inGrid) {
                                        ControlCenterTiles.add(spare.modelData)
                                        const t = spare.gridTile()
                                        if (!t) return
                                        spare.inGrid = true
                                        t.settle.stop()
                                        t.grabX = spare.pressX
                                        t.grabY = spare.pressY
                                        t.held = true
                                        tileGrid.dragId = spare.modelData
                                    } else if (!over && spare.inGrid) {
                                        const t = spare.gridTile()
                                        if (t) t.held = false
                                        tileGrid.dragId = ""
                                        tileGrid.dragOut = false
                                        spare.inGrid = false
                                        ControlCenterTiles.remove(spare.modelData)
                                    }
                                    if (spare.inGrid) {
                                        const t = spare.gridTile()
                                        if (t) t.dragTo(spareArea, mx, my)
                                    }
                                    const q = spareArea.mapToItem(spare.parent, mx, my)
                                    spareShift.x = q.x - spare.pressAt.x
                                    spareShift.y = q.y - spare.pressAt.y
                                }
                                function finish(drop) {
                                    if (spare.inGrid) {
                                        const t = spare.gridTile()
                                        if (t) { if (drop) t.endDrag(); else t.held = false }
                                        tileGrid.dragId = ""
                                        if (!drop) ControlCenterTiles.remove(spare.modelData)
                                    }
                                    spare.dragging = false
                                    spare.inGrid = false
                                    spareShift.x = 0
                                    spareShift.y = 0
                                    // Later: unfreezing rebuilds this delegate.
                                    Qt.callLater(() => { spareSection.frozen = false })
                                }
                                border.color: Theme.surfaceBorder
                                border.width: 1
                                HeaderIcon {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    anchors.verticalCenterOffset: -9
                                    glyph: spare.info.glyph
                                    inkHeight: 17
                                    inkWidth: spare.info.glyph === "\u{f02f5}" ? 26 : 22
                                    color: Theme.textMuted
                                }
                                Text {
                                    anchors.left: parent.left
                                    anchors.right: parent.right
                                    anchors.bottom: parent.bottom
                                    anchors.bottomMargin: 9
                                    anchors.leftMargin: 4
                                    anchors.rightMargin: 4
                                    horizontalAlignment: Text.AlignHCenter
                                    text: spare.info.label
                                    elide: Text.ElideRight
                                    color: Theme.textMuted
                                    font.family: Theme.uiFontFamily
                                    font.pixelSize: Theme.fontSize - 2
                                }
                                EditBadge {
                                    anchors.right: parent.right
                                    anchors.top: parent.top
                                    anchors.margins: 4
                                    glyph: "\u{f0415}" // nf-md-plus
                                    onClicked: ControlCenterTiles.add(spare.modelData)
                                }
                                MouseArea {
                                    id: spareArea
                                    anchors.fill: parent
                                    z: -1
                                    hoverEnabled: true
                                    preventStealing: true
                                    cursorShape: spare.dragging ? Qt.ClosedHandCursor : Qt.PointingHandCursor
                                    onPressed: (mouse) => {
                                        spare.pressX = mouse.x
                                        spare.pressY = mouse.y
                                        spare.pressAt = spareArea.mapToItem(spare.parent, mouse.x, mouse.y)
                                        spareSection.frozenIds = ControlCenterTiles.unused.slice()
                                        spareSection.frozen = true
                                    }
                                    onPositionChanged: (mouse) => {
                                        if (!pressed) return
                                        const q = spareArea.mapToItem(spare.parent, mouse.x, mouse.y)
                                        if (!spare.dragging && Math.hypot(q.x - spare.pressAt.x, q.y - spare.pressAt.y) < 6) return
                                        spare.dragging = true
                                        spare.dragTo(mouse.x, mouse.y)
                                    }
                                    onReleased: {
                                        const click = !spare.dragging
                                        spare.finish(true)
                                        if (click) ControlCenterTiles.add(spare.modelData)
                                    }
                                    onCanceled: spare.finish(false)
                                }
                            }
                        }
                    }
                }

                // Everything below the tiles; hidden while editing them.
                Column {
                    id: belowTiles
                    visible: !panel.editing
                    width: parent.width
                    spacing: Theme.sectionSpacing

                    // Levels
                    Column {
                        width: parent.width
                        spacing: 8

                        SliderRow {
                            id: volumeRow
                            width: parent.width
                            maxValue: 1.5
                            rangeFollowsValue: true
                            glyph: vol.icon()
                            glyphScale: vol.iconScale()
                            dim: !!(root.sink && root.sink.audio && root.sink.audio.muted)
                            value: root.sink && root.sink.audio ? root.sink.audio.volume : 0
                            onGlyphClicked: if (root.sink && root.sink.audio) root.sink.audio.muted = !root.sink.audio.muted
                            onMoved: (v) => { if (root.sink && root.sink.audio) root.sink.audio.volume = v }
                            onMore: root.openPopup("qs-audio")
                            // ←/→ 5%, Enter mutes, Shift+Enter = Sound page.
                            KeyFocus {
                                nav: root.keyNav
                                role: Accessible.Slider
                                name: "Volume"
                                description: Math.round(volumeRow.value * 100) + "%" + (volumeRow.dim ? ", muted" : "")
                                adjust: (d) => volumeRow.moved(Math.max(0, Math.min(volumeRow.maxValue, volumeRow.value + d * 0.05)))
                                activate: () => volumeRow.glyphClicked()
                                openPage: () => volumeRow.more()
                            }
                        }
                        SliderRow {
                            id: brightnessRow
                            width: parent.width
                            // The laptop backlight, else every DDC/CI monitor
                            // as one level (Displays.setDdcBrightness).
                            visible: panel.hasBacklight || Displays.hasDdc
                            glyph: "\u{f00e0}" // nf-md-brightness_6
                            value: panel.hasBacklight
                                ? (panel.pendingBacklight >= 0 ? panel.pendingBacklight / 100 : panel.backlight)
                                : Math.max(0, Displays.ddcBrightness)
                            onMoved: (v) => panel.hasBacklight ? panel.setBacklight(v) : Displays.setDdcBrightness(v)
                            onMore: root.openPopup("qs-display")
                            KeyFocus {
                                nav: root.keyNav
                                role: Accessible.Slider
                                name: "Brightness"
                                description: Math.round(brightnessRow.value * 100) + "%"
                                adjust: (d) => brightnessRow.moved(Math.max(0.01, Math.min(1, brightnessRow.value + d * 0.05)))
                                openPage: () => brightnessRow.more()
                            }
                        }
                    }

                    // Everything making sound, as one list: each player and
                    // each app with a stream, one card with its own fader,
                    // the first as a banner when it has a cover. Its height is
                    // panel.mediaListHeight; more than fit scroll. Shown in
                    // the Now playing card (mediaHolder), not on this page.
                    Item {
                        id: mediaSection
                        parent: mediaHolder
                        width: parent ? parent.width : root.cardWidth
                        height: nowPlayingLabel.implicitHeight + 6 + panel.mediaListHeight
                        readonly property int sourceCount: root.players.length + root.streamOnlyNames.length

                        SectionLabel {
                            id: nowPlayingLabel
                            text: parent.sourceCount > 1 ? "Now playing · " + parent.sourceCount + " sources" : "Now playing"
                        }
                        Text {
                            id: pauseAll
                            readonly property var playing: root.players.filter(p => p.isPlaying)
                            visible: pauseAll.playing.length > 1
                            anchors.right: parent.right
                            text: "Pause all"
                            font.family: Theme.uiFontFamily
                            font.pixelSize: Theme.fontSize - 2
                            color: pauseAllArea.containsMouse ? Theme.text : Theme.accent
                            MouseArea {
                                id: pauseAllArea
                                anchors.fill: parent
                                anchors.margins: -4
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: { for (const p of pauseAll.playing) if (p.canPause) p.pause() }
                            }
                        }
                        // Lyrics under the lead (LyricsView in its slot) on or
                        // off, LyricsSettings.shown; while on, what the lookup found.
                        Text {
                            id: lyricsLink
                            readonly property var lead: root.players.length > 0 ? root.players[0] : null
                            readonly property var entry: Lyrics.entry(Lyrics.keyFor(lyricsLink.lead))
                            readonly property string status: lyricsLink.entry ? lyricsLink.entry.status : ""
                            readonly property bool note: LyricsSettings.shown && !Lyrics.hasLyrics(lyricsLink.entry)
                            visible: !!lyricsLink.lead && !!lyricsLink.lead.trackTitle
                            anchors.right: pauseAll.visible ? pauseAll.left : parent.right
                            anchors.rightMargin: pauseAll.visible ? 14 : 0
                            text: !LyricsSettings.shown ? "Show lyrics"
                                : lyricsLink.status === "loading" || lyricsLink.status === "" ? "Lyrics…"
                                : lyricsLink.status === "instrumental" ? "Instrumental"
                                : lyricsLink.status === "none" ? "No lyrics"
                                : lyricsLink.status === "error" ? "Lyrics offline"
                                : "Hide lyrics"
                            font.family: Theme.uiFontFamily
                            font.pixelSize: Theme.fontSize - 2
                            color: lyricsArea.containsMouse ? Theme.text : lyricsLink.note ? Theme.textDim : Theme.accent
                            MouseArea {
                                id: lyricsArea
                                anchors.fill: parent
                                anchors.margins: -4
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: LyricsSettings.setShown(!LyricsSettings.shown)
                            }
                        }
                        // The lead's current line on the bar (LyricsBar), on or
                        // off: LyricsSettings.ticker, also in Settings > Sound.
                        Text {
                            id: barLyricsLink
                            visible: lyricsLink.visible
                            anchors.right: lyricsLink.left
                            anchors.rightMargin: 14
                            text: LyricsSettings.ticker ? "Hide from bar" : "Show on bar"
                            font.family: Theme.uiFontFamily
                            font.pixelSize: Theme.fontSize - 2
                            color: barLyricsArea.containsMouse ? Theme.text : Theme.accent
                            MouseArea {
                                id: barLyricsArea
                                anchors.fill: parent
                                anchors.margins: -4
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: LyricsSettings.setTicker(!LyricsSettings.ticker)
                            }
                        }
                        Text {
                            id: noSources
                            visible: parent.sourceCount === 0
                            y: nowPlayingLabel.implicitHeight + 6
                            text: "No apps are playing"
                            color: Theme.textDim
                            font.family: Theme.uiFontFamily
                            font.pixelSize: Theme.fontSize - 1
                        }

                        Flickable {
                            y: nowPlayingLabel.implicitHeight + 6
                            width: parent.width
                            height: panel.mediaListShown
                            contentHeight: mediaStack.height
                            interactive: contentHeight > height
                            clip: true
                            boundsBehavior: Flickable.StopAtBounds

                            Item {
                                id: mediaStack
                                width: parent.width
                                // The lead's current height, from its slot.
                                property real leadHeight: 72
                                readonly property int count: root.players.length + root.streamOnlyNames.length
                                height: count === 0 ? 0 : leadHeight + (count - 1) * (72 + 6)
                                onHeightChanged: panel._fitMediaList()

                                Repeater {
                                    model: Mpris.players
                                    delegate: MediaSourceSlot {
                                        required property var modelData
                                        stack: mediaStack
                                        player: modelData
                                        app: AudioInfo.appForPlayer(modelData)
                                        rank: root.players.indexOf(modelData)
                                        artSource: rank >= 0 ? root.artFor(modelData) : ""
                                    }
                                }
                                Repeater {
                                    model: ScriptModel { values: root.streamOnlyNames }
                                    delegate: MediaSourceSlot {
                                        required property string modelData
                                        required property int index
                                        stack: mediaStack
                                        app: AudioInfo.outputGroups.find(g => g.name === modelData) || null
                                        rank: root.players.length + index
                                    }
                                }
                            }
                        }
                    }
                }

            }

            // The footer, pinned to the bottom edge of the page (the page
            // takes its host's full height, see panel.height): the version
            // line, then the battery, the icon switches and edit / lock /
            // power.
            Column {
                id: footerColumn
                anchors.bottom: parent.bottom
                anchors.bottomMargin: Theme.surfacePadding
                anchors.horizontalCenter: parent.horizontalCenter
                width: root.cardWidth
                spacing: Theme.sectionSpacing

                // surfacePadding under the line, not sectionSpacing: the Controls card's
                // system strip (SystemStrip.qml) leaves that much under its own line,
                // and the two lines continue each other across the card.
                Item {
                    width: parent.width
                    height: 1 + Theme.surfacePadding - footerColumn.spacing
                    Rectangle { width: parent.width; height: 1; color: Theme.separator }
                }

                // The deployed SichOS commit (was the Version tile), on its own
                // line above the footer row: the hash and branch, then what
                // needs a look (uncommitted live changes, pinned, behind...);
                // click for update.sh status + recent commits in a terminal.
                Item {
                    visible: !panel.editing && (SichosVersion.known || batteryChip.visible)
                    width: parent.width
                    height: versionChip.height
                    // The battery, at the right end -- above the power button.
                    FooterChip {
                        id: batteryChip
                        anchors.right: parent.right
                        visible: panel.batteryText() !== ""
                        glyph: "\u{f0079}" // nf-md-battery
                        label: panel.batteryShort()
                        highlight: root.battery && root.battery.state === UP.UPowerDeviceState.Charging
                    }
                    FooterChip {
                        id: versionChip
                        visible: SichosVersion.known
                        anchors.left: parent.left
                        glyph: "\u{f062c}"
                        label: !SichosVersion.known ? ""
                            : [SichosVersion.info.deployed.slice(0, 7) + " " + SichosVersion.name]
                                .concat(SichosVersion.flags).join(" · ")
                        highlight: SichosVersion.flags.length > 0
                        clickable: true
                        maxWidth: parent.width - (batteryChip.visible ? batteryChip.width + 6 : 0)
                        onClicked: {
                            ShellState.activePopup = ""
                            SichosVersion.openDetails()
                        }
                        KeyFocus {
                            nav: root.keyNav
                            name: "SichOS version " + versionChip.label
                            description: "Opens update status in a terminal"
                            activate: () => versionChip.clicked()
                        }
                    }
                }

                // Footer: the icon switches, then the power menu (which has
                // Lock). Edit mode's controls are in the top row.
                Item {
                    width: parent.width
                    height: Theme.controlHeight + 2

                    Row {
                        anchors.left: parent.left
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 6
                        // Quick switches as icons only (were tiles): click
                        // toggles, right-click / press-and-hold opens the page.
                        // Grouped by what they act on: audio (Mic), how the
                        // screen looks (Night Light, HDR, Opaque), focus (Game
                        // Focus), then power / session (Stay Awake, Lid).
                        Repeater {
                            model: ["micmute", "nightlight", "hdr", "opaque", "gamefocus", "awake", "lid"]
                            delegate: FooterToggle {
                                id: footerToggle
                                required property string modelData
                                tooltip: cardTip
                                info: panel.tileInfo(modelData)
                                onToggle: panel.tileToggle(modelData)
                                onMore: if (info.more) root.openPopup(info.more)
                                KeyFocus {
                                    nav: root.keyNav
                                    name: footerToggle.info.label || footerToggle.modelData
                                    description: footerToggle.info.sub || ""
                                    checkable: true
                                    checked: !!footerToggle.info.active
                                    activate: () => footerToggle.toggle()
                                    openPage: footerToggle.info.more ? () => footerToggle.more() : null
                                }
                            }
                        }
                    }
                    Row {
                        id: footerButtons
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 6
                        HeaderButton {
                            id: powerButton
                            round: true
                            tooltip: cardTip
                            tipText: "Power menu"
                            glyph: "\u{f0425}" // nf-md-power
                            onClicked: {
                                ShellState.activePopup = ""
                                Quickshell.execDetached(["quickshell", "ipc", "call", "power", "open"])
                            }
                            KeyFocus { nav: root.keyNav; name: "Power menu"; activate: () => powerButton.clicked() }
                        }
                    }
                }
            }
        }
    }

    // --- Toggle-row popups as pages (long-press/chevron on their tiles) ---
    // Own instances of the same MorphContents the toggle row uses, anchored
    // here, with the same handlers Bar.qml gives the row's toggles.
    function pageShown(id) {
        return ShellState.activePopup === id && ShellState.activePopupScreen === root.screenName
    }
    readonly property Item _hdrPage: HdrPopup {
        contentWidth: root.cardWidth
        parent: root.popupHost
        anchorItem: root
        shown: root.pageShown("qs-hdr")
        backPopupId: root.popupId
    }
    readonly property Item _sunsetPage: SunsetPopup {
        contentWidth: root.cardWidth
        parent: root.popupHost
        anchorItem: root
        shown: root.pageShown("qs-sunset")
        backPopupId: root.popupId
        active: ShellState.sunsetWarm
        scheduleFollow: ShellState.sunsetScheduleFollow
        kelvin: ShellState.sunsetKelvin
        onSetWarm: (warm) => ShellState.forceSunsetWarm(warm)
        onSetTemperature: (k) => ShellState.setSunsetKelvin(k)
        onSetScheduleFollow: (follow) => ShellState.setScheduleFollow(follow)
        onScheduleSaved: ShellState.sunsetScheduleSaved()
    }
    readonly property Item _idlePage: IdlePopup {
        contentWidth: root.cardWidth
        parent: root.popupHost
        anchorItem: root
        shown: root.pageShown("qs-idle")
        backPopupId: root.popupId
        active: ShellState.idleActive
    }
    readonly property Item _gameFocusPage: GameFocusPopup {
        contentWidth: root.cardWidth
        parent: root.popupHost
        anchorItem: root
        shown: root.pageShown("qs-gamefocus")
        backPopupId: root.popupId
    }

    // --- Wi-Fi page ---
    readonly property Item _wifiContent: WifiMenu {
        parent: root.popupHost
        anchorItem: root
        shown: ShellState.activePopup === "qs-wifi" && ShellState.activePopupScreen === root.screenName
        contentWidth: root.cardWidth
        screenName: root.screenName
        onBack: root.openPopup(root.popupId)
    }

    // --- Proton VPN page ---
    readonly property Item _vpnContent: VpnPage {
        parent: root.popupHost
        anchorItem: root
        shown: ShellState.activePopup === "qs-vpn" && ShellState.activePopupScreen === root.screenName
        contentWidth: root.cardWidth
        screenName: root.screenName
        onBack: root.openPopup(root.popupId)
    }

    // --- Folder Sync page ---
    readonly property Item _syncContent: FolderSyncPage {
        parent: root.popupHost
        anchorItem: root
        shown: ShellState.activePopup === "qs-sync" && ShellState.activePopupScreen === root.screenName
        contentWidth: root.cardWidth
        onBack: root.openPopup(root.popupId)
    }

    // --- Pen tablet page ---
    readonly property Item _tabletContent: TabletPage {
        parent: root.popupHost
        anchorItem: root
        shown: ShellState.activePopup === "qs-tablet" && ShellState.activePopupScreen === root.screenName
        contentWidth: root.cardWidth
        onBack: root.openPopup(root.popupId)
    }

    // --- Display color page (the Display page's Color row) ---
    readonly property Item _displayColorContent: DisplayColorPage {
        parent: root.popupHost
        anchorItem: root
        shown: ShellState.activePopup === "qs-display-color" && ShellState.activePopupScreen === root.screenName
        contentWidth: root.cardWidth
        onBack: root.openPopup("qs-display")
    }

    // --- Music Search page ---
    readonly property Item _musicContent: MusicSearchPage {
        parent: root.popupHost
        anchorItem: root
        shown: ShellState.activePopup === "qs-music" && ShellState.activePopupScreen === root.screenName
        contentWidth: root.cardWidth
        onBack: root.openPopup(root.popupId)
    }

    // --- Hotspot page ---
    readonly property Item _hotspotContent: HotspotPage {
        parent: root.popupHost
        anchorItem: root
        shown: ShellState.activePopup === "qs-hotspot" && ShellState.activePopupScreen === root.screenName
        contentWidth: root.cardWidth
        onBack: root.openPopup("qs-wifi")
    }

    // --- Phone page ---
    readonly property Item _phoneContent: PhonePage {
        parent: root.popupHost
        anchorItem: root
        shown: ShellState.activePopup === "qs-phone" && ShellState.activePopupScreen === root.screenName
        contentWidth: root.cardWidth
        screenName: root.screenName
        onBack: root.openPopup(root.popupId)
    }

    // --- Sound page ---
    readonly property Item _audioContent: MorphContent {
        id: audioPanel
        parent: root.popupHost
        anchorItem: root
        shown: root.audioOpen


        implicitWidth: root.cardWidth + 2 * Theme.surfacePadding
        implicitHeight: audioColumn.implicitHeight + 2 * Theme.surfacePadding
        // Only `height`, as on the Wi-Fi page: doesn't feed back into the card's size.
        height: parent ? Math.max(implicitHeight, parent.height) : implicitHeight

        Item {
            anchors.fill: parent

            Column {
                id: audioColumn
                anchors.top: parent.top
                anchors.topMargin: Theme.surfacePadding
                anchors.horizontalCenter: parent.horizontalCenter
                width: root.cardWidth
                spacing: Theme.sectionSpacing

                PageHeader {
                    title: "Sound"
                    onBack: root.openPopup(root.popupId)
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: "Advanced"
                        color: mixerArea.containsMouse ? Theme.accentHover : Theme.accent
                        font.family: Theme.uiFontFamily
                        font.pixelSize: Theme.fontSize - 1
                        MouseArea {
                            id: mixerArea
                            anchors.fill: parent
                            anchors.margins: -4
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            // See Volume.qml for why pavucontrol gets its own GTK theme.
                            onClicked: {
                                ShellState.activePopup = ""
                                Quickshell.execDetached(["env", "GTK_THEME=pavucontrol-dark", "pavucontrol"])
                            }
                        }
                    }
                }

                Column {
                    width: parent.width
                    spacing: 2
                    SectionLabel {
                        text: "Output"
                    }
                    SliderRow {
                        width: parent.width
                        hasMore: false
                        maxValue: 1.5
                        glyph: vol.icon()
                        glyphScale: vol.iconScale()
                        dim: !!(root.sink && root.sink.audio && root.sink.audio.muted)
                        value: root.sink && root.sink.audio ? root.sink.audio.volume : 0
                        onGlyphClicked: if (root.sink && root.sink.audio) root.sink.audio.muted = !root.sink.audio.muted
                        onMoved: (v) => { if (root.sink && root.sink.audio) root.sink.audio.volume = v }
                    }
                }
                Column {
                    width: parent.width
                    spacing: 6
                    Repeater {
                        model: root.sinks
                        delegate: DeviceRow {
                            input: false
                            required property var modelData
                            width: audioColumn.width
                            label: root.nodeName(modelData)
                            current: modelData === root.sink
                            onClicked: Pipewire.preferredDefaultAudioSink = modelData
                        }
                    }
                }

                Column {
                    width: parent.width
                    spacing: 2
                    SectionLabel {
                        text: "Input"
                    }
                    SliderRow {
                        width: parent.width
                        hasMore: false
                        maxValue: 1.5
                        glyph: root.source && root.source.audio && root.source.audio.muted ? "\u{f036d}" : "\u{f036c}"
                        dim: !!(root.source && root.source.audio && root.source.audio.muted)
                        value: root.source && root.source.audio ? root.source.audio.volume : 0
                        onGlyphClicked: if (root.source && root.source.audio) root.source.audio.muted = !root.source.audio.muted
                        onMoved: (v) => { if (root.source && root.source.audio) root.source.audio.volume = v }
                    }
                }
                Column {
                    width: parent.width
                    spacing: 6
                    Repeater {
                        model: root.sources
                        delegate: DeviceRow {
                            input: true
                            required property var modelData
                            width: audioColumn.width
                            label: root.nodeName(modelData)
                            current: modelData === root.source
                            onClicked: Pipewire.preferredDefaultAudioSource = modelData
                        }
                    }
                }

            }
        }
    }

        // Icon + track + percentage; the track takes clicks, drags and wheel.
    // Icon-only switch in the footer: activeFill with a dark glyph while on, a
    // hairline circle while off (Pro look).
    component FooterToggle: Rectangle {
        id: ft
        property var info: ({})
        // A CardTooltip: name and state (the switch is only a glyph), read
        // live so a click updates it under the pointer.
        property Item tooltip: null
        readonly property string tipText: (ft.info.label || "") + (ft.info.sub ? " · " + ft.info.sub : "")
        readonly property string tipHint: ft.info.more ? "Right-click for settings" : ""
        signal toggle()
        signal more()
        anchors.verticalCenter: parent ? parent.verticalCenter : undefined
        width: 28
        height: 28
        radius: Theme.controlRadius
        color: ft.info.active ? (ftArea.containsMouse ? Theme.activeFillHover : Theme.activeFill)
            : ftArea.containsMouse ? Theme.hoverFill : "transparent"
        border.color: Theme.controlBorder
        border.width: ft.info.active ? 0 : 1
        Text {
            anchors.centerIn: parent
            text: ft.info.glyph || ""
            font.family: Theme.fontFamily
            font.pixelSize: ft.info.wideGlyph ? Theme.fontSize + 8 : Theme.fontSize + 3
            color: ft.info.active ? Theme.activeText : Theme.textMuted
        }
        MouseArea {
            id: ftArea
            anchors.fill: parent
            hoverEnabled: true
            onContainsMouseChanged: if (ft.tooltip) ft.tooltip.hover(ft, containsMouse)
            acceptedButtons: Qt.LeftButton | Qt.RightButton
            cursorShape: Qt.PointingHandCursor
            pressAndHoldInterval: 450
            property bool held: false
            onPressed: ftArea.held = false
            onPressAndHold: { ftArea.held = true; ft.more() }
            onClicked: (mouse) => {
                if (ftArea.held) return
                if (mouse.button === Qt.RightButton) ft.more()
                else ft.toggle()
            }
        }
    }

    // Small status pill in the footer (battery, version).
    component FooterChip: Rectangle {
        id: chip
        property string glyph: ""
        property string label: ""
        property bool highlight: false
        property real maxWidth: 1000
        // Hover fill + pointer only when set (the version chip).
        property bool clickable: false
        signal clicked()
        anchors.verticalCenter: parent ? parent.verticalCenter : undefined
        // Same height as the footer's switches and buttons.
        height: 28
        width: chipRow.implicitWidth + 20
        radius: height / 2
        // Pro look: outlined like the footer's switches.
        color: chip.clickable && chipArea.containsMouse ? Theme.hoverFill : "transparent"
        border.color: Theme.controlBorder
        border.width: 1
        MouseArea {
            id: chipArea
            anchors.fill: parent
            enabled: chip.clickable
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: chip.clicked()
        }
        Row {
            id: chipRow
            anchors.centerIn: parent
            spacing: 4
            Text {
                id: chipGlyph
                visible: chip.glyph !== ""
                anchors.verticalCenter: parent.verticalCenter
                text: chip.glyph
                font.family: Theme.fontFamily
                font.pixelSize: Theme.fontSize - 1
                color: chip.highlight ? Theme.success : Theme.textMuted
            }
            Text {
                anchors.verticalCenter: parent.verticalCenter
                // Elided to maxWidth (the version chip's flags can run long).
                width: Math.min(implicitWidth, chip.maxWidth - 16 - (chipGlyph.visible ? chipGlyph.implicitWidth + 4 : 0))
                elide: Text.ElideRight
                text: chip.label
                font.family: Theme.uiFontFamily
                font.pixelSize: Theme.fontSize - 2
                color: chip.highlight ? Theme.success : Theme.textMuted
            }
        }
    }

    // Full-width row that opens a submenu.
    component LinkRow: Rectangle {
        id: link
        property string glyph: ""
        property string label: ""
        property string detail: ""
        signal clicked()

        height: Theme.controlHeight + 12
        radius: Theme.controlRadius
        color: linkArea.containsMouse ? Theme.hoverFill : "transparent"

        Text {
            id: linkGlyph
            anchors.left: parent.left
            anchors.leftMargin: 8
            anchors.verticalCenter: parent.verticalCenter
            width: 24
            text: link.glyph
            color: Theme.textMuted
            font.family: Theme.fontFamily
            font.pixelSize: Theme.fontSize + 6
        }
        Text {
            id: linkLabel
            anchors.left: linkGlyph.right
            anchors.leftMargin: 10
            anchors.verticalCenter: parent.verticalCenter
            text: link.label
            color: Theme.text
            font.family: Theme.uiFontFamily
            font.pixelSize: Theme.fontSize
        }
        Text {
            anchors.left: linkLabel.right
            anchors.leftMargin: 16
            anchors.right: linkArrow.left
            anchors.rightMargin: 10
            anchors.verticalCenter: parent.verticalCenter
            horizontalAlignment: Text.AlignRight
            text: link.detail
            elide: Text.ElideRight
            color: Theme.textMuted
            font.family: Theme.uiFontFamily
            font.pixelSize: Theme.fontSize - 1
        }
        Text {
            id: linkArrow
            anchors.right: parent.right
            anchors.rightMargin: 10
            anchors.verticalCenter: parent.verticalCenter
            text: "" // nf-fa-chevron_right
            color: Theme.textMuted
            font.family: Theme.fontFamily
            font.pixelSize: Theme.fontSize - 3
        }
        MouseArea {
            id: linkArea
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: link.clicked()
        }
    }

    // Selectable audio device, a page row: the current default is filled
    // and checked. The glyph is guessed from the device's name -- PipeWire
    // has a form factor property, but most ALSA cards leave it unset.
    component DeviceRow: PageRow {
        id: dev
        property string label: ""
        property bool current: false
        property bool input: false
        compact: true
        selected: dev.current
        active: dev.current
        title: dev.label
        glyph: dev.input ? "\u{f036c}"
            : /headset|headphone|hyperx|airpods|buds|cloud/i.test(dev.label) ? "\u{f02cb}"
            : /hdmi|displayport|digital/i.test(dev.label) ? "\u{f0379}"
            : "\u{f04c3}"
        Text {
            visible: dev.current
            anchors.verticalCenter: parent.verticalCenter
            text: "\u{f00c}" // nf-fa-check
            color: Theme.text
            font.family: Theme.fontFamily
            font.pixelSize: Theme.fontSize - 1
        }
    }

    // Round corner button on a tile in edit mode (remove/resize/add).
    component EditBadge: Rectangle {
        id: badge
        property string glyph: ""
        signal clicked()
        width: 18
        height: 18
        radius: 9
        z: 5
        color: badgeArea.containsMouse ? Theme.accentHover : Theme.accent
        Text {
            anchors.centerIn: parent
            text: badge.glyph
            color: Theme.textOnLight
            font.family: Theme.fontFamily
            font.pixelSize: Theme.fontSize - 1
        }
        MouseArea {
            id: badgeArea
            anchors.fill: parent
            anchors.margins: -3
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: badge.clicked()
        }
    }

    // Small text/glyph button in the card header (edit pencil, Done, Reset).
    component HeaderButton: Rectangle {
        id: hb
        property string label: ""
        property string glyph: ""
        property bool primary: false
        // Glyph-only as a 28px rounded square (the footer's edit / lock / power, to
        // match its icon switches).
        property bool round: false
        // A CardTooltip and its text (glyph-only buttons).
        property Item tooltip: null
        property string tipText: ""
        signal clicked()
        Accessible.role: Accessible.Button
        Accessible.name: hb.label || hb.tipText
        Accessible.onPressAction: hb.clicked()
        anchors.verticalCenter: parent ? parent.verticalCenter : undefined
        width: hb.round ? 28 : hb.label !== "" ? hbText.implicitWidth + 18 : Theme.controlHeight
        height: hb.round ? 28 : Theme.controlHeight - 2
        radius: Theme.controlRadius
        // Primary = the "on" accent with dark text; the rest outlined (Pro look).
        color: hb.primary ? (hbArea.containsMouse ? Theme.activeFillHover : Theme.activeFill)
            : hbArea.containsMouse ? Theme.hoverFill : "transparent"
        border.color: Theme.controlBorder
        border.width: hb.primary ? 0 : 1
        Text {
            id: hbText
            anchors.centerIn: parent
            text: hb.label !== "" ? hb.label : hb.glyph
            color: hb.primary ? Theme.activeText : hbArea.containsMouse ? Theme.text : Theme.textMuted
            font.family: hb.label !== "" ? Theme.uiFontFamily : Theme.fontFamily
            font.pixelSize: hb.label !== "" ? Theme.fontSize - 1 : Theme.fontSize + 1
            font.bold: hb.primary
        }
        MouseArea {
            id: hbArea
            anchors.fill: parent
            hoverEnabled: true
            onContainsMouseChanged: if (hb.tooltip && hb.tipText !== "") hb.tooltip.hover(hb, containsMouse)
            cursorShape: Qt.PointingHandCursor
            onClicked: hb.clicked()
        }
    }

    // Slider for a tile's extra area. Given room (2-row tile): label and
    // percentage over the track. Short (1-row tile): track with the
    // percentage beside it.
    component TileSlider: Item {
        id: ts
        property real value: 0
        property string label: ""
        // Shown beside/over the track; a percentage of the slider's own
        // position unless the value has a real unit (Night Light's kelvin).
        property string valueText: Math.round(ts.clamped * 100) + "%"
        signal moved(real v)
        readonly property bool compact: ts.height < 34
        readonly property real clamped: Math.max(0, Math.min(1, ts.value))
        Text {
            visible: ts.label !== "" && !ts.compact
            anchors.left: parent.left
            anchors.bottom: tsTrack.top
            anchors.bottomMargin: 6
            text: ts.label
            color: Theme.textMuted
            font.family: Theme.uiFontFamily
            font.pixelSize: Theme.fontSize - 3
        }
        // y, not anchors switched by `compact`: the Loader starts at height
        // 0 (compact), and dropping verticalCenter for bottom on the way to
        // a 2-row tile left the value under the track, outside the tile.
        Text {
            id: tsPct
            anchors.right: parent.right
            y: ts.compact ? tsTrack.y + (tsTrack.height - height) / 2 : tsTrack.y - height - 6
            width: ts.compact ? Math.max(32, implicitWidth) : implicitWidth
            horizontalAlignment: Text.AlignRight
            text: ts.valueText
            color: Theme.textMuted
            font.family: Theme.uiFontFamily
            font.pixelSize: Theme.fontSize - 3
        }
        Rectangle {
            id: tsTrack
            anchors.left: parent.left
            anchors.right: ts.compact ? tsPct.left : parent.right
            anchors.rightMargin: ts.compact ? 6 : 0
            y: ts.compact ? (ts.height - height) / 2 : ts.height - height - 6
            height: Theme.trackHeight
            radius: Theme.trackRadius
            color: Theme.track
            Rectangle {
                width: tsTrack.width * ts.clamped
                height: parent.height
                radius: Theme.trackRadius
                color: Theme.accent
            }
            MouseArea {
                anchors.fill: parent
                anchors.topMargin: -10
                anchors.bottomMargin: -8
                cursorShape: Qt.PointingHandCursor
                preventStealing: true
                function at(x) { return Math.max(0, Math.min(1, x / tsTrack.width)) }
                onPressed: (mouse) => ts.moved(at(mouse.x))
                onPositionChanged: (mouse) => { if (pressed) ts.moved(at(mouse.x)) }
                onWheel: (wheel) => ts.moved(Math.max(0, Math.min(1, ts.value + (wheel.angleDelta.y > 0 ? 0.05 : -0.05))))
            }
        }
    }

    // Small button inside a tile's extra area.
    // A list row of the Wi-Fi/Bluetooth bodies: name, status on the
    // right, the whole row a button.
    component TileListRow: Rectangle {
        id: lr
        property string name: ""
        property string status: ""
        // `status` is a Nerd Font glyph (Inter has none of them).
        property bool statusGlyph: false
        property bool current: false
        signal clicked()
        width: parent ? parent.width : 0
        height: 20
        radius: 4
        color: lrArea.containsMouse ? Theme.hoverFill : "transparent"
        Text {
            anchors.left: parent.left
            anchors.leftMargin: 4
            anchors.right: lrStatus.left
            anchors.rightMargin: 8
            anchors.verticalCenter: parent.verticalCenter
            elide: Text.ElideRight
            text: lr.name
            color: lr.current ? Theme.text : Theme.textMuted
            font.family: Theme.uiFontFamily
            font.pixelSize: Theme.fontSize - 2
            font.bold: lr.current
        }
        Text {
            id: lrStatus
            anchors.right: parent.right
            anchors.rightMargin: 4
            anchors.verticalCenter: parent.verticalCenter
            text: lr.status
            color: lr.current ? Theme.success : Theme.textDim
            font.family: lr.statusGlyph ? Theme.fontFamily : Theme.uiFontFamily
            font.pixelSize: lr.statusGlyph ? Math.round(Theme.fontSize * 1.25) : Theme.fontSize - 3
        }
        MouseArea {
            id: lrArea
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: lr.clicked()
        }
    }
    // Wide 1-row readouts.
    component TileReadout: Text {
        horizontalAlignment: Text.AlignRight
        verticalAlignment: Text.AlignVCenter
        elide: Text.ElideLeft
        color: Theme.textMuted
        font.family: Theme.uiFontFamily
        font.pixelSize: Theme.fontSize - 2
    }
    // Buttons laid out in a row, widths by label length so a long one
    // ("Balanced", "Until 08:00") doesn't elide next to short ones.
    component ButtonRow: Row {
        id: br
        // [{label, selected, available, action}]
        property var buttons: []
        // Same width for every button, so stacked rows line up as a grid
        // (else each is as wide as its label).
        property bool equal: false
        spacing: 4
        FontMetrics { id: brMetrics; font.family: Theme.uiFontFamily; font.pixelSize: Theme.fontSize - 2 }
        readonly property var weights: br.buttons.map(b => br.equal ? 1 : brMetrics.advanceWidth(b.label) + 18)
        readonly property real total: br.weights.reduce((a, b) => a + b, 0)
        Repeater {
            model: br.buttons
            delegate: TileButton {
                required property var modelData
                required property int index
                width: (br.width - br.spacing * (br.buttons.length - 1)) * br.weights[index] / br.total
                label: modelData.label
                selected: !!modelData.selected
                available: modelData.available !== false
                onClicked: modelData.action()
            }
        }
    }
    // Small two-line readout, right-aligned (1-row wide tiles).
    component Readout2: Column {
        property string line1: ""
        property string line2: ""
        anchors.verticalCenter: parent ? parent.verticalCenter : undefined
        spacing: 1
        TileReadout { width: parent.width; text: parent.line1 }
        TileReadout { width: parent.width; text: parent.line2; visible: text !== ""; color: Theme.textDim }
    }
    component TileButton: Rectangle {
        id: tb
        property string label: ""
        property bool selected: false
        // Dimmed and inert when false (phone offline, no adapter). Not
        // `enabled`: that's inherited, and edit mode disables every tile.
        property bool available: true
        signal clicked()
        anchors.bottom: parent ? parent.bottom : undefined
        height: Math.min(Theme.controlHeight, parent ? parent.height : Theme.controlHeight)
        radius: Theme.controlRadius
        opacity: tb.available ? 1 : 0.4
        color: tb.selected ? Theme.accent : tbArea.containsMouse ? Theme.hoverFill : "transparent"
        border.color: Theme.controlBorder
        border.width: 1
        // Not bold when selected: the fill already says so, and bold
        // "Balanced" overflowed a third of a 2-wide tile.
        Text {
            anchors.centerIn: parent
            width: Math.min(implicitWidth, tb.width - 8)
            elide: Text.ElideRight
            text: tb.label
            color: tb.selected ? Theme.textOnLight : Theme.text
            font.family: Theme.uiFontFamily
            font.pixelSize: Theme.fontSize - 2
        }
        MouseArea {
            id: tbArea
            enabled: tb.available
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: tb.clicked()
        }
    }
}
