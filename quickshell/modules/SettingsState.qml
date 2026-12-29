pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

// The Settings app's state: whether its window is open, which page it
// shows, and the page catalogue the sidebar and the search are built from.
// The window itself is SettingsWindow.qml (one FloatingWindow in shell.qml --
// a normal xdg-toplevel, so Hyprland tiles and focuses it like any app; no
// window rule).
//
// It lives inside the shell process rather than as its own quickshell
// instance on purpose: pages drive the same singletons the Control Center
// does (DnsSettings, LidSettings, TimeRegion, ShellState ...), and a second
// instance would build second copies of them -- ShellState's Night Light
// schedule would then run twice, and its IpcHandlers would be registered
// twice. The cost is that a quickshell reload rebuilds the window; the
// PersistentProperties below bring it back open on the same page.
Singleton {
    id: root

    // KDE System Settings' layout: pages under category headings (`group`),
    // and a page with `children` is a collapsible entry whose subpages are
    // what actually opens (the parent itself never shows: opening it opens
    // its first built child). A child's id is its own, unique across the
    // tree; its page component is the parent's, told which part to show
    // through its `section` property (see SettingsWindow.pageComponent).
    // `pending` = planned, not built yet: listed (greyed, "Soon") so the
    // app's shape is visible while it's filled in page by page.
    // keywords: what the search matches besides the name.
    readonly property var pages: [
        { id: "network", group: "Network", name: "Wi-Fi & Internet", glyph: "\u{f05a9}", pending: false,
          keywords: "network wifi wi-fi internet",
          children: [
            { id: "wifi", name: "Wi-Fi", glyph: "\u{f05a9}", pending: false,
              keywords: "wireless network password connection ethernet ip gateway airplane" },
            { id: "dns", name: "DNS", glyph: "\u{f0317}", pending: false,
              keywords: "private dns over tls encrypted privacy resolver mullvad cloudflare quad9 adguard google ad blocking custom server cache" },
            { id: "hotspot", name: "Hotspot", glyph: "\u{f0003}", pending: false,
              keywords: "tethering share access point" }
          ] },
        { id: "vpn", group: "Network", name: "Proton VPN", glyph: "\u{f0582}", pending: false,
          keywords: "vpn proton tunnel server country" },
        { id: "foldersync", group: "Network", name: "Folder Sync", glyph: "\u{f0d0b}", pending: false,
          keywords: "syncthing sync folders devices phone share between computers backup device id qr" },
        { id: "sound", group: "Devices", name: "Sound", glyph: "\u{f057e}", pending: false,
          keywords: "audio volume output input microphone speakers",
          children: [
            { id: "sound-devices", name: "Devices", glyph: "\u{f04c3}", pending: false,
              keywords: "output input speakers headphones microphone default volume" },
            { id: "sound-apps", name: "Applications", glyph: "\u{f075a}", pending: false,
              keywords: "app volume mixer streams pavucontrol" }
          ] },
        { id: "displays", group: "Devices", name: "Displays", glyph: "\u{f0379}", pending: false,
          keywords: "monitor screen",
          children: [
            { id: "display-config", name: "Display Configuration", glyph: "\u{f0379}", pending: false,
              keywords: "resolution refresh scale position rotation vrr brightness multiple monitors mirror extend projector external built-in only" },
            { id: "night-light", name: "Night Light", glyph: "\u{f0594}", pending: false,
              keywords: "warm blue light sunset color temperature schedule" },
            { id: "hdr", name: "HDR", glyph: "\u{f0aa2}", pending: false,
              keywords: "high dynamic range sdr brightness" },
            { id: "text-rendering", name: "Text Rendering", glyph: "\u{f0284}", pending: false,
              keywords: "oled subpixel antialiasing cleartype font fringing blurry grayscale firefox strength" }
          ] },
        { id: "bluetooth", group: "Devices", name: "Bluetooth", glyph: "\u{f00af}", pending: false,
          keywords: "pair devices headphones airpods" },
        { id: "keyboard", group: "Devices", name: "Keyboard", glyph: "\u{f030c}", pending: false,
          keywords: "layout language ukrainian switch repeat rate delay caps escape compose num lock backlight" },
        { id: "mouse", group: "Devices", name: "Mouse & Touchpad", glyph: "\u{f037d}", pending: false,
          keywords: "pointer touchpad trackpad",
          children: [
            { id: "mouse-pointer", name: "Pointer", glyph: "\u{f037d}", pending: false,
              keywords: "mouse speed sensitivity acceleration left handed scroll speed focus follows" },
            { id: "mouse-touchpad", name: "Touchpad", glyph: "\u{f0742}", pending: false,
              keywords: "natural scroll tap to click disable while typing middle click" },
            { id: "mouse-gestures", name: "Gestures", glyph: "\u{f0743}", pending: false,
              keywords: "swipe three finger workspace switch" }
          ] },
        { id: "tablet", group: "Devices", name: "Pen Tablet", glyph: "\u{f03eb}", pending: false,
          keywords: "wacom pen stylus pressure" },
        { id: "phone", group: "Devices", name: "Phone", glyph: "\u{f011c}", pending: false,
          keywords: "sichlink android",
          children: [
            { id: "phone-link", name: "Link & Pairing", glyph: "\u{f0339}", pending: false,
              keywords: "pair unpair daemon" },
            { id: "phone-mirror", name: "Mirror", glyph: "\u{f0e51}", pending: false,
              keywords: "scrcpy mirror pin unlock" },
            { id: "phone-display", name: "Display & Drive", glyph: "\u{f0379}", pending: false,
              keywords: "extra monitor sshfs files" },
            { id: "phone-notifications", name: "Notifications", glyph: "\u{f009a}", pending: false,
              keywords: "phone notifications mute apps" }
          ] },
        { id: "wallpaper", group: "Appearance", name: "Wallpaper & Colors", glyph: "\u{f03d8}", pending: false,
          keywords: "background picture match colors accent theme dark light" },
        { id: "effects", group: "Appearance", name: "Transparency & Effects", glyph: "\u{f00b5}", pending: false,
          keywords: "solid background opaque terminal opacity transparency animations reduce motion" },
        { id: "bar", group: "Appearance", name: "Bar", glyph: "\u{f1001}", pending: false,
          keywords: "panel top",
          children: [
            { id: "bar-widgets", name: "Widgets & Order", glyph: "\u{f1001}", pending: false,
              keywords: "widgets order hide show" },
            { id: "bar-custom", name: "Custom Widgets", glyph: "\u{f0431}", pending: false,
              keywords: "plugins custom" }
          ] },
        { id: "accessibility", group: "Appearance", name: "Accessibility", glyph: "\u{f02e6}", pending: false,
          keywords: "zoom magnifier pointer cursor size bigger hide idle cursor reduce motion text size larger font" },
        { id: "apps", group: "Apps & Windows", name: "Apps", glyph: "\u{f003b}", pending: false,
          keywords: "applications",
          children: [
            { id: "default-apps", name: "Default Apps", glyph: "\u{f003b}", pending: false,
              keywords: "browser mail file manager terminal mime open with" },
            { id: "startup-apps", name: "Startup Apps", glyph: "\u{f14de}", pending: false,
              keywords: "autostart login launch minimized" },
            { id: "hidden-apps", name: "Hidden Apps", glyph: "\u{f0209}", pending: false,
              keywords: "hide launcher" },
            { id: "launcher", name: "Search & Launcher", glyph: "\u{f0349}", pending: false,
              keywords: "launcher recents web search calculator" },
            { id: "clipboard", name: "Clipboard & Emoji", glyph: "\u{f0147}", pending: false,
              keywords: "clipboard history cliphist clear emoji skin tone" },
            { id: "screenshots", name: "Screenshots", glyph: "\u{f0100}", pending: false,
              keywords: "screenshot print screen folder hyprquickframe text grab ocr extract copy text" },
            { id: "screen-recording", name: "Screen Recording", glyph: "\u{f044a}", pending: false,
              keywords: "record video screencast capture recorder audio microphone mp4 gpu-screen-recorder" },
            { id: "dictation", name: "Dictation", glyph: "\u{f036c}", pending: false,
              keywords: "voice typing speech to text dictate whisper microphone transcribe talk" }
          ] },
        { id: "windows", group: "Apps & Windows", name: "Windows & Workspaces", glyph: "\u{f056e}", pending: false,
          keywords: "tiling windows",
          children: [
            { id: "window-behavior", name: "Window Behavior", glyph: "\u{f056e}", pending: false,
              keywords: "layout dwindle master scrolling gaps rounding corners dim inactive resize" },
            { id: "workspaces", name: "Workspaces", glyph: "\u{f0570}", pending: false,
              keywords: "virtual desktops workspace pool scratchpad swipe" }
          ] },
        { id: "shortcuts", group: "Apps & Windows", name: "Shortcuts", glyph: "\u{f0633}", pending: false,
          keywords: "keybindings keys hotkeys cheat sheet" },
        { id: "notifications", group: "Apps & Windows", name: "Notifications & Focus", glyph: "\u{f009a}", pending: false,
          keywords: "do not disturb silence mute game focus toast duration popup history" },
        { id: "power", group: "System", name: "Power", glyph: "\u{f0079}", pending: false,
          keywords: "battery energy",
          children: [
            { id: "power-energy", name: "Power Mode & Battery", glyph: "\u{f0079}", pending: false,
              keywords: "profile saver performance balanced battery health charge limit" },
            { id: "power-lid", name: "Lock & Idle", glyph: "\u{f0322}", pending: false,
              keywords: "lid close sleep suspend stay awake idle lock screen off dim timeout" }
          ] },
        { id: "privacy", group: "System", name: "Privacy & Security", glyph: "\u{f0483}", pending: false,
          keywords: "privacy security",
          children: [
            { id: "security", name: "Sharing & Firewall", glyph: "\u{f0483}", pending: false,
              keywords: "firewall ssh remote login fail2ban localsend sharing ports" },
            { id: "permissions", name: "App Permissions", glyph: "\u{f033e}", pending: false,
              keywords: "camera microphone location screencast flatpak portal" },
            { id: "history", name: "History & Recents", glyph: "\u{f02da}", pending: false,
              keywords: "clear history recents clipboard notifications password" }
          ] },
        { id: "datetime", group: "System", name: "Date, Time & Language", glyph: "\u{f00f0}", pending: false,
          keywords: "timezone clock seconds 24 hour locale region format currency language" },
        { id: "updates", group: "System", name: "Updates", glyph: "\u{f06b0}", pending: false,
          keywords: "upgrade version",
          children: [
            { id: "updates-sichos", name: "SichOS", glyph: "\u{f02a2}", pending: false,
              keywords: "deploy git pull commits version automatic" },
            { id: "updates-packages", name: "Packages", glyph: "\u{f03d7}", pending: false,
              keywords: "dnf flatpak system packages restart" },
            { id: "updates-firmware", name: "Firmware", glyph: "\u{f061a}", pending: false,
              keywords: "bios uefi fwupd firmware" }
          ] },
        { id: "snapshots", group: "System", name: "Snapshots", glyph: "\u{f006f}", pending: false,
          keywords: "backup restore btrfs snapper timeline rollback undo system restore point" },
        { id: "storage", group: "System", name: "Storage & Drives", glyph: "\u{f02ca}", pending: false,
          keywords: "disk space usb removable drives eject mount free full" },
        { id: "about", group: "System", name: "About this System", glyph: "\u{f02fd}", pending: false,
          keywords: "about system info hardware cpu memory gpu version hostname kernel" }
    ]
    readonly property var groups: ["Network", "Devices", "Appearance", "Apps & Windows", "System"]
    // Groups with nothing built yet stay out of the sidebar (their pages
    // still turn up in search, marked "Soon") -- a group of greyed rows only
    // makes the app look half empty
    readonly property var visibleGroups: root.groups.filter(g => root.pages.some(p => p.group === g && !p.pending))

    // Every entry, children included; a child carries its parent's id and group
    readonly property var flat: {
        const out = []
        for (const p of root.pages) {
            out.push(p)
            for (const c of (p.children || []))
                out.push(Object.assign({ parent: p.id, group: p.group }, c))
        }
        return out
    }
    function pageInfo(id) {
        for (const p of root.flat) if (p.id === id) return p
        return null
    }
    // A parent stands for its first built child (else its first child)
    function resolve(id) {
        const p = root.pageInfo(id)
        if (!p || !p.children || p.children.length === 0) return id
        return (p.children.find(c => !c.pending) || p.children[0]).id
    }
    // The top-level page an id belongs to, and the part of it to show
    function topOf(id) { return root.pageInfo(id)?.parent ?? id }
    function sectionOf(id) { return root.pageInfo(id)?.parent ? id : "" }

    // Expanded parents in the sidebar ({id: true}) -- an accordion, one at
    // a time, so the sidebar fits a ~700px window with any parent open; the
    // open page's parent is expanded whenever the page changes, so it's
    // never hidden away.
    property var expanded: ({})
    function setExpanded(id, on) {
        const e = {}
        if (on) e[id] = true
        root.expanded = e
    }
    function expandCurrent() {
        const t = root.topOf(root.page)
        if (t !== root.page && !root.expanded[t]) root.setExpanded(t, true)
    }
    onPageChanged: root.expandCurrent()

    readonly property bool shown: _persist.shown
    readonly property string page: _persist.page

    function open(id) {
        if (id && root.pageInfo(id)) _persist.page = root.resolve(id)
        _persist.shown = true
    }
    function close() { _persist.shown = false }
    function toggle() { if (_persist.shown) root.close(); else root.open("") }
    function show(id) { if (root.pageInfo(id)) _persist.page = root.resolve(id) }

    PersistentProperties {
        id: _persist
        reloadableId: "sichosSettings"
        property bool shown: false
        property string page: "about"
    }
    // A page saved before it got children (or a renamed one) opens its
    // first child / About instead of an empty page
    Component.onCompleted: {
        if (!root.pageInfo(_persist.page)) _persist.page = "about"
        else _persist.page = root.resolve(_persist.page)
        root.expandCurrent()
    }

    IpcHandler {
        target: "settings"
        function toggle(): void { root.toggle() }
        function close(): void { root.close() }
        // `quickshell ipc call settings open updates`; "" keeps the last page
        function open(page: string): void { root.open(page) }
    }
}
