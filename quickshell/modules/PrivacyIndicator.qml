import QtQuick
import Quickshell

// Privacy indicator: a coloured pill with a mic / camera / screen icon for
// each kind in use right now, shown only while something is (zero width the
// rest of the time, like System Update). Phone-style colours: green while a
// camera is on, the accent while the screen is shared, orange for the mic
// alone. Hover opens the Privacy popup (popupId "privacy"): every app by
// kind with its icon, per-app and device mic mute (the device row links to
// the mic toggle's own popup), and Stop sharing. State: PrivacyState.
Pill {
    id: root
    property string screenName: ""

    readonly property bool shown: PrivacyState.anyInUse
    visible: root.shown || root.popupOpen
    tooltipText: ""

    readonly property color pillColor: PrivacyState.cameraInUse ? Theme.success
        : PrivacyState.screenInUse ? Theme.accent : Theme.urgent

    // Same hover/popup handling as SystemUpdate.qml.
    readonly property string popupId: "privacy"
    readonly property bool popupOpen: ShellState.activePopup === root.popupId && ShellState.activePopupScreen === root.screenName
    readonly property bool popupHovered: popupMouseArea.containsMouse
    // Nothing left in use: close rather than show an empty card.
    onShownChanged: if (!root.shown && root.popupOpen) ShellState.activePopup = ""

    Timer {
        id: openDelayTimer
        interval: 250
        onTriggered: {
            if (root.hovered) {
                ShellState.activePopup = root.popupId
                ShellState.activePopupScreen = root.screenName
            }
        }
    }
    Timer {
        id: closeDelayTimer
        interval: 300
        onTriggered: {
            if (!root.hovered && !root.popupHovered && ShellState.activePopup === root.popupId)
                ShellState.activePopup = ""
        }
    }
    function _updateHoverState() {
        if (root.hovered) {
            closeDelayTimer.stop()
            if (ShellState.activePopup !== "" && !root.popupOpen) {
                openDelayTimer.stop()
                ShellState.activePopup = root.popupId
                ShellState.activePopupScreen = root.screenName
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

    onClicked: {
        if (root.popupOpen) ShellState.activePopup = ""
        else {
            ShellState.activePopup = root.popupId
            ShellState.activePopupScreen = root.screenName
        }
    }

    // The pill. HeaderIcon rather than BarIcon: it centres each glyph's
    // measured ink, and the three glyphs (all in its _measured table) differ
    // in ink size -- BarIcon would need a per-glyph scale.
    Rectangle {
        anchors.verticalCenter: parent.verticalCenter
        width: icons.implicitWidth + 14
        height: Math.round(Theme.barIconInkHeight * 1.6)
        radius: height / 2
        color: root.pillColor
        Behavior on color { ColorAnimation { duration: 150 } }

        Row {
            id: icons
            anchors.centerIn: parent
            spacing: 5
            Repeater {
                model: [
                    { on: PrivacyState.micInUse, glyph: "\u{f036c}" },     // microphone
                    { on: PrivacyState.cameraInUse, glyph: "\u{f0100}" },  // camera
                    { on: PrivacyState.screenInUse, glyph: "\u{f0379}" }   // monitor
                ].filter(k => k.on)
                delegate: HeaderIcon {
                    required property var modelData
                    glyph: modelData.glyph
                    inkHeight: Math.round(Theme.barIconInkHeight * 0.8)
                    inkWidth: Theme.barIconInkHeight * 1.1
                    color: Theme.textOnLight
                }
            }
        }
    }

    // Set by Bar.qml: the bar's MorphPopup card (see MorphContent.qml).
    property Item popupHost: null
    readonly property Item _popupContent: MorphContent {
        id: panel
        parent: root.popupHost
        anchorItem: root
        shown: root.popupOpen
        implicitWidth: 300
        implicitHeight: content.implicitHeight + 2 * Theme.surfacePadding

        MouseArea {
            id: popupMouseArea
            anchors.fill: parent
            hoverEnabled: true
            z: -1
        }

        Column {
            id: content
            anchors {
                left: parent.left
                right: parent.right
                top: parent.top
                margins: Theme.surfacePadding
            }
            spacing: Theme.sectionSpacing

            PageHeader {
                title: "Privacy"
                showBack: false
            }

            // ── Microphone ──
            Column {
                visible: PrivacyState.micInUse
                width: parent.width
                spacing: 6
                SectionLabel { text: "Microphone" }
                // The device: click mutes it for everyone (the same mute as
                // the mic toggle and the mic key); the chevron opens the mic
                // toggle's own popup for its volume and input device.
                PageRow {
                    compact: true
                    glyph: PrivacyState.micMuted ? "\u{f036d}" : "\u{f036c}"
                    active: !PrivacyState.micMuted
                    title: PrivacyState.micSource ? AudioInfo.shortName(PrivacyState.micSource) : "Microphone"
                    subtitle: PrivacyState.micMuted ? "Muted" : "Live · click to mute"
                    subtitleColor: PrivacyState.micMuted ? Theme.danger : Theme.textMuted
                    chevron: true
                    onClicked: PrivacyState.toggleMicMute()
                    onMore: {
                        ShellState.activePopup = "mic"
                        ShellState.activePopupScreen = root.screenName
                    }
                }
                Repeater {
                    model: PrivacyState.micApps
                    delegate: AppRow {
                        required property var modelData
                        app: modelData
                        glyph: "\u{f036c}"
                        // Per-app mute: that app's capture streams only.
                        StepButton {
                            readonly property bool muted: PrivacyState.appMuted(modelData)
                            glyph: muted ? "\u{f036d}" : "\u{f036c}"
                            name: muted ? "Unmute " + modelData.name : "Mute " + modelData.name
                            onClicked: PrivacyState.setAppMuted(modelData, !muted)
                        }
                    }
                }
            }

            // ── Camera ──
            Column {
                visible: PrivacyState.cameraInUse
                width: parent.width
                spacing: 6
                SectionLabel { text: "Camera" }
                Repeater {
                    model: PrivacyState.cameraApps
                    delegate: AppRow {
                        required property var modelData
                        app: modelData
                        glyph: "\u{f0100}"
                    }
                }
            }

            // ── Screen ──
            Column {
                visible: PrivacyState.screenInUse
                width: parent.width
                spacing: 6
                SectionLabel { text: "Screen sharing" }
                Repeater {
                    model: PrivacyState.screenApps
                    delegate: AppRow {
                        required property var modelData
                        app: modelData
                        glyph: "\u{f0379}"
                    }
                }
                Item { width: 1; height: 2 }
                Rectangle {
                    width: parent.width
                    height: Theme.controlHeight + 8
                    radius: Theme.controlRadius
                    color: stopArea.containsMouse ? Theme.accentHover : Theme.accent
                    Text {
                        anchors.centerIn: parent
                        text: "Stop sharing"
                        color: Theme.textOnLight
                        font.family: Theme.uiFontFamily
                        font.pixelSize: Theme.fontSize - 1
                        font.bold: true
                    }
                    MouseArea {
                        id: stopArea
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: PrivacyState.stopScreenSharing()
                    }
                }
            }
        }
    }

    // One app: its icon in the badge (the kind's glyph when it has none),
    // the device or what it's doing below.
    component AppRow: PageRow {
        property var app: ({})
        compact: true
        clickable: false
        title: app.name || ""
        subtitle: app.detail || ""
        badge: Image {
            visible: !!app.icon
            anchors.centerIn: parent
            width: 22
            height: 22
            sourceSize: Qt.size(44, 44)
            source: app.icon || ""
            asynchronous: true
            smooth: true
        }
    }
}
