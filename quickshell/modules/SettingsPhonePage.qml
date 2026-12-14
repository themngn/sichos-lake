import QtQuick
import Quickshell
import Quickshell.Hyprland

// Settings > Phone: the Control Center's Phone page split into its four
// parts -- Link & Pairing (the sichlink daemon, the paired phone, other
// phones to pair), Mirror (PhoneMirrorState: start/show/stop, phone audio,
// the saved PIN, dock side), Display & Drive (the phone as a monitor, its
// storage at ~/Phone) and Notifications (which phone apps show here).
// Everything is Sichlink / PhoneMirrorState; the PIN field is a plain
// TextInput (a real window, no keySink).
Column {
    id: page
    spacing: Theme.sectionSpacing + 6

    property string section: ""
    function shows(s) { return page.section === "" || page.section === s }

    Binding { target: Sichlink; property: "settingsShown"; value: true }

    readonly property var phone: Sichlink.phone
    readonly property bool online: !!page.phone && page.phone.connected
    readonly property bool mirrorable: !!page.phone && Sichlink.canMirror(page.phone)

    // ── Link & Pairing ──
    Column {
        visible: page.shows("phone-link")
        width: page.width
        spacing: 6
        SettingsRow {
            clickable: false
            glyph: "\u{f0339}"
            active: Sichlink.running
            busy: Sichlink.busy
            title: "Phone Link"
            subtitle: !Sichlink.installed ? "Not installed (see ~/Work/sichos/sichlink); the mirror still works over USB"
                : Sichlink.busy ? Sichlink.stateText
                : !Sichlink.running ? "Off · the mirror still works over USB"
                : Sichlink.devices.length === 0 ? "Searching… open the sichlink app on the phone, on the same Wi-Fi"
                : Sichlink.stateText
            Switch {
                visible: Sichlink.installed
                checked: Sichlink.busy ? Sichlink._wantOn : Sichlink.running
                onToggled: Sichlink.setEnabled(!(Sichlink.busy ? Sichlink._wantOn : Sichlink.running))
            }
        }
    }
    Column {
        visible: page.shows("phone-link") && !!page.phone
        width: page.width
        spacing: 6
        SectionLabel { text: "Paired phone" }
        Rectangle {
            width: parent.width
            height: 132
            radius: Theme.controlRadius
            color: Theme.settingsFill
            // A phone-shaped preview of its wallpaper at its screen's ratio
            Rectangle {
                id: shape
                readonly property real ratio: page.phone && page.phone.screen_width > 0 && page.phone.screen_height > 0
                    ? page.phone.screen_width / page.phone.screen_height : 0.46
                x: 14
                anchors.verticalCenter: parent.verticalCenter
                height: 108
                width: Math.round(height * shape.ratio)
                radius: 10
                color: Qt.rgba(1, 1, 1, 0.08)
                clip: true
                Image {
                    anchors.fill: parent
                    anchors.margins: 2
                    source: page.phone ? Sichlink.wallpaperUrl(page.phone) : ""
                    fillMode: Image.PreserveAspectCrop
                    asynchronous: true
                    cache: false
                }
            }
            Column {
                anchors.left: shape.right
                anchors.leftMargin: 16
                anchors.right: parent.right
                anchors.rightMargin: 14
                anchors.verticalCenter: parent.verticalCenter
                spacing: 4
                Text {
                    text: page.phone ? page.phone.name : ""
                    color: Theme.text
                    font.family: Theme.uiFontFamily
                    font.pixelSize: Theme.fontSize + 2
                    font.bold: true
                }
                Text {
                    text: page.phone ? [page.online ? "Connected" : "Away", Sichlink.batteryText(page.phone), Sichlink.lockText(page.phone)]
                        .filter(t => t).join(" · ") : ""
                    color: Theme.textMuted
                    font.family: Theme.uiFontFamily
                    font.pixelSize: Theme.fontSize - 1
                }
                Text {
                    text: page.phone ? [Sichlink.adbText(page.phone), page.phone.bt_link === true ? "Bluetooth link" : ""]
                        .filter(t => t).join(" · ") : ""
                    color: Theme.textDim
                    font.family: Theme.uiFontFamily
                    font.pixelSize: Theme.fontSize - 2
                }
                Row {
                    spacing: 8
                    topPadding: 4
                    SettingsButton {
                        visible: page.online && !!page.phone && page.phone.locked
                        label: "Wake"
                        onClicked: Sichlink.wake(page.phone.id)
                    }
                    SettingsButton {
                        label: "Unpair"
                        onClicked: Sichlink.unpair(page.phone.id)
                    }
                }
            }
        }
    }
    Column {
        visible: page.shows("phone-link") && Sichlink.others.length > 0
        width: page.width
        spacing: 6
        SectionLabel { text: page.phone ? "Other phones" : "Phones nearby" }
        Repeater {
            model: Sichlink.others
            delegate: Column {
                id: entry
                required property var modelData
                readonly property bool pairing: Sichlink.pairingId === entry.modelData.id
                width: page.width
                spacing: 4
                SettingsRow {
                    compact: true
                    clickable: false
                    glyph: "\u{f011c}"
                    active: entry.modelData.connected
                    title: entry.modelData.name
                    subtitle: entry.modelData.trusted ? (entry.modelData.connected ? "Paired · connected" : "Paired · away")
                        : entry.modelData.connected ? "Not paired" : "Away"
                    SettingsButton {
                        visible: entry.modelData.connected && !entry.modelData.trusted && !entry.pairing
                        accent: true
                        label: "Pair"
                        onClicked: Sichlink.pair(entry.modelData.id)
                    }
                    SettingsButton {
                        visible: entry.modelData.trusted
                        label: "Unpair"
                        onClicked: Sichlink.unpair(entry.modelData.id)
                    }
                }
                Text {
                    visible: entry.pairing
                    x: 24
                    width: page.width - 24
                    wrapMode: Text.WordWrap
                    text: Sichlink.pairError ? Sichlink.pairError
                        : Sichlink.pairCode ? "Check the phone shows " + Sichlink.pairCode.slice(0, 3) + " " + Sichlink.pairCode.slice(3) + " and accept there"
                        : "Asking the phone…"
                    color: Sichlink.pairError ? Theme.critical : Theme.text
                    font.family: Theme.uiFontFamily
                    font.pixelSize: Theme.fontSize
                    font.bold: Sichlink.pairCode !== ""
                }
            }
        }
    }

    // ── Mirror ──
    property bool pinEditing: false
    Column {
        visible: page.shows("phone-mirror")
        width: page.width
        spacing: 6
        SectionLabel { text: "Mirror" }
        SettingsRow {
            clickable: false
            glyph: "\u{f0e51}"
            active: PhoneMirrorState.open
            busy: PhoneMirrorState.loading
            title: PhoneMirrorState.loading ? "Starting…" : !PhoneMirrorState.open ? "Not mirroring"
                : PhoneMirrorState.collapsed ? "Mirroring · hidden at the screen edge" : "Mirroring · on screen"
            subtitle: !PhoneMirrorState.open && !!page.phone && !page.mirrorable ? Sichlink.adbText(page.phone) + " · or plug it in"
                : "The phone in a window docked to the screen edge (SUPER+X)"
            SettingsButton {
                visible: !PhoneMirrorState.open
                accent: true
                label: PhoneMirrorState.loading ? "Starting…" : "Start mirror"
                onClicked: PhoneMirrorState.start(Hyprland.focusedMonitor ? Hyprland.focusedMonitor.name : "")
            }
            SettingsButton {
                visible: PhoneMirrorState.open
                label: PhoneMirrorState.collapsed ? "Show" : "Hide"
                onClicked: PhoneMirrorState.collapsed ? PhoneMirrorState.expand() : PhoneMirrorState.collapse()
            }
            SettingsButton {
                visible: PhoneMirrorState.open
                label: "Stop"
                onClicked: PhoneMirrorState.close()
            }
        }
        SettingsRow {
            visible: PhoneMirrorState.open
            clickable: false
            glyph: "\u{f057e}"
            active: PhoneMirrorState.audio
            title: "Phone audio on this PC"
            subtitle: "While the mirror is open"
            Switch {
                checked: PhoneMirrorState.audio
                onToggled: PhoneMirrorState.setAudio(!PhoneMirrorState.audio)
            }
        }
        SettingsRow {
            clickable: false
            glyph: "\u{f0306}"
            active: PhoneMirrorState.pinSaved
            title: PhoneMirrorState.pinSaved ? "PIN saved" : "No PIN saved"
            subtitle: "Typed for you when the mirror finds the phone locked; kept in the login keyring"
            SettingsButton {
                visible: !page.pinEditing
                accent: !PhoneMirrorState.pinSaved
                label: PhoneMirrorState.pinSaved ? "Change" : "Set PIN"
                onClicked: { page.pinEditing = true; Qt.callLater(() => pinField.focusField()) }
            }
            SettingsButton {
                visible: PhoneMirrorState.pinSaved && !page.pinEditing
                label: "Forget"
                onClicked: PhoneMirrorState.forgetPin()
            }
        }
        SettingsField {
            id: pinField
            visible: page.pinEditing
            echoMode: TextInput.Password
            glyph: "\u{f0306}" // nf-md-key
            placeholder: "The phone's PIN (digits)"
            input.inputMethodHints: Qt.ImhDigitsOnly
            input.validator: RegularExpressionValidator { regularExpression: /[0-9]{0,16}/ }
            onAccepted: saveBtn.clicked()
            onEscaped: { text = ""; page.pinEditing = false }
            SettingsButton {
                label: "Cancel"
                onClicked: { pinField.text = ""; page.pinEditing = false }
            }
            SettingsButton {
                id: saveBtn
                accent: true
                label: "Save"
                onClicked: {
                    if (pinField.text.length < 4) return
                    PhoneMirrorState.storePin(pinField.text)
                    pinField.text = ""
                    page.pinEditing = false
                }
            }
        }
        SettingsRow {
            clickable: false
            glyph: "\u{f04e1}"
            title: "Dock side"
            subtitle: "Which screen edge the mirror sits on"
            SettingsSegmented {
                options: [{ value: "left", label: "Left" }, { value: "right", label: "Right" }]
                current: PhoneMirrorState.side
                onPicked: v => { if (v !== PhoneMirrorState.side) PhoneMirrorState.toggleSide() }
            }
        }
    }

    // ── Display & Drive ──
    Column {
        visible: page.shows("phone-display")
        width: page.width
        spacing: 6
        SettingsCaption {
            visible: !page.phone || !Sichlink.running
            text: "Needs Phone Link on and a paired phone (Link & Pairing)."
        }
        SectionLabel { visible: !!page.phone && Sichlink.running; text: "Display" }
        SettingsRow {
            visible: !!page.phone && Sichlink.running
            clickable: false
            glyph: "\u{f0379}"
            active: Sichlink.displayOn
            busy: Sichlink.displayStarting && !Sichlink.displayOn
            title: Sichlink.displayOn ? "The phone is a monitor" : Sichlink.displayStarting ? "Starting…" : "Use the phone as a monitor"
            subtitle: !page.phone ? "" : Sichlink.displayError ? Sichlink.displayError
                : !page.mirrorable && !Sichlink.displayOn ? Sichlink.adbText(page.phone)
                : Sichlink.displayStarting && !Sichlink.displayOn && page.phone.locked ? "Unlock the phone to show the display"
                : Sichlink.displayOn ? "Touch works as a mouse: tap, drag, long press = right click, two fingers = scroll"
                : "An extra screen beside this one, streamed to the phone"
            subtitleColor: Sichlink.displayError ? Theme.critical : Theme.textMuted
            SettingsButton {
                accent: !Sichlink.displayOn && !Sichlink.displayStarting
                label: Sichlink.displayOn ? "Stop" : Sichlink.displayStarting ? "Cancel" : "Start"
                opacity: page.mirrorable || Sichlink.displayOn || Sichlink.displayStarting ? 1 : 0.5
                onClicked: {
                    if (Sichlink.displayOn || Sichlink.displayStarting) Sichlink.setDisplay(false)
                    else if (page.mirrorable) Sichlink.setDisplay(true)
                }
            }
        }
        SectionLabel { visible: !!page.phone && Sichlink.running; text: "Drive"; topPadding: 12 }
        SettingsRow {
            visible: !!page.phone && Sichlink.running
            clickable: false
            glyph: "\u{f02ca}"
            active: Sichlink.driveMounted
            busy: Sichlink.driveBusy
            title: Sichlink.driveBusy ? (Sichlink.drivePath ? "Unmounting…" : "Mounting…")
                : Sichlink.driveMounted ? "Mounted at " + Sichlink.drivePath.replace(Quickshell.env("HOME"), "~")
                : Sichlink.drivePath ? "Waiting for the phone" : "Phone storage as a drive"
            subtitle: !page.phone ? "" : Sichlink.driveError ? Sichlink.driveError
                : Sichlink.drivePath && !Sichlink.driveMounted ? (page.phone.mount_error || "Comes back by itself whenever the phone does")
                : "Over Phone Link's own connection; works while the phone is locked"
            subtitleColor: Sichlink.driveError ? Theme.critical : Theme.textMuted
            SettingsButton {
                visible: !Sichlink.drivePath
                accent: true
                label: "Mount"
                opacity: page.online ? 1 : 0.5
                onClicked: if (page.online) Sichlink.setDrive(true)
            }
            SettingsButton {
                visible: !!Sichlink.drivePath
                label: "Open"
                opacity: Sichlink.driveMounted ? 1 : 0.5
                onClicked: Sichlink.openDrive()
            }
            SettingsButton {
                visible: !!Sichlink.drivePath
                label: "Unmount"
                onClicked: Sichlink.setDrive(false)
            }
        }
    }

    // ── Notifications ──
    Column {
        visible: page.shows("phone-notifications")
        width: page.width
        spacing: 6
        SettingsCaption {
            visible: !page.phone || !Sichlink.running
            text: "Needs Phone Link on and a paired phone (Link & Pairing)."
        }
        SettingsRow {
            visible: !!page.phone && Sichlink.running
            clickable: false
            glyph: "\u{f009a}"
            active: Sichlink.notifOn
            title: "Show phone notifications here"
            subtitle: Sichlink.notifOn ? "As ordinary notifications, with a phone badge; clicking one opens it on the phone" : "Off"
            Switch {
                checked: Sichlink.notifOn
                onToggled: Sichlink.setNotifications(!Sichlink.notifOn)
            }
        }
        SettingsRow {
            visible: !!page.phone && Sichlink.running && Sichlink.notifOn && Sichlink.notifAccess === false
            clickable: false
            glyph: "\u{f0483}"
            title: "The phone hasn't allowed access"
            subtitle: Sichlink.notifAllowError || "Grants the sichlink app notification access over adb"
            subtitleColor: Sichlink.notifAllowError ? Theme.critical : Theme.textMuted
            SettingsButton {
                accent: true
                label: Sichlink.notifAllowBusy ? "Allowing…" : "Allow"
                onClicked: if (!Sichlink.notifAllowBusy) Sichlink.allowNotifications()
            }
        }
        SectionLabel {
            visible: !!page.phone && Sichlink.running && Sichlink.notifOn && Sichlink.notifApps.length > 0
            topPadding: 12
            text: "Apps" + (Sichlink.notifMutedCount > 0 ? " · " + Sichlink.notifMutedCount + " muted" : "")
        }
        Repeater {
            model: !!page.phone && Sichlink.running && Sichlink.notifOn ? Sichlink.notifApps : []
            delegate: SettingsRow {
                required property var modelData
                compact: true
                clickable: false
                // No accent badge behind the app's own icon (it framed every
                // icon in a coloured square); the switch and the dimmed icon
                // already say shown/muted. The icon fills the slot instead.
                glyph: "\u{f011c}"
                badge: Image {
                    visible: status === Image.Ready
                    anchors.centerIn: parent
                    width: 24
                    height: 24
                    sourceSize: Qt.size(48, 48)
                    asynchronous: true
                    opacity: modelData.muted ? 0.5 : 1
                    source: modelData.icon ? "file://" + modelData.icon : ""
                }
                title: modelData.label
                subtitle: modelData.muted ? "Muted" : "Shown"
                Switch {
                    checked: !modelData.muted
                    onToggled: Sichlink.muteApp(modelData.package, !modelData.muted)
                }
            }
        }
        SettingsCaption {
            visible: !!page.phone && Sichlink.running && Sichlink.notifOn && Sichlink.notifApps.length === 0
            text: "Apps show up here once they've sent a notification."
        }
    }
}
