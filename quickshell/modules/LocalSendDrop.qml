import QtQuick
import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland

// The LocalSend drop shelf (state in the LocalSend singleton): a card under
// the bar that opens when a file is dragged onto the bar, takes the drop,
// lists the LocalSend devices on the network and sends to the one clicked.
// One per monitor (shell.qml's Variants); only the one on
// LocalSend.screenName shows. The window is a fixed transparent strip and
// only the card takes input (`mask`) -- drag-and-drop goes by the input
// region too, so the drop zone must be inside it.
PanelWindow {
    id: win

    required property var modelData
    screen: modelData
    WlrLayershell.namespace: "sichos-glass"
    WlrLayershell.layer: WlrLayer.Overlay
    color: "transparent"
    exclusiveZone: 0
    anchors { top: true }
    margins.top: 8
    implicitWidth: 400
    implicitHeight: 560
    // Both cards take input: the send shelf and, above it, an incoming
    // transfer (child regions add to the parent's).
    mask: Region {
        item: card.visible ? card : null
        Region { item: recvCard.visible ? recvCard : null }
    }

    readonly property bool here: LocalSend.visibleNow && LocalSend.screenName === win.modelData.name
    // An incoming transfer shows on the monitor that was focused when it arrived.
    readonly property bool recvHere: LocalSend.rphase !== "" && LocalSend.rscreen === win.modelData.name
    visible: (here && expanded) || recvHere

    readonly property string phase: LocalSend.phase
    readonly property bool transfer: phase === "waiting" || phase === "sending" || phase === "done" || phase === "error"

    // No click-outside close: it stays until a send starts or its close
    // button, so files can be gathered from several windows. It folds into
    // its bar indicator (LocalSend.collapsed, LocalSendIndicator.qml) 300 ms
    // after the pointer leaves it; hovering the indicator unfolds it.
    readonly property bool expanded: !LocalSend.collapsed

    function deviceGlyph(t) {
        return t === "mobile" ? "\u{f011c}"   // cellphone
            : t === "web" ? "\u{f059f}"       // web
            : (t === "server" || t === "headless") ? "\u{f048b}" // server
            : "\u{f0379}"                     // monitor
    }
    function size(n) {
        if (n < 1024) return n + " B"
        if (n < 1048576) return (n / 1024).toFixed(0) + " KB"
        if (n < 1073741824) return (n / 1048576).toFixed(1) + " MB"
        return (n / 1073741824).toFixed(2) + " GB"
    }

    // --- incoming transfer ---------------------------------------------
    Item {
        id: recvCard
        visible: win.recvHere
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        width: 380
        height: recvCol.implicitHeight + 2 * Theme.surfacePadding
        Behavior on height { NumberAnimation { duration: Theme.dur(140); easing.type: Easing.OutCubic } }

        HoverHandler { onHoveredChanged: LocalSend.rhover = hovered }

        readonly property string rp: LocalSend.rphase
        readonly property var inc: LocalSend.incoming

        Squircle {
            id: rbg
            anchors.fill: parent
            color: Theme.surfaceFor(win.screen)
            radius: Theme.surfaceSquircleRadius
            borderColor: Theme.surfaceBorder
            borderWidth: Theme.surfaceBorderWidth
            SurfaceAppear { target: rbg; shown: recvCard.visible }
        }

        Column {
            id: recvCol
            x: Theme.surfacePadding
            y: Theme.surfacePadding
            width: parent.width - 2 * Theme.surfacePadding
            spacing: 10

            PageRow {
                compact: true
                clickable: false
                border.width: 0
                color: "transparent"
                active: recvCard.rp === "done"
                busy: recvCard.rp === "request"
                glyph: recvCard.rp === "done" ? "\u{f012c}" : recvCard.rp === "failed" ? "\u{f0026}"
                    : recvCard.inc ? win.deviceGlyph(recvCard.inc.type) : ""
                title: !recvCard.inc ? ""
                    : recvCard.rp === "request" ? recvCard.inc.alias + " wants to send"
                    : recvCard.rp === "receiving" ? "Receiving from " + recvCard.inc.alias
                    : recvCard.rp === "done" ? "Received from " + recvCard.inc.alias
                    : recvCard.rp === "text" ? "Message from " + recvCard.inc.alias
                    : LocalSend.rerror
                subtitle: {
                    const i = recvCard.inc
                    if (!i || !i.files || recvCard.rp === "text") return ""
                    const what = i.files.length === 1 ? i.files[0].name : i.files.length + " files"
                    if (recvCard.rp === "receiving")
                        return win.size(LocalSend.rreceived) + " of " + win.size(i.total)
                    if (recvCard.rp === "done")
                        return what + " · in " + LocalSend.folder.replace(Quickshell.env("HOME"), "~")
                    return what + " · " + win.size(i.total)
                }
            }

            // The files asked for (first few).
            Column {
                visible: recvCard.rp === "request" && !!recvCard.inc && !!recvCard.inc.files && recvCard.inc.files.length > 1
                width: parent.width
                spacing: 2
                Repeater {
                    model: recvCard.inc && recvCard.inc.files && recvCard.rp === "request" ? recvCard.inc.files.slice(0, 4) : []
                    Text {
                        required property var modelData
                        width: parent.width
                        leftPadding: 48  // under PageRow's title
                        text: modelData.name + "  ·  " + win.size(modelData.size)
                        elide: Text.ElideMiddle
                        font.family: Theme.uiFontFamily
                        font.pixelSize: Theme.fontSize - 2
                        color: Theme.textMuted
                    }
                }
                Text {
                    visible: !!recvCard.inc && !!recvCard.inc.files && recvCard.inc.files.length > 4
                    leftPadding: 48  // under PageRow's title
                    text: recvCard.inc && recvCard.inc.files ? "+ " + (recvCard.inc.files.length - 4) + " more" : ""
                    font.family: Theme.uiFontFamily
                    font.pixelSize: Theme.fontSize - 2
                    color: Theme.textDim
                }
            }

            // A text message.
            Rectangle {
                visible: recvCard.rp === "text"
                width: parent.width
                height: Math.min(msg.implicitHeight, 160) + 16
                radius: Theme.tileRadius
                color: Theme.controlFill
                Text {
                    id: msg
                    x: 10; y: 8
                    width: parent.width - 20
                    height: parent.height - 16
                    text: recvCard.inc && recvCard.inc.text ? recvCard.inc.text : ""
                    wrapMode: Text.Wrap
                    elide: Text.ElideRight
                    font.family: Theme.uiFontFamily
                    font.pixelSize: Theme.fontSize - 1
                    color: Theme.text
                }
            }

            Rectangle {
                visible: recvCard.rp === "receiving"
                width: parent.width
                height: Theme.trackHeight
                radius: Theme.trackRadius
                color: Theme.track
                Rectangle {
                    height: parent.height
                    radius: parent.radius
                    color: Theme.accent
                    width: recvCard.inc && recvCard.inc.total > 0 ? parent.width * Math.min(1, LocalSend.rreceived / recvCard.inc.total) : 0
                    Behavior on width { NumberAnimation { duration: Theme.dur(150) } }
                }
            }

            Row {
                anchors.right: parent.right
                spacing: 8
                // Only with a certificate to trust (a sender without one,
                // or no pyOpenSSL, can't be told apart from an impostor).
                SettingsButton {
                    visible: recvCard.rp === "request" && !!recvCard.inc && !!recvCard.inc.fp
                    centered: false
                    label: "Always accept"
                    onClicked: LocalSend.acceptAlways()
                }
                SettingsButton { visible: recvCard.rp === "request"; centered: false; label: "Decline"; onClicked: LocalSend.decline() }
                SettingsButton { visible: recvCard.rp === "request"; centered: false; accent: true; label: "Accept"; onClicked: LocalSend.accept() }
                SettingsButton { visible: recvCard.rp === "receiving"; centered: false; label: "Cancel"; onClicked: LocalSend.cancelReceive() }
                SettingsButton { visible: recvCard.rp === "done"; centered: false; label: "Show in folder"; onClicked: LocalSend.showReceived() }
                SettingsButton { visible: recvCard.rp === "done" && LocalSend.rpaths.length === 1; centered: false; accent: true; label: "Open"; onClicked: LocalSend.openReceived() }
                SettingsButton { visible: recvCard.rp === "text"; centered: false; label: "Close"; onClicked: LocalSend.dismissIncoming() }
                SettingsButton { visible: recvCard.rp === "text"; centered: false; accent: true; label: "Copy"; onClicked: LocalSend.copyText() }
                SettingsButton { visible: recvCard.rp === "failed"; centered: false; label: "Close"; onClicked: LocalSend.dismissIncoming() }
            }
        }
    }

    // --- send shelf -----------------------------------------------------
    Item {
        id: card
        visible: win.here && win.expanded
        anchors.horizontalCenter: parent.horizontalCenter
        y: recvCard.visible ? recvCard.height + 8 : 0
        width: 380
        height: content.implicitHeight + 2 * Theme.surfacePadding
        Behavior on height { NumberAnimation { duration: Theme.dur(160); easing.type: Easing.OutCubic } }

        HoverHandler { onHoveredChanged: LocalSend.hover = hovered }

        Squircle {
            id: bg
            anchors.fill: parent
            color: Theme.surfaceFor(win.screen)
            radius: Theme.surfaceSquircleRadius
            borderColor: Theme.surfaceBorder
            borderWidth: Theme.surfaceBorderWidth
            SurfaceAppear { target: bg; shown: card.visible }
        }

        // The whole card takes drops, not only the zone: a drop that lands
        // on the device list still counts.
        DropArea {
            id: drop
            anchors.fill: parent
            enabled: !LocalSend.busy
            onEntered: (d) => { if (d.hasUrls) LocalSend.dragEnter(win.modelData.name) }
            onExited: LocalSend.dragExit()
            onDropped: (d) => {
                // Copy, never the proposed Move: accepting a Move from a file
                // manager tells it to delete the original.
                d.accept(Qt.CopyAction)
                LocalSend.addUrls(d.urls)
            }
        }

        // --- expanded ---------------------------------------------------
        Column {
            id: content
            x: Theme.surfacePadding
            y: Theme.surfacePadding
            width: 380 - 2 * Theme.surfacePadding  // fixed: no reflow while the card folds
            spacing: Theme.sectionSpacing

            // Header
            Item {
                width: parent.width
                height: 28
                Row {
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 8
                    HeaderIcon { glyph: "\u{f048a}"; anchors.verticalCenter: parent.verticalCenter } // send
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: "Send to a device"
                        font.family: Theme.uiFontFamily
                        font.pixelSize: Theme.fontSize
                        font.bold: true
                        color: Theme.text
                    }
                }
                Rectangle {
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    width: 24; height: 24; radius: 12
                    color: closeArea.containsMouse ? Theme.hoverFill : "transparent"
                    border.color: Theme.controlBorder
                    border.width: 1
                    Text {
                        anchors.centerIn: parent
                        text: "\u{f0156}" // close
                        font.family: Theme.fontFamily
                        font.pixelSize: 12
                        color: Theme.text
                    }
                    MouseArea {
                        id: closeArea
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: LocalSend.close()
                    }
                }
            }

            // Drop zone / staged files
            Rectangle {
                id: zone
                width: parent.width
                height: LocalSend.files.length ? fileList.height + 16 : 96
                radius: Theme.tileRadius
                readonly property bool hot: drop.containsDrag
                color: hot ? Theme.selectedFill : Theme.controlFill
                border.color: hot ? Theme.accent : Theme.controlBorder
                border.width: hot ? 2 : 1
                Behavior on color { ColorAnimation { duration: 120 } }

                Column {
                    anchors.centerIn: parent
                    visible: !LocalSend.files.length
                    spacing: 6
                    // Wrapped: HeaderIcon anchors itself to its parent's
                    // verticalCenter, which a Column refuses.
                    Item {
                        anchors.horizontalCenter: parent.horizontalCenter
                        width: zoneIcon.implicitWidth
                        height: 22
                        HeaderIcon {
                            id: zoneIcon
                            glyph: "\u{f0214}" // file
                            inkHeight: 22
                            color: zone.hot ? Theme.accent : Theme.textMuted
                        }
                    }
                    Text {
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: zone.hot ? "Release to add" : "Drop files here"
                        font.family: Theme.uiFontFamily
                        font.pixelSize: Theme.fontSize - 1
                        color: Theme.textMuted
                    }
                }

                ListView {
                    id: fileList
                    visible: LocalSend.files.length > 0
                    x: 8; y: 8
                    width: parent.width - 16
                    height: Math.min(contentHeight, 4 * 32 + 3 * 2)
                    spacing: 2
                    clip: true
                    interactive: contentHeight > height
                    model: LocalSend.files
                    delegate: Item {
                        required property var modelData
                        width: fileList.width
                        height: 32
                        HeaderIcon {
                            id: fIcon
                            x: 4
                            anchors.verticalCenter: parent.verticalCenter
                            glyph: "\u{f0214}"
                            inkHeight: 14
                            color: Theme.textMuted
                        }
                        Text {
                            anchors.left: fIcon.right
                            anchors.leftMargin: 10
                            anchors.right: rm.left
                            anchors.rightMargin: 6
                            anchors.verticalCenter: parent.verticalCenter
                            text: modelData.name
                            elide: Text.ElideMiddle
                            font.family: Theme.uiFontFamily
                            font.pixelSize: Theme.fontSize - 1
                            color: Theme.text
                        }
                        Rectangle {
                            id: rm
                            visible: !LocalSend.busy
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            width: 22; height: 22; radius: 11
                            color: rmArea.containsMouse ? Theme.hoverFill : "transparent"
                            Text {
                                anchors.centerIn: parent
                                text: "\u{f0156}"
                                font.family: Theme.fontFamily
                                font.pixelSize: 11
                                color: Theme.textMuted
                            }
                            MouseArea {
                                id: rmArea
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: LocalSend.removeFile(modelData.path)
                            }
                        }
                    }
                }
            }
            SettingsCaption {
                visible: LocalSend.files.length > 0 && !win.transfer
                width: parent.width
                text: "Drop more files to add them."
            }

            // Devices
            Column {
                width: parent.width
                spacing: 6
                visible: !win.transfer

                Item {
                    width: parent.width
                    height: devLabel.implicitHeight
                    SectionLabel { id: devLabel; text: "Nearby devices" }
                    Text {
                        anchors.right: parent.right
                        anchors.top: parent.top
                        text: LocalSend.discovering ? "Searching…" : ""
                        font.family: Theme.uiFontFamily
                        font.pixelSize: Theme.fontSize - 3
                        color: Theme.textDim
                    }
                }
                Repeater {
                    model: LocalSend.deviceRows
                    PageRow {
                        id: devRow
                        required property var modelData
                        readonly property bool trusted: LocalSend.isTrusted(modelData.id)
                        compact: true
                        glyph: win.deviceGlyph(modelData.type)
                        title: modelData.alias
                        titleTail: devRow.trusted ? "Trusted" : ""
                        subtitle: modelData.offline ? "Not nearby"
                            : (modelData.model ? modelData.model + " · " : "") + modelData.ip
                        // Greyed (not inert, the trust button still works)
                        // while there's nothing to send or it's away.
                        opacity: !modelData.offline && LocalSend.files.length > 0 ? 1 : 0.55
                        clickable: !modelData.offline && LocalSend.files.length > 0
                        chevron: false
                        onClicked: LocalSend.send(modelData)

                        // Trust: what it sends is accepted without asking.
                        Rectangle {
                            width: 28; height: 28; radius: 14
                            color: trustArea.containsMouse ? Theme.hoverFill : "transparent"
                            Text {
                                anchors.centerIn: parent
                                text: devRow.trusted ? "\u{f0565}" : "\u{f0499}" // shield-check / shield-outline
                                font.family: Theme.fontFamily
                                font.pixelSize: 15
                                color: devRow.trusted ? Theme.accent : Theme.textMuted
                            }
                            MouseArea {
                                id: trustArea
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: LocalSend.toggleTrust(devRow.modelData.id, devRow.modelData.alias)
                            }
                        }
                    }
                }
                SettingsCaption {
                    visible: LocalSend.trusted.length > 0
                    width: parent.width
                    text: "Trusted devices can send to you without asking."
                }
                SettingsCaption {
                    visible: !LocalSend.devices.length
                    width: parent.width
                    text: LocalSend.discovering ? "Looking for devices with LocalSend open…"
                        : "No devices found. Open LocalSend on the other device, on the same network."
                }
            }

            // Transfer
            Column {
                width: parent.width
                spacing: 10
                visible: win.transfer

                PageRow {
                    compact: true
                    clickable: false
                    active: win.phase === "done"
                    glyph: win.phase === "done" ? "\u{f012c}" : win.phase === "error" ? "\u{f0026}"
                        : LocalSend.target ? win.deviceGlyph(LocalSend.target.type) : ""
                    busy: win.phase === "waiting"
                    title: LocalSend.target ? LocalSend.target.alias : ""
                    subtitle: win.phase === "waiting" ? "Waiting for it to accept…"
                        : win.phase === "sending" ? "Sending · " + win.size(LocalSend.sent) + " of " + win.size(LocalSend.total)
                        : win.phase === "done" ? "Sent"
                        : LocalSend.error
                    subtitleColor: win.phase === "error" ? Theme.critical : Theme.textMuted
                }
                Rectangle {
                    visible: win.phase === "sending" || win.phase === "waiting"
                    width: parent.width
                    height: Theme.trackHeight
                    radius: Theme.trackRadius
                    color: Theme.track
                    Rectangle {
                        height: parent.height
                        radius: parent.radius
                        color: Theme.accent
                        width: LocalSend.total > 0 ? parent.width * Math.min(1, LocalSend.sent / LocalSend.total) : 0
                        Behavior on width { NumberAnimation { duration: Theme.dur(150) } }
                    }
                }
                Row {
                    anchors.right: parent.right
                    spacing: 8
                    SettingsButton {
                        visible: LocalSend.busy
                        centered: false
                        label: "Cancel"
                        onClicked: LocalSend.cancel()
                    }
                    SettingsButton {
                        visible: win.phase === "error"
                        centered: false
                        label: "Back"
                        onClicked: { LocalSend.error = ""; LocalSend.phase = "staged" }
                    }
                    SettingsButton {
                        visible: win.phase === "error" && !!LocalSend.target
                        centered: false
                        accent: true
                        label: "Try again"
                        onClicked: { LocalSend.phase = "staged"; LocalSend.send(LocalSend.target) }
                    }
                    SettingsButton {
                        visible: win.phase === "done"
                        centered: false
                        accent: true
                        label: "Done"
                        onClicked: LocalSend.close()
                    }
                }
            }

            // Receiving: this PC as a LocalSend device for others.
            PageRow {
                visible: !win.transfer
                compact: true
                clickable: false
                toggles: recvSwitch
                glyph: "\u{f01da}" // download
                active: LocalSend.receiving
                title: "Receive files"
                subtitle: !LocalSend.receiveEnabled ? "Off"
                    : LocalSend.receiveError === "port" ? "The LocalSend app is receiving instead"
                    : LocalSend.receiving ? "Visible as " + LocalSend.alias + " · saves to " + LocalSend.folder.replace(Quickshell.env("HOME"), "~")
                    : "Starting…"
                Switch {
                    id: recvSwitch
                    checked: LocalSend.receiveEnabled
                    onToggled: LocalSend.setReceive(!LocalSend.receiveEnabled)
                }
            }
        }
    }
}
