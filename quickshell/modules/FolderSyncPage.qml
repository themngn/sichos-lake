import QtQuick
import Quickshell

// The Control Center's Folder Sync page ("qs-sync", the Folder Sync tile's
// chevron): Syncthing on/off, requests from other devices (accept or
// ignore), each folder with how far along it is, and the devices. State is
// FolderSync.qml's. Adding a folder or a device, picking where an offered
// folder goes and sharing per device take a text field or more room, so
// they're on Settings > Folder Sync (the last row) -- a popup can only take
// text through the keySink, and a path is a lot to type there.
MorphContent {
    id: page
    property real contentWidth: 360
    signal back()

    implicitWidth: page.contentWidth + 2 * Theme.surfacePadding
    implicitHeight: column.implicitHeight + 2 * Theme.surfacePadding

    function openSettings() {
        ShellState.activePopup = ""
        SettingsState.open("foldersync")
    }

    Column {
        id: column
        anchors.centerIn: parent
        width: page.contentWidth
        spacing: Theme.sectionSpacing

        PageHeader {
            title: "Folder Sync"
            onBack: page.back()
            Switch {
                visible: FolderSync.installed
                checked: FolderSync.pending === "on" || (FolderSync.running && FolderSync.pending !== "off")
                    || FolderSync.service === "activating"
                opacity: FolderSync.busy ? 0.5 : 1
                onToggled: FolderSync.toggle()
            }
        }

        PageRow {
            clickable: FolderSync.running
            glyph: FolderSync.problemFolders.length > 0 ? "\u{f04e7}" : "\u{f0d0b}"
            active: FolderSync.running
            busy: FolderSync.busy || (FolderSync.running && FolderSync.syncingFolders.length > 0)
            title: FolderSync.running && FolderSync.myName ? FolderSync.myName : "Folder Sync"
            subtitle: FolderSync.error || FolderSync.statusError
                || [FolderSync.summary, FolderSync.devicesText()].filter(t => t).join(" · ")
            subtitleColor: FolderSync.error || FolderSync.statusError ? Theme.critical : Theme.textMuted
            onClicked: FolderSync.openWebUi()
        }
        Text {
            visible: !FolderSync.installed || (FolderSync.loaded && !FolderSync.running && FolderSync.folders.length === 0)
            width: parent.width
            wrapMode: Text.WordWrap
            text: !FolderSync.installed ? "Syncthing isn't installed yet: run ./update.sh system in sichos-lake"
                : "Keeps folders the same on your PCs and phone, directly between them. Turn it on, then add a device and a folder in Settings"
            color: Theme.textDim
            font.family: Theme.uiFontFamily
            font.pixelSize: Theme.fontSize - 3
        }

        // --- Requests: a device wanting to connect, a folder offered ---
        Column {
            visible: FolderSync.running && FolderSync.requests > 0
            width: parent.width
            spacing: 4
            SectionLabel { text: "Requests" }
            Repeater {
                model: FolderSync.pendingDevices
                delegate: PageRow {
                    required property var modelData
                    width: parent.width
                    compact: true
                    clickable: false
                    glyph: "\u{f0121}"
                    title: modelData.name || FolderSync.shortId(modelData.id)
                    subtitle: "Wants to connect · " + FolderSync.shortId(modelData.id)
                    SmallButton { label: "Ignore"; onClicked: FolderSync.dismissDevice(modelData.id) }
                    SmallButton { label: "Add"; selected: true; onClicked: FolderSync.acceptDevice(modelData.id) }
                }
            }
            Repeater {
                model: FolderSync.pendingFolders
                delegate: PageRow {
                    required property var modelData
                    width: parent.width
                    compact: true
                    clickable: false
                    glyph: "\u{f19e8}"
                    title: modelData.label
                    subtitle: "From " + modelData.from.map(f => f.name).join(", ") + " · to " + FolderSync.suggestPath(modelData.label)
                    SmallButton { label: "Elsewhere…"; onClicked: page.openSettings() }
                    SmallButton {
                        label: "Accept"
                        selected: true
                        onClicked: FolderSync.acceptFolder(modelData.id, FolderSync.suggestPath(modelData.label))
                    }
                }
            }
        }

        // --- Folders ---
        Column {
            visible: FolderSync.running && FolderSync.folders.length > 0
            width: parent.width
            spacing: 4
            SectionLabel { text: "Folders" }
            Repeater {
                model: FolderSync.folders
                delegate: PageRow {
                    required property var modelData
                    readonly property bool syncing: !modelData.paused && modelData.state !== "idle" && modelData.state !== "error"
                    width: parent.width
                    compact: true
                    glyph: modelData.paused ? "\u{f03e4}" : modelData.error ? "\u{f04e7}" : "\u{f024b}"
                    active: !modelData.paused && !modelData.error && modelData.completion >= 100
                    busy: syncing
                    title: modelData.label
                    subtitle: FolderSync.folderState(modelData)
                        + (modelData.deviceNames.length ? " · " + modelData.deviceNames.join(", ") : "")
                    subtitleColor: modelData.error ? Theme.critical : Theme.textMuted
                    onClicked: FolderSync.openFolder(modelData.path)
                    SmallButton {
                        label: modelData.paused ? "Resume" : "Pause"
                        onClicked: FolderSync.setFolderPaused(modelData.id, !modelData.paused)
                    }
                }
            }
        }

        // --- Devices ---
        Column {
            visible: FolderSync.running && FolderSync.devices.length > 0
            width: parent.width
            spacing: 4
            SectionLabel { text: "Devices" }
            Repeater {
                model: FolderSync.devices
                delegate: PageRow {
                    required property var modelData
                    width: parent.width
                    compact: true
                    clickable: false
                    glyph: "\u{f0121}"
                    active: modelData.connected && !modelData.paused
                    title: modelData.name
                    titleTail: modelData.introducer ? "Hub" : ""
                    subtitle: modelData.paused ? "Paused" : FolderSync.lastSeenText(modelData)
                        + (modelData.connected && modelData.completion >= 0 && modelData.completion < 100
                            ? " · " + Math.floor(modelData.completion) + "% synced" : "")
                }
            }
        }

        PageRow {
            glyph: "\u{f0257}"
            title: "Folder Sync settings"
            subtitle: "Add folders and devices, this device's ID"
            chevron: true
            onClicked: page.openSettings()
            onMore: page.openSettings()
        }
    }
}
