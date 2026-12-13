import QtQuick
import Quickshell

// What's playing, right of the workspaces: one app icon per source the Now
// playing card lists (QuickSettings' "hub-media" card, which it opens), in
// its order -- MPRIS players with something loaded, and apps with a live
// stream and no player (a game, a call). Each carries a play or pause badge;
// a paused player is also dimmed. Hidden while there's no source. For a few
// seconds after a Spotify track change (NowPlayingState.visible) the typed
// "artist: title" line slides out right after Spotify's icon, pushing the
// icons after it along -- it used to replace the workspaces instead.
Pill {
    id: root
    property string screenName: ""
    // The Control Center (Bar.qml), whose sorted players / stream-only apps
    // the card lists, in the same order here.
    property var controlCenter: null
    // Longest the Spotify line may get (Bar.qml: short of the clock).
    property real lineMaxWidth: 400

    // Set false to drop the badges and go by the dimming alone.
    property bool badges: false

    // [{ icon, playing, spotify }], icon "" = none found (a music note stands in).
    readonly property var active: {
        const cc = root.controlCenter
        if (!cc) return []
        const out = []
        for (const p of cc.players) {
            const g = AudioInfo.appForPlayer(p)
            out.push({ icon: root._playerIcon(p, g), playing: p.isPlaying, spotify: p === NowPlayingState.spotify })
        }
        for (const name of cc.streamOnlyNames) {
            const g = AudioInfo.outputGroups.find(a => a.name === name)
            // Only live streams get here (AudioInfo.outputStreams).
            out.push({ icon: g ? g.icon : "", playing: true, spotify: false })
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
    // What the Now playing card hangs from: the button without the Spotify
    // line. The whole button grows as the line slides out, and the card,
    // centred under its anchor, slid sideways with it on every track change.
    // The left edge stays put, so this anchor's centre does too.
    property real _lineWidth: 0
    readonly property Item cardAnchor: Item {
        parent: root
        x: 0
        width: root.width - root._lineWidth - root._tickerWidth
        height: root.height
    }
    accessibleName: "Now playing"
    onHoveredChanged: if (root.hovered) ShellState.hoverHubCard("hub-media", root.screenName)

    Row {
        anchors.verticalCenter: parent ? parent.verticalCenter : undefined
        // Room for the badges, which hang past each icon's corner.
        spacing: root.badges ? 7 : 4
        Repeater {
            model: ScriptModel { values: root.active }
            delegate: Row {
                id: slot
                required property var modelData
                // Centred on its own: while Spotify's slot holds the line it's
                // a bar height tall, the others 14px, and top-aligned they
                // jumped up as the Row grew.
                anchors.verticalCenter: parent ? parent.verticalCenter : undefined
                spacing: 0
                opacity: modelData.playing ? 1 : 0.4
                Behavior on opacity { NumberAnimation { duration: 150 } }
                Item {
                    anchors.verticalCenter: parent.verticalCenter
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
                // The Spotify line, sliding out of the icon: its slot's width
                // eases open as the text types in, and shut again after.
                Item {
                    readonly property bool open: slot.modelData.spotify && NowPlayingState.visible
                    anchors.verticalCenter: parent.verticalCenter
                    height: Theme.barHeight
                    width: open ? line.implicitWidth + 6 : 0
                    Behavior on width { NumberAnimation { duration: Theme.dur(180); easing.type: Easing.OutCubic } }
                    onWidthChanged: if (slot.modelData.spotify) root._lineWidth = width
                    Component.onDestruction: if (slot.modelData.spotify) root._lineWidth = 0
                    clip: true
                    visible: width > 0
                    NowPlaying {
                        id: line
                        x: 6
                        anchors.verticalCenter: parent.verticalCenter
                        showIcon: false
                        maxWidth: root.lineMaxWidth
                    }
                }
            }
        }
        Item {
            id: ticker
            readonly property bool open: root._tickerOn && root._tickerText !== ""
            anchors.verticalCenter: parent.verticalCenter
            height: Theme.barHeight
            width: ticker.open ? Math.min(240, root.lineMaxWidth) : 0
            Behavior on width { NumberAnimation { duration: Theme.dur(180); easing.type: Easing.OutCubic } }
            onWidthChanged: root._tickerWidth = width + (width > 0 ? parent.spacing : 0)
            clip: true
            visible: width > 0
            Text {
                id: tickerText
                anchors.verticalCenter: parent.verticalCenter
                width: Math.min(240, root.lineMaxWidth)
                elide: Text.ElideRight
                text: root._tickerText
                font.family: Theme.fontFamily
                font.pixelSize: Theme.fontSize - 1
                color: Theme.textMuted
                // Each new line fades in rather than cutting over.
                onTextChanged: tickerFade.restart()
                NumberAnimation on opacity { id: tickerFade; from: 0.2; to: 1; duration: 260 }
            }
        }
    }

    // The lead's current lyrics line (Lyrics, LyricsSettings.ticker; off by
    // default), after the icons: synced lyrics only, while the lead plays and
    // the Spotify line isn't out. A fixed width that elides, so the item
    // doesn't grow and shrink with every line. With the ticker on, the lead's
    // lyrics are looked up on every track change, card open or not.
    readonly property var _lead: root.controlCenter && root.controlCenter.players.length > 0
        ? root.controlCenter.players[0] : null
    readonly property var _tickerEntry: LyricsSettings.ticker ? Lyrics.entry(Lyrics.keyFor(root._lead)) : null
    readonly property bool _tickerOn: !!root._tickerEntry && root._tickerEntry.status === "synced"
        && root._lead.isPlaying && !NowPlayingState.visible
    property real _tickerPos: 0
    readonly property int _tickerLine: Lyrics.lineAt(root._tickerEntry, root._tickerPos + 0.15)
    readonly property string _tickerText: root._tickerLine >= 0 ? root._tickerEntry.lines[root._tickerLine].text : ""
    property real _tickerWidth: 0
    readonly property string _leadKey: LyricsSettings.ticker ? Lyrics.keyFor(root._lead) : ""
    on_LeadKeyChanged: _tickerAsk.restart()
    // A reload starts Lyrics empty, and a change handler doesn't run for the first value.
    Component.onCompleted: _tickerAsk.restart()
    Timer {
        id: _tickerAsk
        interval: 400
        onTriggered: if (root._leadKey !== "") Lyrics.request(root._lead)
    }
    // MprisPlayer.position is worked out on every read, so a read is enough.
    Timer {
        interval: 250
        repeat: true
        running: root._tickerOn
        triggeredOnStart: true
        onTriggered: root._tickerPos = root._lead ? root._lead.position : 0
    }

    readonly property Item _highlight: BarItemHighlight { parent: root; held: root.cardOpen }
}
