import QtQuick
import Quickshell

// What's playing, right of the workspaces: one app icon per source that is
// making sound right now -- MPRIS players that are playing (a paused one
// drops out) and apps with a live stream and no player (a game, a call) --
// opening the split hub's Now playing card (the media list, QuickSettings'
// "hub-media" card, which still lists paused players too). Hidden while
// nothing plays.
Pill {
    id: root
    property string screenName: ""
    // The Control Center (Bar.qml), whose sorted players / stream-only apps
    // the card lists, in the same order here.
    property var controlCenter: null

    // [{ icon }], icon "" = none found (a music note stands in).
    readonly property var active: {
        const cc = root.controlCenter
        if (!cc) return []
        const out = []
        for (const p of cc.players) {
            if (!p.isPlaying) continue
            const g = AudioInfo.appForPlayer(p)
            out.push({ icon: root._playerIcon(p, g) })
        }
        for (const name of cc.streamOnlyNames) {
            const g = AudioInfo.outputGroups.find(a => a.name === name)
            out.push({ icon: g ? g.icon : "" })
        }
        return out
    }
    // MediaSource.icon's lookup: the player's desktop entry, else its
    // stream's app icon.
    function _playerIcon(p, g) {
        void DesktopEntries.applications.values.length
        const e = p.desktopEntry ? DesktopEntries.byId(p.desktopEntry) : null
        if (e && e.icon) {
            if (e.icon.startsWith("/")) return "file://" + e.icon
            const path = Quickshell.iconPath(e.icon, true)
            if (path) return path
        }
        return g ? g.icon : ""
    }
    readonly property bool cardOpen: ShellState.activePopup === "hub-media" && ShellState.activePopupScreen === root.screenName

    visible: root.active.length > 0

    onClicked: ShellState.toggleHubCard("hub-media", root.screenName)
    onHoveredChanged: if (root.hovered) ShellState.hoverHubCard("hub-media", root.screenName)

    Row {
        anchors.verticalCenter: parent ? parent.verticalCenter : undefined
        spacing: 4
        Repeater {
            model: ScriptModel { values: root.active }
            delegate: Item {
                required property var modelData
                width: 14
                height: 14
                Image {
                    anchors.fill: parent
                    visible: modelData.icon !== ""
                    source: modelData.icon
                    sourceSize: Qt.size(28, 28)
                    fillMode: Image.PreserveAspectFit
                    asynchronous: true
                }
                BarIcon {
                    anchors.centerIn: parent
                    visible: modelData.icon === ""
                    glyph: "\u{f075a}" // nf-md-music_note
                    // Ink height per 1000 units, from HeaderIcon's measured table (58 at 100px).
                    pixelSize: Theme.barIconInkHeight * 1000 / 580
                }
            }
        }
    }

    readonly property Item _highlight: BarItemHighlight { parent: root; held: root.cardOpen }
}
