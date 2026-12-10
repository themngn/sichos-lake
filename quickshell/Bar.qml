import QtQuick
import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland
import Quickshell.Services.Pipewire
import "./modules"

PanelWindow {
    id: bar
    // Own namespace so hypr/window_rules.lua can blur this bar's popups
    // (menus/tooltips) without blurring the bar itself.
    WlrLayershell.namespace: "sichos-bar"

    required property var modelData
    screen: modelData

    anchors {
        top: true
        left: true
        right: true
    }

    implicitHeight: Theme.barHeight
    exclusiveZone: Theme.barHeight

    // Keyboard only while a popup field wants text (ShellState.keySink);
    // otherwise the bar never takes focus from windows.
    readonly property bool takesKeys: ShellState.keySink !== null && ShellState.keySinkScreen === bar.screen.name
    WlrLayershell.keyboardFocus: bar.takesKeys ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
    Item {
        focus: true
        Keys.onPressed: (event) => {
            if (!bar.takesKeys) return
            ShellState.keySink.handleKey(event)
            event.accepted = true
        }
    }

    // "Bar on this screen only" (ShellState.barSoloScreen). Hiding unmaps
    // the layer surface, so the exclusive zone goes with it and windows
    // reclaim the space. Falls back to showing everywhere if the pinned
    // screen isn't connected anymore -- otherwise unplugging that monitor
    // would leave no bar at all to toggle it back from.
    visible: ShellState.barSoloScreen === ""
        || ShellState.barSoloScreen === bar.screen.name
        || !Quickshell.screens.some(s => s.name === ShellState.barSoloScreen)

    // Transparent over an empty desktop, semi-opaque (BarSettings.terminalOpacity,
    // the transparency popup's slider -- the same level kitty uses) once this monitor's
    // active workspace actually has a window on it — otherwise the bar
    // reads as "floating over the wallpaper" when there's nothing behind
    // it to separate from, and gets a real backdrop the moment there is.
    readonly property var hyprMonitor: {
        const list = Hyprland.monitors.values
        for (const m of list) if (m.name === bar.screen.name) return m
        return null
    }

    // Bumped on every window lifecycle event so activeWorkspaceHasWindows
    // (which loops Hyprland.toplevels.values by hand rather than reading a
    // single notifying property) reliably recomputes — same reasoning as
    // Workspaces.qml's own windowEpoch.
    property int windowEpoch: 0
    Connections {
        target: Hyprland
        function onRawEvent(event) {
            if (event.name === "openwindow" || event.name === "closewindow"
                || event.name === "movewindow" || event.name === "movewindowv2")
                bar.windowEpoch++
        }
    }

    readonly property bool activeWorkspaceHasWindows: {
        const epoch = bar.windowEpoch // forces recompute on every window event
        if (!bar.hyprMonitor || !bar.hyprMonitor.activeWorkspace) return false
        const wsId = bar.hyprMonitor.activeWorkspace.id
        return Hyprland.toplevels.values.some(t => t.workspace && t.workspace.id === wsId)
    }

    // Confirmed live: on a bitdepth=10 (HDR, see HdrSettings.apply) output,
    // any non-opaque bar surface bands/noises constantly — worse the closer
    // its alpha sits to (but short of) fully transparent (tried alpha 1/255
    // as a "still see-through" compromise; that was worse than plain
    // "transparent", not better). Only alpha=1.0 was clean, so on an
    // HDR-active monitor the bar just stays forced opaque, same as
    // ShellState.transparencyOpaque, regardless of workspace state — this
    // gives up the "floats over the wallpaper" look only where HDR is on.
    readonly property bool hdrActiveHere: HdrSettings.active && bar.hyprMonitor && HdrSettings.isSelected(bar.hyprMonitor.name)
    // TransparencyToggle overrides the dynamic behavior above with a
    // constant solid backdrop, matching kitty's background_opacity going to
    // 1.0 at the same time (see ShellState.transparencyOpaque).
    readonly property real backdropTarget: (ShellState.transparencyOpaque || bar.hdrActiveHere) ? 1.0
        : (bar.activeWorkspaceHasWindows ? BarSettings.terminalOpacity : 0.0)
    // One animated value drives both the backdrop and BarScrim's shade.
    // They used to fade separately (200ms OutQuad each), and halfway through
    // the shade was half gone while the backdrop was still half clear -- a
    // bright wallpaper flashed lighter for a moment before the bar went
    // dark. Tied together, the darkness only moves one way. Timed like
    // Hyprland's window fades (hypr/look_and_feel.lua: fadeIn speed 1.73 =
    // 173ms, fadeOut 1.46 = 146ms, both the "almostLinear" curve), so the
    // bar darkens in step with a window fading in -- the terminal only
    // fades (window_rules.lua) -- and clears with the last one fading out.
    // Keep these in step with those animations.
    property real backdropAlpha: backdropTarget
    Behavior on backdropAlpha {
        NumberAnimation {
            duration: bar.backdropTarget > bar.backdropAlpha ? 173 : 146
            easing.type: Easing.BezierSpline
            easing.bezierCurve: [0.5, 0.5, 0.75, 1, 1, 1]
        }
    }
    color: Qt.rgba(Theme.background.r, Theme.background.g, Theme.background.b, bar.backdropAlpha)

    // A file dragged onto the bar opens the LocalSend drop shelf
    // (LocalSendDrop.qml) under it -- Wayland tells no other client that a
    // drag started, so the bar is the earliest place the shell can see one.
    // Declared first so it sits under every widget: a DropArea only takes
    // drags, the widgets' MouseAreas above it don't block them. Dropping
    // right on the bar adds the files too.
    DropArea {
        anchors.fill: parent
        onEntered: (d) => { if (d.hasUrls) LocalSend.dragEnter(bar.screen.name); else d.accepted = false }
        onExited: LocalSend.dragExit()
        onDropped: (d) => {
            d.accept(Qt.CopyAction)  // never Move: the source would delete the original
            LocalSend.addUrls(d.urls)
        }
    }

    // Shade behind the transparent bar where the wallpaper is bright.
    BarScrim {
        screen: bar.screen
        // Hands over to the backdrop as it fades in. Fading the shade out
        // linearly (1 - f) cancelled the backdrop's first half -- filmed: a
        // bright spot stayed flat (even lightened) while a window faded in,
        // then darkened ~100ms late. With f the backdrop's progress and T
        // its alpha, opacity (1-f)/(1-T*f) makes shade s + backdrop add up
        // to exactly s + (T - s)*f at every pixel, whatever its s: the
        // darkness follows the window's own fade curve.
        level: {
            if (!bar.visible) return 0
            const t = Math.max(0.05, BarSettings.terminalOpacity)
            const f = Math.min(1, bar.backdropAlpha / t)
            const rest = 1 - Math.min(1, bar.backdropAlpha)
            return rest < 0.001 ? 0 : (1 - f) / rest
        }
    }

    IdleInhibitor {
        window: bar
        enabled: ShellState.idleActive
    }

    // Keeps defaultAudioSource's audio.muted property actually live-bound —
    // same reasoning as Volume.qml's own PwObjectTracker on defaultAudioSink.
    PwObjectTracker {
        objects: Pipewire.defaultAudioSource ? [Pipewire.defaultAudioSource] : []
    }

    // One Component per right-section widget, picked by id at runtime so
    // BarSettings' order/enabled state (edited from the launcher's
    // Settings > Bar Widgets folder) can reshuffle and show/hide them
    // without Bar.qml hardcoding a fixed declaration order. Night Light,
    // Stay Awake, and the transparency toggle below aren't part of this —
    // they're a fixed trio, not covered by BarSettings.
    //
    // horizontalPadding: 4 * Theme.barIconSpacingScale (down from Pill's
    // default 8) on every one of these -- paired with this Row's spacing: 0
    // below, that reproduces the original ~8px visual gap between icons
    // (4 + 0 + 4, before the scale) without the negative-Row-spacing hack
    // that used to cause it (see that comment). Theme.barIconSpacingScale
    // tunes that gap globally without touching each Component's own value.
    // Center-group Pills (SunsetToggle/HdrToggle/IdleToggle/
    // TransparencyToggle, Weather, CustomWidget) aren't touched -- they
    // keep Pill's real default.
    // Extra margin (double every other widget's) on the tray specifically --
    // it reads as a distinct cluster of app icons rather than a single
    // glyph like its neighbors, so it wants more breathing room on both
    // sides than the uniform 4 * barIconSpacingScale everything else gets.
    Component { id: trayComp; Tray { horizontalPadding: 12 * Theme.barIconSpacingScale } }
    Component { id: systemUpdateComp; SystemUpdate { screenName: bar.screen.name; popupHost: barMorph.slot; horizontalPadding: 4 * Theme.barIconSpacingScale } }
    Component { id: aiModelUsageComp; AiModelUsage { screenName: bar.screen.name; popupHost: barMorph.slot; horizontalPadding: 4 * Theme.barIconSpacingScale } }
    Component { id: languageComp; Language { horizontalPadding: 4 * Theme.barIconSpacingScale } }
    Component { id: bluetoothComp; BluetoothIndicator { screenName: bar.screen.name; popupHost: barMorph.slot; horizontalPadding: 4 * Theme.barIconSpacingScale } }
    Component { id: networkComp; NetworkIndicator { horizontalPadding: 4 * Theme.barIconSpacingScale } }
    Component { id: volumeComp; Volume { horizontalPadding: 4 * Theme.barIconSpacingScale } }
    Component { id: backlightComp; Backlight { horizontalPadding: 4 * Theme.barIconSpacingScale } }
    Component { id: displayComp; DisplaySettings { screenName: bar.screen.name; popupHost: barMorph.slot; horizontalPadding: 4 * Theme.barIconSpacingScale } }
    Component { id: powerProfileComp; PowerProfile { horizontalPadding: 4 * Theme.barIconSpacingScale } }
    Component { id: batteryComp; Battery { horizontalPadding: 4 * Theme.barIconSpacingScale } }
    Component { id: phoneMirrorComp; PhoneMirror { screenName: bar.screen.name; horizontalPadding: 4 * Theme.barIconSpacingScale } }

    function componentFor(id) {
        switch (id) {
        case "tray": return trayComp
        case "system-update": return systemUpdateComp
        case "ai-model-usage":
        case "claude-usage": return aiModelUsageComp
        case "language": return languageComp
        case "bluetooth": return bluetoothComp
        case "network": return networkComp
        case "volume": return volumeComp
        case "backlight": return backlightComp
        case "display": return displayComp
        case "powerprofile": return powerProfileComp
        case "battery": return batteryComp
        case "phone": return phoneMirrorComp
        }
        return null
    }

    // Left section
    Row {
        id: leftSection
        anchors {
            left: parent.left
            leftMargin: 8
            verticalCenter: parent.verticalCenter
        }
        spacing: 4

        // Workspaces, swapped for the Spotify "now playing" line for a few
        // seconds after a track change (NowPlayingState.visible). Cross-fade,
        // with the slot's width easing between the two so Submap beside it
        // slides rather than jumps. Only this section changes -- the rest of
        // the bar stays as it is.
        Item {
            id: leftSwap
            readonly property bool playing: NowPlayingState.visible
            implicitHeight: Theme.barHeight
            implicitWidth: playing ? nowPlaying.implicitWidth : workspaces.implicitWidth
            Behavior on implicitWidth {
                NumberAnimation { duration: 180; easing.type: Easing.OutCubic }
            }
            clip: true

            Workspaces {
                id: workspaces
                anchors.verticalCenter: parent.verticalCenter
                opacity: leftSwap.playing ? 0 : 1
                visible: opacity > 0
                Behavior on opacity { NumberAnimation { duration: 150 } }
            }
            NowPlaying {
                id: nowPlaying
                anchors.verticalCenter: parent.verticalCenter
                // Up to just short of the clock, which sits at true center.
                maxWidth: Math.max(120, clock.x - 8 - 48)
                opacity: leftSwap.playing ? 1 : 0
                visible: opacity > 0
                Behavior on opacity { NumberAnimation { duration: 150 } }
            }
        }
        Submap {}
    }

    // Center section — the clock owns true screen-center; the sunset/idle/
    // transparency/mic-mute/notification-mute toggles are secondary and sit
    // to its left rather than sharing the center point.
    ClockWidget {
        id: clock
        screenName: bar.screen.name
        anchors {
            horizontalCenter: parent.horizontalCenter
            verticalCenter: parent.verticalCenter
        }
    }
    // Whether any of this row's own popups (every toggle has one) is currently
    // open on THIS screen. Keeps the row
    // revealed while a popup is open even after the pointer leaves the row's
    // own bounds for the popup below it (its own window, outside toggleRow's
    // geometry, so toggleRowHover alone would otherwise drop to unhovered
    // and fade the row out from under an still-open popup).
    readonly property bool toggleRowPopupOpen: ["idle", "mic", "notifmute"]
        .includes(ShellState.activePopup)
        && ShellState.activePopupScreen === bar.screen.name

    // Invisible hover target that bootstraps the reveal from a collapsed
    // row (width 0 everywhere has no area to hover into otherwise). Sized to
    // the row's fully *expanded* footprint -- every pill's implicitWidth
    // (unaffected by its collapse animation) plus the Row's spacing -- so the
    // whole area the row will occupy opens it, not just a strip next to the
    // clock. `anyToggleHovered` below still keeps it open from each pill's
    // own MouseArea. (A zone that undershot the expanded row used to make
    // hovering a fully-grown icon outside it collapse the row and re-grow
    // it -- a rapid open/close flicker; matching the expanded size avoids
    // that too.) Renders nothing.
    Item {
        id: toggleHoverZone
        anchors {
            right: clock.left
            rightMargin: 4
            verticalCenter: parent.verticalCenter
        }
        width: {
            const pills = toggleRow.children
            let w = 0
            for (let i = 0; i < pills.length; i++) w += pills[i].implicitWidth
            return w + toggleRow.spacing * Math.max(0, pills.length - 1)
        }
        height: Theme.barHeight

        HoverHandler { id: toggleRowHover }
    }

    // Once any pill has grown enough to be hovered directly, its own
    // MouseArea (real, geometry-accurate, unlike the fixed bootstrap zone
    // above) keeps the whole row revealed -- see toggleHoverZone's comment.
    // What's playing, opening the Now playing card. Left of the toggle row's
    // whole expanded footprint (toggleHoverZone), not next to the collapsed
    // row: inside it, hovering the item would reveal the row and push the
    // item out from under the pointer. So there's a gap the row's width while
    // it's collapsed.
    NowPlayingButton {
        id: mediaButton
        anchors {
            right: toggleHoverZone.left
            rightMargin: 4
            verticalCenter: parent.verticalCenter
        }
        screenName: bar.screen.name
        controlCenter: controlCenter
        // Up to just short of the left section.
        maxWidth: Math.max(80, Math.min(260, toggleHoverZone.x - 4 - leftSection.width - 48))
    }

    readonly property bool anyToggleHovered: idleToggle.hovered
        || micMuteToggle.hovered || notificationMuteToggle.hovered
    readonly property bool toggleRowRevealed: toggleRowHover.hovered || bar.toggleRowPopupOpen || bar.anyToggleHovered

    // The one morphing card every hover popup on this bar renders into --
    // see MorphPopup.qml.
    MorphPopup {
        id: barMorph
        bar: bar
    }

    // The split hub: separate cards, each hanging from its own bar item, one
    // at a time in the morph card (moving between them slides and reshapes
    // it). Now playing (left of the clock; QuickSettings' own "hub-media"
    // card), Today (the clock), Weather (after the clock), Notifications
    // (the bell) and Controls (the Control Center's icons at the right end;
    // SUPER+N). One popup group with one focus grab and lock, owned by
    // QuickSettings (groupIds); while a card is open, hovering another
    // card's item moves it there (ShellState.hoverHubCard).
    // The cards' 4px gap under the bar (MorphPopup), and the same above the
    // monitor's bottom edge.
    readonly property real hubMaxHeight: bar.screen.height - Theme.barHeight - 8
    readonly property Item _todayCard: TodayCard {
        parent: barMorph.slot
        anchorItem: clock
        screenName: bar.screen.name
    }
    readonly property Item _weatherCard: WeatherCard {
        parent: barMorph.slot
        anchorItem: weatherButton
        screenName: bar.screen.name
        weather: weatherPill
    }
    readonly property Item _notificationsCard: NotificationsCard {
        parent: barMorph.slot
        anchorItem: notificationBell
        screenName: bar.screen.name
        maxHeight: bar.hubMaxHeight
    }
    // The Control Center's pages, in one fixed-size card.
    readonly property Item _controlsCard: ControlsCard {
        id: controlsCard
        parent: barMorph.slot
        anchorItem: controlCenter
        screenName: bar.screen.name
        updater: controlCenter.updater
        maxHeight: bar.hubMaxHeight
    }

    Row {
        id: toggleRow
        anchors {
            right: clock.left
            rightMargin: 4
            verticalCenter: parent.verticalCenter
        }
        spacing: 4
        // Row is anchored by its right edge only (above), so as children
        // collapse and its total width shrinks, the row naturally contracts
        // toward the clock rather than leaving a gap on that side. No
        // separate `move: Transition` here -- each pill's own width
        // Behavior already changes smoothly every frame, and Row recomputes
        // every sibling's x live off of that same continuously-changing
        // value, so motion is already smooth. Layering a positioner `move`
        // transition on top made it chase a constantly-shifting target
        // (retargeted every frame while widths were mid-animation) instead
        // of a single fixed destination -- suspected cause of the hover
        // flicker that kept a pill's popup from ever settling open; removed
        // rather than tuned since it was redundant with the width Behavior.

        IdleToggle {
            id: idleToggle
            popupHost: barMorph.slot
            screenName: bar.screen.name
            revealed: bar.toggleRowRevealed
            active: ShellState.idleActive
            onToggle: ShellState.idleActive = !ShellState.idleActive
        }
        MicMuteToggle {
            id: micMuteToggle
            popupHost: barMorph.slot
            screenName: bar.screen.name
            revealed: bar.toggleRowRevealed
            source: Pipewire.defaultAudioSource
        }
        NotificationMuteToggle {
            id: notificationMuteToggle
            popupHost: barMorph.slot
            screenName: bar.screen.name
            revealed: bar.toggleRowRevealed
            muted: ShellState.notificationsMuted
            onToggle: ShellState.setNotificationsMuted(!ShellState.notificationsMuted, 0)
        }
    }
    Row {
        anchors {
            left: clock.right
            leftMargin: 4
            verticalCenter: parent.verticalCenter
        }
        spacing: 4

        // The current weather, opening the Weather card.
        WeatherButton { id: weatherButton; screenName: bar.screen.name; weather: weatherPill }

        // The LocalSend shelf, folded (modules/LocalSendIndicator.qml):
        // right of the clock and its weather, hidden unless the shelf is
        // active on this screen.
        LocalSendIndicator { screenName: bar.screen.name }

        // Hidden: WeatherButton shows its icon and temperature and the
        // Weather card its forecast; it stays as their data source
        // (weather.py poll + cache).
        Weather { id: weatherPill; visible: false; screenName: bar.screen.name; popupHost: barMorph.slot }
        // User-local, not part of this repo — see CustomWidget.qml's own
        // comment and CustomWidgets.qml. One entry per
        // ~/.config/quickshell/custom/<id>/main.qml found on this machine,
        // installed/removed (and reordered/toggled) from the launcher's
        // Settings > Custom Plugins folder (or by hand, same as the
        // original alert-widget precedent) — orderedIds() rather than
        // `widgets` directly so a drag-reorder there is reflected here too.
        Repeater {
            model: CustomWidgets.orderedIds()

            delegate: CustomWidget {
                required property string modelData
                name: modelData
                screenName: bar.screen.name
                popupHost: barMorph.slot
            }
        }
    }

    // Right section
    // Zero, not negative, spacing: negative spacing here used to make
    // adjacent Pills' Items physically overlap by the same amount, and
    // since each Pill's MouseArea is anchors.fill: parent, the overlapping
    // strip was claimed by both — the right-hand Pill always won (later Row
    // sibling), so every pill had 8px of dead click-through on its left
    // edge that silently fired its right neighbor's handler instead (this
    // is exactly what BluetoothIndicator.qml's old fixed-width comment was
    // papering over). Zero spacing tiles pills edge-to-edge with zero
    // overlap; each BarIcon (see modules/BarIcon.qml) now also reports an
    // accurate, identical-width implicitWidth. The visual gap this used to
    // fake via negative spacing (8px, matching Tray's own inter-icon
    // spacing) comes instead from each widget's horizontalPadding: 4 below
    // (4 + 0 + 4 = 8) — a real non-overlapping gap rather than a
    // padding-cancellation hack.
    Row {
        anchors {
            right: parent.right
            rightMargin: 2
            verticalCenter: parent.verticalCenter
        }
        spacing: 0

        Repeater {
            model: BarSettings.orderedIds()
            delegate: Loader {
                required property string modelData
                // active skips instantiating a disabled widget at all (no
                // point running e.g. AiModelUsage's poll loop for
                // something nobody sees). A widget can also self-hide via its
                // own `visible` (AiModelUsage with no agent running, Tray
                // with no items, Battery without one...), but the Loader
                // sizes itself from the item's implicitWidth regardless, so
                // a hidden widget used to leave its full-width gap in the
                // Row. Collapse the Loader's width instead. Not `visible:
                // item.visible`: an item's `visible` reads its *effective*
                // visibility, which goes false with its parent's — hiding
                // the Loader once would make the widget read hidden forever.
                active: BarSettings.isEnabled(modelData)
                visible: active
                width: item && item.visible ? item.implicitWidth : 0
                sourceComponent: bar.componentFor(modelData)
            }
        }

        // The split hub's last two bar items, after the configurable
        // widgets: the bell (Notifications card), then the Control Center's
        // network / battery icons (Controls card). The Control Center owns
        // the controls' state, the cards' focus grab and lock, its pages
        // (rendered into the Controls card's slot, which keeps one size
        // across them) and the Now playing card. Its Phone page opens there
        // too (no phoneHost), from the Notifications card's phone card as well.
        NotificationBell {
            id: notificationBell
            screenName: bar.screen.name
            horizontalPadding: 4 * Theme.barIconSpacingScale
        }
        QuickSettings {
            id: controlCenter
            screenName: bar.screen.name
            horizontalPadding: 4 * Theme.barIconSpacingScale
            popupHost: controlsCard.slot
            popupOverlay: barMorph.overlay
            mediaHost: barMorph.slot
            mediaAnchor: mediaButton
            maxCardHeight: bar.hubMaxHeight
        }
    }
}
