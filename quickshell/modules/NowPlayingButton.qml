import QtQuick

// What's playing, left of the clock (left of the toggle row's hover zone, so
// hovering it doesn't reveal the row and push it away): the lead source's
// title and artist, opening the split hub's Now playing card (the media list,
// QuickSettings' "hub-media" card). Hidden while nothing is playing.
Pill {
    id: root
    property string screenName: ""
    // The Control Center (Bar.qml), whose sorted players / stream-only apps
    // the card lists; the lead is the first of them.
    property var controlCenter: null
    property real maxWidth: 260

    readonly property var lead: root.controlCenter && root.controlCenter.players.length > 0 ? root.controlCenter.players[0] : null
    readonly property string streamApp: root.controlCenter && root.controlCenter.streamOnlyNames.length > 0 ? root.controlCenter.streamOnlyNames[0] : ""
    readonly property string label: root.lead
        ? [root.lead.trackTitle || root.lead.identity || "", root.lead.trackArtist || ""].filter(s => s !== "").join(" · ")
        : root.streamApp
    readonly property bool cardOpen: ShellState.activePopup === "hub-media" && ShellState.activePopupScreen === root.screenName

    visible: root.label !== ""

    onClicked: ShellState.toggleHubCard("hub-media", root.screenName)
    onHoveredChanged: if (root.hovered) ShellState.hoverHubCard("hub-media", root.screenName)

    BarIcon {
        anchors.verticalCenter: parent ? parent.verticalCenter : undefined
        glyph: "\u{f075a}" // nf-md-music_note
        // Ink height per 1000 units, from HeaderIcon's measured table (58 at 100px).
        pixelSize: Theme.barIconInkHeight * 1000 / 580
    }
    Text {
        anchors.verticalCenter: parent ? parent.verticalCenter : undefined
        width: Math.min(implicitWidth, root.maxWidth)
        elide: Text.ElideRight
        text: root.label
        font.family: Theme.fontFamily
        font.pixelSize: Theme.fontSize
        color: Theme.text
    }

    readonly property Item _highlight: BarItemHighlight { parent: root; held: root.cardOpen }
}
