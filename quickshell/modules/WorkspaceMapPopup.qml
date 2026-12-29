import QtQuick
import Quickshell.Hyprland

// WorkspaceMapButton's card: the monitors drawn to scale, each holding the
// workspace it's showing (big, with its window icons) and the ones parked on
// it (chips: hidden but with windows, so pinned there -- workspaces.lua's
// "Background Workflow"), this bar's monitor outlined in accent, a dot on
// the focused one. Underneath, the free pool: empty ids that open on the
// focused monitor -- which is this one, since pointing at the bar focuses
// it (misc:mouse_move_focuses_monitor). Clicking anything switches to it.
MorphContent {
    id: popup
    property string screenName: ""
    property Item strip: null
    property real contentWidth: 400

    readonly property bool popupHovered: popupHoverHandler.hovered
    implicitWidth: column.implicitWidth + 2 * Theme.surfacePadding
    implicitHeight: column.implicitHeight + 2 * Theme.surfacePadding

    readonly property int poolSize: popup.strip ? popup.strip.poolSize : 6
    readonly property var normalWorkspaces: Hyprland.workspaces.values.filter(w => !w.name.startsWith("special:"))
    function windowsOn(id) { return popup.strip ? popup.strip.windowsOn(id) : [] }
    // Mirrors WorkspaceMenu.hasSparePoolWorkspace / workspaces.lua's
    // isPoolWorkspace: not materialized, or hidden and empty.
    readonly property var freeIds: {
        const out = []
        for (let i = 1; i <= popup.poolSize; i++) {
            const ws = popup.normalWorkspaces.find(w => w.id === i)
            if (!ws || (!ws.active && popup.windowsOn(i).length === 0)) out.push(i)
        }
        return out
    }
    function label(m) {
        // Same rule as WorkspaceMenu.monitorLabel: the panel's EDID model is
        // a bare hex product code.
        if (m.name.startsWith("eDP")) return "Built-in"
        const model = m.lastIpcObject && m.lastIpcObject.model
        return model && !/^0x[0-9a-f]+$/i.test(model) ? model : m.name
    }
    function go(id) {
        const ws = popup.normalWorkspaces.find(w => w.id === id)
        ws ? ws.activate() : Hyprland.dispatch("workspace " + id)
    }

    // One window's icon at `size`: the strip's CLI glyphs for kitty, the app
    // icon otherwise (Workspaces.qml's own delegate, scaled).
    component AppIcon: Item {
        id: icon
        required property var toplevel
        property int size: 16
        readonly property var cli: popup.strip ? popup.strip.cliIconForToplevel(toplevel) : null
        readonly property string resolved: popup.strip ? DesktopIcons.iconPathForClass(popup.strip.classForToplevel(toplevel)) : ""
        width: size
        height: size
        Text {
            anchors.centerIn: parent
            visible: icon.cli !== null
            text: icon.cli ? icon.cli.glyph : ""
            font.family: Theme.fontFamily
            // cliIcons' sizes are tuned for the strip's 12px box.
            font.pixelSize: icon.cli ? Math.round(icon.cli.size * icon.size / 12) : icon.size
            color: icon.cli ? icon.cli.color : Theme.text
        }
        Image {
            anchors.fill: parent
            visible: icon.cli === null && icon.resolved.length > 0
            source: icon.cli === null ? icon.resolved : ""
            // At display size: some theme lookups (com.anthropic.claude) fail at
            // 32px while the strip's 12px request resolves.
            sourceSize: Qt.size(icon.size, icon.size)
            fillMode: Image.PreserveAspectFit
        }
    }

    Item {
        id: bg
        anchors.fill: parent

        HoverHandler { id: popupHoverHandler }

        Column {
            id: column
            anchors.centerIn: parent
            spacing: Theme.sectionSpacing

            PageHeader {
                width: popup.contentWidth
                title: "Workspaces"
                showBack: false
            }

            Item {
                id: map
                readonly property var mons: Hyprland.monitors.values
                readonly property real minX: Math.min(...mons.map(m => m.x))
                readonly property real minY: Math.min(...mons.map(m => m.y))
                readonly property real maxX: Math.max(...mons.map(m => m.x + m.width / (m.scale || 1)))
                readonly property real maxY: Math.max(...mons.map(m => m.y + m.height / (m.scale || 1)))
                // `gap` px between abutting monitors, none outside the outer
                // ones: they sit flush with the card's title and labels.
                readonly property int gap: 6
                readonly property real k: (popup.contentWidth + gap) / Math.max(1, maxX - minX)
                width: popup.contentWidth
                height: mons.length ? (maxY - minY) * k - gap : 0

                Repeater {
                    model: map.mons
                    delegate: Rectangle {
                        id: tile
                        required property var modelData
                        readonly property bool own: modelData.name === popup.screenName
                        readonly property var shown: modelData.activeWorkspace
                        readonly property var parked: popup.normalWorkspaces
                            .filter(w => w.monitor && w.monitor.name === modelData.name && !w.active && popup.windowsOn(w.id).length > 0)
                            .sort((a, b) => a.id - b.id)
                        x: (modelData.x - map.minX) * map.k
                        y: (modelData.y - map.minY) * map.k
                        width: modelData.width / (modelData.scale || 1) * map.k - map.gap
                        height: modelData.height / (modelData.scale || 1) * map.k - map.gap
                        radius: Theme.tileRadius
                        color: tileMouse.containsMouse ? Theme.hoverFill : tile.own ? Theme.selectedFill : Theme.cardFill
                        border.width: 1
                        border.color: tile.own ? Theme.accent : Theme.controlBorder

                        MouseArea {
                            id: tileMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: if (tile.shown) popup.go(tile.shown.id)
                        }

                        Row {
                            x: 8
                            y: 6
                            spacing: 5
                            Text {
                                text: popup.label(tile.modelData)
                                font.family: Theme.uiFontFamily
                                font.pixelSize: Theme.fontSize - 3
                                color: Theme.textDim
                            }
                            Rectangle {
                                visible: tile.modelData.focused
                                anchors.verticalCenter: parent.verticalCenter
                                width: 5
                                height: 5
                                radius: 2.5
                                color: Theme.accent
                            }
                        }

                        Row {
                            visible: !!tile.shown
                            anchors.centerIn: parent
                            anchors.verticalCenterOffset: tile.parked.length ? -6 : 2
                            spacing: 7
                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                text: tile.shown ? tile.shown.name : ""
                                font.family: Theme.uiFontFamily
                                font.pixelSize: Theme.fontSize + 9
                                font.weight: Font.Bold
                                color: Theme.text
                            }
                            Row {
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: 3
                                Repeater {
                                    model: tile.shown ? popup.windowsOn(tile.shown.id) : []
                                    delegate: AppIcon { required property var modelData; toplevel: modelData; size: 16 }
                                }
                            }
                        }

                        Row {
                            anchors.left: parent.left
                            anchors.bottom: parent.bottom
                            anchors.margins: 6
                            spacing: 4
                            Repeater {
                                model: tile.parked
                                delegate: Rectangle {
                                    id: chip
                                    required property var modelData
                                    height: 18
                                    width: chipRow.implicitWidth + 10
                                    radius: Theme.controlRadius - 2
                                    color: chipMouse.containsMouse ? Theme.barItemHover : Theme.controlFill
                                    Row {
                                        id: chipRow
                                        anchors.centerIn: parent
                                        spacing: 3
                                        Text {
                                            anchors.verticalCenter: parent.verticalCenter
                                            text: chip.modelData.name
                                            font.family: Theme.uiFontFamily
                                            font.pixelSize: Theme.fontSize - 2
                                            color: Theme.textMuted
                                        }
                                        Repeater {
                                            model: popup.windowsOn(chip.modelData.id)
                                            delegate: AppIcon { required property var modelData; toplevel: modelData; size: 11
                                                                anchors.verticalCenter: parent.verticalCenter }
                                        }
                                    }
                                    MouseArea {
                                        id: chipMouse
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: popup.go(chip.modelData.id)
                                    }
                                }
                            }
                        }
                    }
                }
            }

            Column {
                visible: popup.freeIds.length > 0
                width: popup.contentWidth
                spacing: 6
                SectionLabel { text: "Free"; bottomPadding: 0 }
                Row {
                    spacing: 6
                    Repeater {
                        model: popup.freeIds
                        delegate: Rectangle {
                            required property var modelData
                            width: 26
                            height: Theme.controlHeight - 4
                            radius: Theme.controlRadius
                            color: freeMouse.containsMouse ? Theme.hoverFill : Theme.controlFill
                            border.width: 1
                            border.color: Theme.controlBorder
                            Text {
                                anchors.centerIn: parent
                                text: modelData
                                font.family: Theme.uiFontFamily
                                font.pixelSize: Theme.fontSize - 1
                                color: Theme.textMuted
                            }
                            MouseArea {
                                id: freeMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: popup.go(modelData)
                            }
                        }
                    }
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        leftPadding: 4
                        text: "opens on this display"
                        font.family: Theme.uiFontFamily
                        font.pixelSize: Theme.fontSize - 3
                        color: Theme.textDim
                    }
                }
            }
        }
    }
}
