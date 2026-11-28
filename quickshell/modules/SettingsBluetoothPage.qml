import QtQuick
import Quickshell
import Quickshell.Bluetooth

// Settings > Bluetooth: power (ShellState.setBluetooth -- persisted, since
// BlueZ's AutoEnable re-powers it every boot otherwise), being visible to
// nearby devices, my devices (click = connect/disconnect, Forget) and a
// search for new ones. Device logic is BluetoothDevices, shared with the
// Control Center's menu. Pairing prompts come from BluetoothAgent (the
// bt-agent.py BlueZ agent); unlike the bar's menu, this window has keyboard
// focus, so a PIN goes into a real TextInput.
Column {
    id: page
    property string section: "" // set by SettingsWindow; no subpages here
    spacing: Theme.sectionSpacing + 6

    readonly property var adapter: BluetoothDevices.adapter
    readonly property bool on: BluetoothDevices.enabled
    readonly property var request: BluetoothAgent.request
    readonly property var display: BluetoothAgent.display

    // Search runs 30s, then stops by itself (scanning costs power and
    // slows connected audio down); left running when the page closes would
    // be the same waste, so stop it then too -- but only if started here.
    property bool _scanHere: false
    readonly property bool scanning: !!(page.adapter && page.adapter.discovering)
    function scan() {
        if (!page.adapter || !page.on) return
        page.adapter.pairable = true
        page.adapter.discovering = true
        page._scanHere = true
        scanStop.restart()
    }
    Timer { id: scanStop; interval: 30000; onTriggered: if (page._scanHere && page.adapter) page.adapter.discovering = false }
    Component.onCompleted: page.scan()
    Component.onDestruction: if (page._scanHere && page.adapter && page.adapter.discovering) page.adapter.discovering = false

    Column {
        width: parent.width
        spacing: 6
        SettingsRow {
            clickable: false
            active: page.on
            glyph: page.on ? "\u{f00af}" : "\u{f00b2}" // nf-md-bluetooth / bluetooth_off
            title: "Bluetooth"
            subtitle: !page.adapter ? "No Bluetooth adapter"
                : !page.on ? "Off"
                : BluetoothDevices.connectedDevices.length > 0
                    ? BluetoothDevices.connectedDevices.map(d => d.name).join(", ") + " connected"
                    : "On" + (page.adapter.name ? " · shown as “" + page.adapter.name + "”" : "")
            Switch {
                visible: !!page.adapter
                checked: page.on
                onToggled: ShellState.setBluetooth(!page.on)
            }
        }
        SettingsRow {
            visible: page.on
            clickable: false
            active: !!page.adapter?.discoverable
            glyph: "\u{f0208}" // nf-md-eye
            title: "Visible to nearby devices"
            subtitle: page.adapter?.discoverable ? "Other devices can find and pair with this computer" : "Only paired devices can see it"
            Switch {
                checked: !!page.adapter?.discoverable
                onToggled: {
                    // A phone pairing from its side is refused while Pairable is off
                    if (!page.adapter.discoverable) page.adapter.pairable = true
                    page.adapter.discoverable = !page.adapter.discoverable
                }
            }
        }
    }

    // Pairing prompt from BluetoothAgent
    Rectangle {
        visible: !!page.request || !!page.display
        width: parent.width
        height: prompt.implicitHeight + 28
        radius: Theme.controlRadius
        color: Theme.selectedFill
        border.color: Theme.accent
        border.width: 1
        readonly property bool typing: !!page.request && (page.request.type === "pin" || page.request.type === "passkey")
        onTypingChanged: if (typing) Qt.callLater(() => pinField.focusField())

        Column {
            id: prompt
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: 14
            spacing: 10
            Text {
                width: parent.width
                wrapMode: Text.WordWrap
                text: {
                    const r = page.request || page.display
                    if (!r) return ""
                    switch (r.type) {
                    case "confirm": return "Pair with " + r.name + "? Make sure the same code is shown on it."
                    case "authorize": return "Allow " + r.name + " to connect?"
                    case "pin": return "Enter the PIN for " + r.name
                    case "passkey": return "Enter the passkey shown on " + r.name
                    default: return "Type this code on " + r.name + ", then press Enter there"
                    }
                }
                color: Theme.text
                font.family: Theme.uiFontFamily
                font.pixelSize: Theme.fontSize
                font.bold: true
            }
            Text {
                visible: text !== ""
                text: page.request ? (page.request.passkey || "") : page.display ? page.display.passkey : ""
                color: Theme.text
                font.family: Theme.fontFamily
                font.pixelSize: Theme.fontSize + 12
                font.letterSpacing: 4
            }
            SettingsField {
                id: pinField
                visible: parent.parent.typing
                glyph: "\u{f0306}" // nf-md-key
                placeholder: page.request?.type === "passkey" ? "Passkey" : "PIN"
                onAccepted: { BluetoothAgent.answer(pinField.text); pinField.text = "" }
            }
            Row {
                anchors.right: parent.right
                spacing: 6
                SettingsButton {
                    label: page.display && !page.request ? "Dismiss" : "Cancel"
                    onClicked: { if (page.request) BluetoothAgent.answer("no"); else BluetoothAgent.clearDisplay() }
                }
                SettingsButton {
                    visible: !!page.request
                    accent: true
                    label: page.request?.type === "authorize" ? "Allow" : "Pair"
                    onClicked: {
                        const typing = page.request.type === "pin" || page.request.type === "passkey"
                        BluetoothAgent.answer(typing ? pinField.text : "yes")
                        pinField.text = ""
                    }
                }
            }
        }
    }


    Column {
        visible: page.on && BluetoothDevices.pairedDevices.length > 0
        width: parent.width
        spacing: 6
        SectionLabel { text: "My devices" }
        Repeater {
            model: BluetoothDevices.pairedDevices
            delegate: DeviceRow {}
        }
    }

    Column {
        visible: page.on
        width: parent.width
        spacing: 6
        SectionLabel { text: "Other devices" }
        Repeater {
            model: BluetoothDevices.otherDevices
            delegate: DeviceRow {}
        }
        SettingsRow {
            compact: true
            glyph: "\u{f0349}" // nf-md-magnify
            busy: page.scanning
            clickable: !page.scanning
            title: page.scanning ? "Searching…" : "Search for devices"
            subtitle: page.scanning ? "Put the device in pairing mode to see it here"
                : BluetoothDevices.otherDevices.length === 0 ? "Nothing found yet" : ""
            onClicked: page.scan()
        }
    }

    component DeviceRow: SettingsRow {
        required property var modelData
        readonly property var d: modelData
        glyph: BluetoothDevices.deviceGlyph(d)
        title: d.name
        subtitle: BluetoothDevices.statusFor(d)
        subtitleColor: d.connected ? Theme.success : Theme.textMuted
        active: d.connected
        busy: BluetoothDevices.busy(d)
        onClicked: BluetoothDevices.activate(d)
        SettingsButton {
            visible: BluetoothDevices.isMine(d)
            label: "Forget"
            onClicked: d.forget()
        }
    }
}
