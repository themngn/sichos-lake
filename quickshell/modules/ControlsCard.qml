import QtQuick

// The Control Center as its own card of the split hub, dropping from its bar
// icons (QuickSettings, at the right end of the bar). QuickSettings renders
// its main page and every sub-page (Wi-Fi, Sound, VPN, Phone...) into `slot`.
// The card keeps the main page's height on every page that fits in it, so
// moving between those never resizes it -- only the content cross-fades;
// a taller one (Pen tablet, Display color) grows it while open. Not the
// tallest page at all times: the Pen tablet page alone is ~700px, and
// sizing to it left a gap under the main page's sliders. The pages are
// MorphContents nested in here, out of MorphPopup's sight (it only picks
// among its own direct children). Under the pages, on every one of them:
// the paired phone's card (PhoneCard; moved here from the Notifications
// card), then the system strip (CPU / RAM / GPU / network, System Update).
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
    readonly property Item _main: root._pages.find(c => c.objectName === "cc-main") || null
    readonly property real _below: phone.height + Theme.sectionSpacing + strip.height
    implicitHeight: Math.min(root.maxHeight, Math.max(root._main ? root._main.implicitHeight : 0,
        ...root._pages.filter(c => c.shown).map(c => c.implicitHeight)) + root._below)

    // Swallows clicks on the card's empty areas.
    MouseArea { anchors.fill: parent }

    Item {
        id: slotItem
        width: parent.width
        height: parent.height - root._below
        clip: true
    }
    PhoneCard {
        id: phone
        anchors.bottom: strip.top
        anchors.bottomMargin: Theme.sectionSpacing
        x: Theme.surfacePadding
        width: parent.width - 2 * Theme.surfacePadding
        screenName: root.screenName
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
