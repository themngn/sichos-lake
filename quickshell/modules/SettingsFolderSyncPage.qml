import QtQuick
import Quickshell
import Quickshell.Io

// Settings > Folder Sync: Syncthing with room -- on/off, requests from other
// devices (an offered folder gets a path field here, unlike the Control
// Center's page), adding a folder (typed or picked with zenity's chooser) and
// whom it's shared with, every folder's state and sharing, adding a device
// by its ID, the Hub / auto-accept switches per device, and this device's
// name, ID and QR code. Everything is FolderSync (scripts/folder-sync.py,
// Syncthing's REST API), so changes made in Syncthing's own web UI or on the
// phone show here too.
Column {
    id: page
    spacing: Theme.sectionSpacing + 6

    property string section: ""

    Binding { target: FolderSync; property: "settingsShown"; value: true }

    // Removing takes a second click within a few seconds ("Remove?").
    property string confirm: ""
    Timer { id: confirmTimer; interval: 4000; onTriggered: page.confirm = "" }
    function confirmed(key) {
        if (page.confirm === key) { page.confirm = ""; return true }
        page.confirm = key
        confirmTimer.restart()
        return false
    }
    // A field inside a SettingsCard: the card already has the field's own
    // settingsFill, so on it a field read as plain text -- the buttons' tint.
    readonly property color inCardFill: Theme.settingsTint(Qt.rgba(1, 1, 1, 0.08))
    property bool qrShown: false
    // Who a new folder is shared with: every device unless unticked.
    property var newFolderSkip: []
    function newFolderDevices() {
        const ids = FolderSync.devices.map(d => d.id).filter(id => !page.newFolderSkip.includes(id))
        return ids.length === 0 ? "none" : ids.join(",")
    }

    // zenity's folder chooser (GTK, follows the dark theme). `pickTarget`
    // is the field the answer goes to.
    property var pickTarget: null
    function pick(field, start) {
        page.pickTarget = field
        let dir = (start || "").trim().replace(/^~/, Quickshell.env("HOME"))
        if (!dir) dir = Quickshell.env("HOME")
        picker.command = ["zenity", "--file-selection", "--directory", "--title=Choose a folder to sync",
            "--filename=" + dir.replace(/\/?$/, "/")]
        picker.running = true
    }
    Process {
        id: picker
        stdout: StdioCollector {
            onStreamFinished: {
                const p = this.text.trim()
                if (p && page.pickTarget) page.pickTarget.text = page.tilde(p)
            }
        }
    }
    function tilde(p) {
        const h = Quickshell.env("HOME")
        return p === h || p.startsWith(h + "/") ? "~" + p.slice(h.length) : p
    }

    // ── Status ──
    Column {
        width: page.width
        spacing: 6
        SettingsRow {
            glyph: "\u{f0d0b}"
            active: FolderSync.running
            busy: FolderSync.busy || (FolderSync.running && FolderSync.syncingFolders.length > 0)
            title: "Folder Sync"
            subtitle: FolderSync.error || FolderSync.statusError
                || [FolderSync.summary, FolderSync.running ? FolderSync.devicesText() : ""].filter(t => t).join(" · ")
            subtitleColor: FolderSync.error || FolderSync.statusError ? Theme.critical : Theme.textMuted
            available: FolderSync.installed
            Switch {
                checked: FolderSync.pending === "on" || (FolderSync.running && FolderSync.pending !== "off")
                    || FolderSync.service === "activating"
                opacity: FolderSync.busy ? 0.5 : 1
                onToggled: FolderSync.toggle()
            }
        }
        SettingsCaption {
            text: !FolderSync.installed ? "Syncthing isn't installed yet: run ./update.sh system in sichos-lake (or sudo dnf install syncthing)."
                : "Syncthing keeps folders the same on every device they're shared with, directly between them, with no cloud. "
                  + "An always-on device (a phone, a server) as the hub passes changes on while the others are off."
        }
    }

    // ── Requests ──
    Column {
        visible: FolderSync.running && FolderSync.requests > 0
        width: page.width
        spacing: 6
        SectionLabel { text: "Requests" }
        Repeater {
            model: FolderSync.pendingDevices
            delegate: SettingsRow {
                required property var modelData
                width: page.width
                clickable: false
                glyph: "\u{f0121}"
                title: (modelData.name || "A device") + " wants to connect"
                subtitle: modelData.id.slice(0, 15) + "…" + (modelData.address ? " · " + modelData.address : "")
                SettingsButton { label: "Ignore"; onClicked: FolderSync.dismissDevice(modelData.id) }
                SettingsButton { label: "Add device"; accent: true; onClicked: FolderSync.acceptDevice(modelData.id) }
            }
        }
        Repeater {
            model: FolderSync.pendingFolders
            delegate: SettingsCard {
                id: offer
                required property var modelData
                width: page.width
                glyph: "\u{f19e8}"
                title: modelData.label
                subtitle: "Offered by " + modelData.from.map(f => f.name).join(", ") + " · choose where it goes on this device"
                SettingsField {
                    id: offerPath
                color: page.inCardFill
                    glyph: "\u{f024b}"
                    placeholder: "~/Folder"
                    Component.onCompleted: text = FolderSync.suggestPath(offer.modelData.label)
                    onAccepted: FolderSync.acceptFolder(offer.modelData.id, text)
                    SettingsButton { label: "Choose…"; onClicked: page.pick(offerPath, offerPath.text.replace(/\/[^\/]*$/, "")) }
                }
                Row {
                    spacing: 6
                    SettingsButton {
                        centered: false
                        label: "Accept"
                        accent: true
                        busy: FolderSync.pending === "accept-folder"
                        onClicked: FolderSync.acceptFolder(offer.modelData.id, offerPath.text)
                    }
                    SettingsButton { centered: false; label: "Ignore"; onClicked: FolderSync.dismissFolder(offer.modelData.id) }
                }
            }
        }
        SettingsCaption {
            visible: FolderSync.pendingFolders.length > 0
            text: "An existing folder there is merged, not replaced: files on both sides are kept and the newer copy of a file wins."
        }
    }

    // ── Folders ──
    Column {
        visible: FolderSync.running
        width: page.width
        spacing: 6
        SectionLabel { text: "Folders" }
        SettingsCard {
            width: page.width
            glyph: "\u{f0257}"
            title: "Add a folder"
            subtitle: "It's created if it doesn't exist yet; the other devices are offered it"
            SettingsField {
                id: newPath
                color: page.inCardFill
                glyph: "\u{f024b}"
                placeholder: "~/Documents/Notes"
                onAccepted: addBtn.clicked()
                SettingsButton { label: "Choose…"; onClicked: page.pick(newPath, newPath.text) }
            }
            SettingsField {
                id: newLabel
                color: page.inCardFill
                glyph: "\u{f0d0b}"
                placeholder: "Name on every device (default: the folder's name)"
                onAccepted: addBtn.clicked()
            }
            Flow {
                visible: FolderSync.devices.length > 0
                width: parent.width
                spacing: 6
                Text {
                    height: Theme.controlHeight + 4
                    verticalAlignment: Text.AlignVCenter
                    text: "Share with"
                    color: Theme.textMuted
                    font.family: Theme.uiFontFamily
                    font.pixelSize: Theme.fontSize - 1
                }
                Repeater {
                    model: FolderSync.devices
                    delegate: SettingsButton {
                        required property var modelData
                        centered: false
                        label: modelData.name
                        accent: !page.newFolderSkip.includes(modelData.id)
                        onClicked: page.newFolderSkip = accent ? page.newFolderSkip.concat([modelData.id])
                            : page.newFolderSkip.filter(id => id !== modelData.id)
                    }
                }
            }
            SettingsButton {
                id: addBtn
                centered: false
                label: "Add folder"
                accent: newPath.text.trim() !== ""
                busy: FolderSync.pending === "add-folder"
                onClicked: {
                    if (newPath.text.trim() === "") { newPath.focusField(); return }
                    FolderSync.addFolder(newPath.text.trim(), newLabel.text.trim(), page.newFolderDevices())
                }
            }
            // Clear the form once the folder shows up in the list.
            Connections {
                target: FolderSync
                function onFoldersChanged() {
                    const p = newPath.text.trim().replace(/^~/, Quickshell.env("HOME")).replace(/\/+$/, "")
                    if (p && FolderSync.folders.some(f => f.path.replace(/^~/, Quickshell.env("HOME")) === p)) {
                        newPath.text = ""
                        newLabel.text = ""
                        page.newFolderSkip = []
                    }
                }
            }
        }
        Repeater {
            model: FolderSync.folders
            delegate: SettingsCard {
                id: folder
                required property var modelData
                width: page.width
                glyph: modelData.paused ? "\u{f03e4}" : modelData.error ? "\u{f04e7}" : "\u{f024b}"
                active: !modelData.paused && !modelData.error && modelData.completion >= 100
                title: modelData.label
                titleTail: modelData.type === "sendonly" ? "Send only" : modelData.type === "receiveonly" ? "Receive only" : ""
                subtitle: modelData.path + " · " + FolderSync.folderState(modelData)
                    + (modelData.globalFiles > 0 ? " · " + modelData.globalFiles + (modelData.globalFiles === 1 ? " file" : " files") : "")
                subtitleColor: modelData.error ? Theme.critical : Theme.textMuted
                glyphClickable: true
                onGlyphClicked: FolderSync.openFolder(modelData.path)
                trailing: [
                    SettingsButton { label: "Open"; onClicked: FolderSync.openFolder(folder.modelData.path) },
                    SettingsButton {
                        label: folder.modelData.paused ? "Resume" : "Pause"
                        onClicked: FolderSync.setFolderPaused(folder.modelData.id, !folder.modelData.paused)
                    },
                    SettingsButton {
                        visible: !folder.modelData.paused
                        label: "Rescan"
                        onClicked: FolderSync.rescan(folder.modelData.id)
                    },
                    SettingsButton {
                        label: page.confirm === "f:" + folder.modelData.id ? "Stop syncing?" : "Remove"
                        onClicked: if (page.confirmed("f:" + folder.modelData.id)) FolderSync.removeFolder(folder.modelData.id)
                    }
                ]
                Flow {
                    visible: FolderSync.devices.length > 0
                    width: parent.width
                    spacing: 6
                    Repeater {
                        model: FolderSync.devices
                        delegate: SettingsButton {
                            required property var modelData
                            readonly property bool on: folder.modelData.devices.includes(modelData.id)
                            centered: false
                            label: modelData.name
                            accent: on
                            onClicked: FolderSync.setShared(folder.modelData.id, modelData.id, !on)
                        }
                    }
                }
            }
        }
        SettingsCaption {
            text: FolderSync.devices.length === 0 ? "Add a device below to share folders with it."
                : "Highlighted devices get the folder. Removing a folder only stops syncing it: its files stay on every device."
        }
    }

    // ── Devices ──
    Column {
        visible: FolderSync.running
        width: page.width
        spacing: 6
        SectionLabel { text: "Devices" }
        Repeater {
            model: FolderSync.devices
            delegate: SettingsCard {
                id: dev
                required property var modelData
                width: page.width
                glyph: "\u{f0121}"
                active: modelData.connected && !modelData.paused
                title: modelData.name
                titleTail: modelData.introducer ? "Hub" : ""
                subtitle: [modelData.paused ? "Paused" : FolderSync.lastSeenText(dev.modelData),
                    modelData.connected ? modelData.address : modelData.addresses.join(", "),
                    FolderSync.shortId(modelData.id)].filter(t => t).join(" · ")
                trailing: [
                    SettingsButton {
                        label: page.confirm === "d:" + dev.modelData.id ? "Remove?" : "Remove"
                        onClicked: if (page.confirmed("d:" + dev.modelData.id)) FolderSync.removeDevice(dev.modelData.id)
                    }
                ]
                Flow {
                    width: parent.width
                    spacing: 6
                    SettingsButton {
                        centered: false
                        label: "Hub"
                        accent: dev.modelData.introducer
                        onClicked: FolderSync.setDevice(dev.modelData.id, "introducer", !dev.modelData.introducer)
                    }
                    SettingsButton {
                        centered: false
                        label: "Accept its folders"
                        accent: dev.modelData.autoAccept
                        onClicked: FolderSync.setDevice(dev.modelData.id, "autoAccept", !dev.modelData.autoAccept)
                    }
                    SettingsButton {
                        centered: false
                        label: dev.modelData.paused ? "Resume" : "Pause"
                        onClicked: FolderSync.setDevice(dev.modelData.id, "paused", !dev.modelData.paused)
                    }
                }
            }
        }
        SettingsCaption {
            visible: FolderSync.devices.length > 0
            text: "Hub: the devices it's connected to are added here too, so pairing each PC with the hub is enough. "
                + "Accept its folders: folders it offers are added without asking, under ~/ by their name."
        }
        SettingsCard {
            width: page.width
            glyph: "\u{f0121}"
            title: "Add a device"
            subtitle: "Its ID is in its Syncthing app: on Android, Settings › Show device ID"
            SettingsField {
                id: devId
                color: page.inCardFill
                placeholder: "XXXXXXX-XXXXXXX-XXXXXXX-XXXXXXX-XXXXXXX-XXXXXXX-XXXXXXX-XXXXXXX"
                onAccepted: devAdd.clicked()
            }
            SettingsField {
                id: devName
                color: page.inCardFill
                placeholder: "Name (default: the one it gives itself)"
                onAccepted: devAdd.clicked()
            }
            SettingsField {
                id: devAddr
                color: page.inCardFill
                placeholder: "Address, optional: a hostname or IP (found on the network otherwise)"
                onAccepted: devAdd.clicked()
            }
            SettingsButton {
                id: devAdd
                centered: false
                label: "Add device"
                accent: devId.text.trim() !== ""
                busy: FolderSync.pending === "add-device"
                onClicked: {
                    if (devId.text.trim() === "") { devId.focusField(); return }
                    FolderSync.addDevice(devId.text, devName.text, devAddr.text)
                }
            }
            Connections {
                target: FolderSync
                function onDevicesChanged() {
                    const id = devId.text.trim().toUpperCase()
                    if (id && FolderSync.devices.some(d => d.id === id)) {
                        devId.text = ""
                        devName.text = ""
                        devAddr.text = ""
                    }
                }
            }
        }
    }

    // ── This device ──
    Column {
        visible: FolderSync.running
        width: page.width
        spacing: 6
        SectionLabel { text: "This device" }
        SettingsField {
            id: myName
            glyph: "\u{f0d0b}"
            placeholder: "This device's name"
            text: FolderSync.myName
            onAccepted: FolderSync.rename(text)
            // Saved when the field is left, too -- there's no Save button.
            Connections {
                target: myName.input
                function onActiveFocusChanged() { if (!myName.input.activeFocus) FolderSync.rename(myName.text) }
            }
        }
        SettingsCard {
            width: page.width
            glyph: "\u{f0432}"
            title: "Device ID"
            subtitle: FolderSync.myID
            trailing: [
                SettingsButton { label: "Copy"; onClicked: FolderSync.copyId() },
                SettingsButton {
                    label: page.qrShown ? "Hide QR code" : "QR code"
                    onClicked: {
                        page.qrShown = !page.qrShown
                        if (page.qrShown && FolderSync.qrRev === 0) FolderSync.makeQr()
                    }
                }
            ]
            // Black on white with a quiet zone, whatever the theme: what
            // phone cameras read reliably.
            Rectangle {
                visible: page.qrShown
                width: 212
                height: 212
                radius: Theme.controlRadius
                color: "white"
                Image {
                    anchors.centerIn: parent
                    width: 196
                    height: 196
                    visible: FolderSync.qrRev > 0
                    source: FolderSync.qrRev > 0 ? "file://" + FolderSync.qrPath + "?" + FolderSync.qrRev : ""
                    cache: false
                    smooth: false
                    fillMode: Image.PreserveAspectFit
                }
                Text {
                    visible: FolderSync.qrRev === 0
                    anchors.centerIn: parent
                    width: parent.width - 24
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.WordWrap
                    text: FolderSync.qrError || "…"
                    color: Theme.textOnLight
                    font.family: Theme.uiFontFamily
                    font.pixelSize: Theme.fontSize - 2
                }
            }
        }
        SettingsCaption {
            text: "To pair a phone: in its Syncthing app add a device and scan this code, then accept it here under Requests."
        }
    }

    // ── More ──
    Column {
        visible: FolderSync.installed
        width: page.width
        spacing: 6
        SectionLabel { text: "More" }
        SettingsRow {
            clickable: false
            glyph: "\u{f1a11}"
            title: "Firewall"
            subtitle: "Lets other devices on the network reach this one directly (ports 22000, 21027)"
            SettingsButton {
                label: "Allow Syncthing"
                busy: FolderSync.pending === "firewall"
                onClicked: FolderSync.openFirewall()
            }
        }
        SettingsRow {
            visible: FolderSync.running
            glyph: "\u{f059f}"
            title: "Syncthing web interface"
            subtitle: "Ignore patterns, versioning and everything else · " + FolderSync.guiUrl
            chevron: true
            onClicked: FolderSync.openWebUi()
            onMore: FolderSync.openWebUi()
        }
    }
}
