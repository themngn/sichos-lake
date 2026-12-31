pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

// Which optional right-side tray widgets are shown, and in what order,
// editable from the launcher's Settings > Bar Widgets folder (drag to
// reorder, click to toggle on/off). Everything here defaults on -- AI Model
// Usage hides itself the same way System Update does (a computed `visible`
// in the widget itself, not a disabled-by-default toggle): with no
// claude/agy process running, or no pending updates, the pill just never
// renders, so there's no nag on a fresh install/machine that doesn't run
// either. Persisted the same way AutostartApps/HiddenApps are — only state
// that differs from the default is ever written to disk.
//
// Night Light and Stay Awake (SunsetToggle/IdleToggle, next to the clock)
// deliberately aren't covered here — they're a fixed pair in their own Row
// in Bar.qml, and Stay Awake already has its own toggle in the launcher's
// Toggles folder.
QtObject {
    id: root

    readonly property var widgets: [
        // Mic/camera/screen in use; hides itself while nothing is.
        { id: "privacy", name: "Privacy Indicator" },
        { id: "ai-model-usage", name: "AI Model Usage" },
        // Hides itself unless memory was over 90% in the last 15 seconds.
        { id: "memory", name: "Memory Usage" },
        { id: "system-update", name: "System Update" },
        { id: "tray", name: "Tray" },
        { id: "language", name: "Keyboard Layout" },
        { id: "bluetooth", name: "Bluetooth" },
        { id: "network", name: "Network" },
        { id: "volume", name: "Volume" },
        { id: "backlight", name: "Backlight" },
        { id: "display", name: "Display" },
        { id: "phone", name: "Phone Mirror" },
        { id: "powerprofile", name: "Power Mode" },
        { id: "battery", name: "Battery" }
    ]

    function _canonId(id) {
        return id === "claude-usage" ? "ai-model-usage" : id
    }

    function isEnabled(id) {
        const c = _canonId(id)
        return adapter.disabled.indexOf(c) === -1 && adapter.disabled.indexOf("claude-usage") === -1
    }
    function enable(id) {
        const c = _canonId(id)
        adapter.disabled = adapter.disabled.filter(n => n !== c && n !== "claude-usage")
    }
    function disable(id) {
        const c = _canonId(id)
        if (root.isEnabled(c)) adapter.disabled = adapter.disabled.concat([c])
    }
    function toggle(id) {
        if (root.isEnabled(id)) root.disable(id)
        else root.enable(id)
    }

    // All widget ids in the user's chosen order — any id missing from the
    // saved order (a fresh install, or a widget added after the user's last
    // reorder) is appended at the end in its default widgets[] order. Memory
    // Usage goes right after AI Model Usage instead: the two belong together,
    // and orders saved before it existed would put it past the battery.
    function orderedIds() {
        const allIds = root.widgets.map(w => w.id)
        const normalizedOrder = adapter.order.map(id => _canonId(id))
        const known = normalizedOrder.filter(id => allIds.indexOf(id) !== -1)
        const uniqueKnown = known.filter((id, index) => known.indexOf(id) === index)
        const missing = allIds.filter(id => uniqueKnown.indexOf(id) === -1)
        const ids = uniqueKnown.concat(missing)
        if (missing.indexOf("memory") !== -1) {
            ids.splice(ids.indexOf("memory"), 1)
            ids.splice(ids.indexOf("ai-model-usage") + 1, 0, "memory")
        }
        return ids
    }

    function moveUp(id) {
        const ids = root.orderedIds()
        const i = ids.indexOf(id)
        if (i <= 0) return
        const tmp = ids[i - 1]
        ids[i - 1] = ids[i]
        ids[i] = tmp
        adapter.order = ids
    }
    function moveDown(id) {
        const ids = root.orderedIds()
        const i = ids.indexOf(id)
        if (i === -1 || i >= ids.length - 1) return
        const tmp = ids[i + 1]
        ids[i + 1] = ids[i]
        ids[i] = tmp
        adapter.order = ids
    }

    // Whether a toggle-row pill (every *Toggle.qml in Bar.qml's toggle row,
    // by its popupId) stays visible in the
    // collapsed toggle row while it's on. Pinned is the default (the original
    // behavior); unpinning makes an active toggle collapse with the rest of
    // the row and only show on hover. Set from the pin icon in each toggle's
    // popup header (PinButton.qml). Stored as the unpinned set, so only
    // changes from the default are written.
    property alias terminalOpacity: adapter.terminalOpacity

    function isPinned(id) {
        return adapter.unpinnedToggles.indexOf(id) === -1
    }
    function togglePin(id) {
        adapter.unpinnedToggles = root.isPinned(id)
            ? adapter.unpinnedToggles.concat([id])
            : adapter.unpinnedToggles.filter(n => n !== id)
    }

    // Lets `quickshell ipc call barsettings reload` re-read the file from
    // outside the process — needed because FileView's watchChanges doesn't
    // actually pick up writes made by another process (tested live: editing
    // this file externally while quickshell was running produced no bar
    // change at all, even after several seconds). The standalone settings
    // app (settings/) calls this after writing bar-settings.json itself.
    property IpcHandler _ipc: IpcHandler {
        target: "barsettings"
        function reload() { root.view.reload() }
    }

    property FileView view: FileView {
        path: Quickshell.env("HOME") + "/.config/quickshell/bar-settings.json"
        watchChanges: true
        printErrors: false
        onAdapterUpdated: writeAdapter()

        adapter: JsonAdapter {
            id: adapter
            // The Controls card covers these, so a fresh config
            // starts without them; each can still be turned back on as its
            // own icon. Battery stays on: with the Control Center pill gone
            // it's the bar's only charge indicator (it hides itself on
            // machines without one).
            property var disabled: ["network", "bluetooth", "volume", "backlight", "display", "powerprofile",
                                 "phone"]
            property var unpinnedToggles: []
            // Opacity in the transparency toggle's "semi" mode, shared by
            // kitty and the bar's backdrop over windows (Bar.qml's
            // backdropTarget) -- see ShellState.setTerminalOpacity.
            property real terminalOpacity: 0.8
            property var order: ["privacy", "claude-usage", "memory", "system-update", "tray", "language", "bluetooth", "network",
                                  "volume", "backlight", "display", "phone", "powerprofile", "battery"]
        }
    }
}
