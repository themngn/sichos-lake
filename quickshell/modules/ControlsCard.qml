import QtQuick

// The Control Center as its own card of the split hub, dropping from its bar
// icons (QuickSettings, at the right end of the bar). QuickSettings renders
// its main page and every sub-page (Wi-Fi, Sound, VPN, Phone...) into `slot`,
// and the card is sized to the tallest of them at once, so moving between
// pages never resizes it -- only the content cross-fades. The pages are
// MorphContents nested in here, out of MorphPopup's sight (it only picks
// among its own direct children), exactly as they were in the hub's
// Controls column. The system strip (CPU / RAM / GPU / network, System
// Update) sits under the pages.
MorphContent {
    id: root

    property string screenName: ""
    // QuickSettings.updater, for the strip's update cell.
    property var updater: null
    // The screen below the bar (Bar.qml).
    property real maxHeight: 1000

    readonly property Item slot: slotItem

    shown: ShellState.activePopupScreen === root.screenName
        && (ShellState.activePopup === "quicksettings" || ShellState.activePopup.startsWith("qs-"))

    readonly property var _pages: Array.from(slotItem.children).filter(c => !!c)
    implicitWidth: Math.max(0, ...root._pages.map(c => c.implicitWidth))
    implicitHeight: Math.min(root.maxHeight, Math.max(0, ...root._pages.map(c => c.implicitHeight)) + strip.height)

    // Swallows clicks on the card's empty areas.
    MouseArea { anchors.fill: parent }

    Item {
        id: slotItem
        width: parent.width
        height: parent.height - strip.height
        clip: true
    }
    SystemStrip {
        id: strip
        anchors.bottom: parent.bottom
        x: Theme.surfacePadding
        width: parent.width - 2 * Theme.surfacePadding
        updater: root.updater
        screenName: root.screenName
    }
}
