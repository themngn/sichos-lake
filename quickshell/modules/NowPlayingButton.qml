import QtQuick
import Quickshell

// What's playing, right of the workspaces: one app icon per source the Now
// playing card lists (QuickSettings' "hub-media" card, which it opens), in
// its order -- MPRIS players with something loaded, and apps with a live
// stream and no player (a game, a call). Each carries a play or pause badge;
// a paused player is also dimmed. Hidden while there's no source.
Pill {
    id: root
    property string screenName: ""
    // The Control Center (Bar.qml), whose sorted players / stream-only apps
    // the card lists, in the same order here.
    property var controlCenter: null

    // Set false to drop the badges and go by the dimming alone.
    property bool badges: false

    // [{ icon, playing }], icon "" = none found (a music note stands in).
    readonly property var active: {
        const cc = root.controlCenter
        if (!cc) return []
        const out = []
        for (const p of cc.players) {
            const g = AudioInfo.appForPlayer(p)
            out.push({ icon: root._playerIcon(p, g), playing: p.isPlaying })
        }
        for (const name of cc.streamOnlyNames) {
            const g = AudioInfo.outputGroups.find(a => a.name === name)
            // Only live streams get here (AudioInfo.outputStreams).
            out.push({ icon: g ? g.icon : "", playing: true })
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
        // Room for the badges, which hang past each icon's corner.
        spacing: root.badges ? 7 : 4
        Repeater {
            model: ScriptModel { values: root.active }
            delegate: Item {
                required property var modelData
                width: 14
                height: 14
                opacity: modelData.playing ? 1 : 0.4
                Behavior on opacity { NumberAnimation { duration: 150 } }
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
                // Bottom-right badge on a bar-coloured disc, so it reads over
                // the icon's own artwork.
                Rectangle {
                    visible: root.badges
                    x: parent.width - width / 2 - 1
                    y: parent.height - height / 2 - 1
                    width: 9
                    height: 9
                    radius: width / 2
                    color: Theme.background
                    Text {
                        anchors.centerIn: parent
                        text: modelData.playing ? "\u{f040a}" : "\u{f03e4}" // nf-md-play / nf-md-pause
                        font.family: Theme.fontFamily
                        font.pixelSize: 8
                        color: modelData.playing ? Theme.accent : Theme.text
                    }
                }
            }
        }
    }

    readonly property Item _highlight: BarItemHighlight { parent: root; held: root.cardOpen }
}
