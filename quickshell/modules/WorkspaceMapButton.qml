import QtQuick
import Quickshell.Hyprland

// Left of the workspace strip: a monitors icon whose hover opens
// WorkspaceMapPopup -- every monitor with what it's showing and what's
// parked on it, plus the free pool -- in the bar's MorphPopup card. A plain
// icon rather than a miniature of the real arrangement in the bar (tried:
// an odd layout reads as noise there); the card has the drawing. A hover on
// the strip itself would fight its per-workspace title tooltips, hence a
// separate target.
Pill {
    id: root
    property string screenName: ""
    // Bar.qml's Workspaces: window icons and the pool size come from it.
    property Item strip: null
    horizontalPadding: 2
    accessibleName: "Workspaces on each display"

    BarIcon {
        glyph: "\u{f037a}"
        // md-monitor-multiple: ink 560/1000em (rendered at 100px, trimmed with
        // magick -- 56px; the same method gives DisplaySettings' glyph its
        // documented 544), scaled to the shared bar icon target.
        pixelSize: Theme.barIconInkHeight * 1000 / 560
        color: root.hovered || root.popupOpen ? Theme.text : Theme.textMuted
    }

    // --- Hover management: same scheme as IdleToggle/DisplaySettings ---
    readonly property string popupId: "workspaces"
    readonly property bool popupOpen: ShellState.activePopup === root.popupId && ShellState.activePopupScreen === root.screenName
    readonly property bool popupHovered: popup.popupHovered

    Timer {
        id: openDelayTimer
        interval: 250
        onTriggered: if (root.hovered) root.open()
    }
    Timer {
        id: closeDelayTimer
        interval: 300
        onTriggered: {
            if (!root.hovered && !root.popupHovered && ShellState.activePopup === root.popupId)
                ShellState.activePopup = ""
        }
    }
    function open() {
        // Geometry/models can be stale after a monitor change.
        Hyprland.refreshMonitors()
        ShellState.activePopup = root.popupId
        ShellState.activePopupScreen = root.screenName
    }
    function _updateHoverState() {
        if (root.hovered) {
            closeDelayTimer.stop()
            if (ShellState.activePopup !== "" && !root.popupOpen) {
                openDelayTimer.stop()
                root.open()
            } else if (ShellState.activePopup === "" && !openDelayTimer.running) {
                openDelayTimer.start()
            }
        } else if (root.popupHovered) {
            closeDelayTimer.stop()
            openDelayTimer.stop()
        } else {
            openDelayTimer.stop()
            if (root.popupOpen && !closeDelayTimer.running) closeDelayTimer.start()
        }
    }
    onHoveredChanged: _updateHoverState()
    onPopupHoveredChanged: _updateHoverState()
    onClicked: root.popupOpen ? ShellState.activePopup = "" : root.open()

    // Set by Bar.qml: the bar's MorphPopup card (see MorphContent.qml).
    property Item popupHost: null
    readonly property Item _popupContent: WorkspaceMapPopup {
        id: popup
        parent: root.popupHost
        anchorItem: root
        shown: root.popupOpen
        screenName: root.screenName
        strip: root.strip
    }
}
