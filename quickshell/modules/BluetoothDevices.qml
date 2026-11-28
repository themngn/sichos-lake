pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Bluetooth

// Bluetooth device lists and actions shared by the bar/Control Center
// menu (BluetoothIndicator.qml) and the Settings app's Bluetooth page:
// which devices are "mine", how they're sorted, named and drawn, and how a
// click pairs/connects one. Moved out of BluetoothIndicator, which forwards
// to it, so both places behave the same -- the pair-then-trust-then-connect
// dance below especially (one pending pair at a time, machine-wide, which
// is also what BlueZ allows).
Singleton {
    id: root

    readonly property var adapter: Bluetooth.defaultAdapter
    readonly property bool enabled: !!(root.adapter && root.adapter.enabled)
    readonly property var connectedDevices: root.adapter
        ? root.adapter.devices.values.filter(d => d.connected)
        : []
    // Paired devices (the ones actually worth reconnecting to) first, then
    // connected before merely-paired, then alphabetical — so a scan's
    // unpaired results land at the bottom instead of shuffling the list
    // you actually care about.
    readonly property var sortedDevices: root.adapter
        ? root.adapter.devices.values.slice().sort((a, b) => {
            if (root.isMine(a) !== root.isMine(b)) return root.isMine(a) ? -1 : 1
            if (a.connected !== b.connected) return a.connected ? -1 : 1
            return a.name.localeCompare(b.name)
          })
        : []

    // Paired devices are "My devices"; everything else found by a scan is
    // "Other devices", minus the many that only advertise an address.
    readonly property var pairedDevices: root.sortedDevices.filter(d => root.isMine(d))
    readonly property var otherDevices: root.sortedDevices.filter(d => !root.isMine(d)
        && !!d.name && !/^([0-9A-F]{2}[-:]){5}[0-9A-F]{2}$/i.test(d.name))

    // "My devices" = paired or trusted, as GNOME counts them. The GuliKit
    // (Xbox-mode) controller connects as trusted without ever bonding: BlueZ
    // reports it Paired only while connected, so a paired-only list dropped
    // it the moment it disconnected.
    function isMine(d) { return d.paired || d.bonded || d.trusted }
    function deviceGlyph(d) {
        const icon = d.icon || ""
        if (icon.startsWith("audio-headset") || icon.startsWith("audio-headphones")) return "\u{f02cb}"
        if (icon.startsWith("audio")) return "\u{f04c3}"
        if (icon === "input-mouse") return "\u{f037d}"
        if (icon === "input-keyboard") return "\u{f030c}"
        if (icon === "input-gaming") return "\u{f02b4}"
        if (icon === "phone") return "\u{f011c}"
        if (icon === "computer") return "\u{f0322}"
        if (icon === "input-tablet") return "\u{f04f7}"
        if (icon === "video-display") return "\u{f0379}"
        if (icon === "printer") return "\u{f042a}"
        if (icon.startsWith("camera")) return "\u{f0100}"
        return "\u{f00af}"
    }
    function typeName(d) {
        const icon = d.icon || ""
        if (icon.startsWith("audio-headset")) return "Headset"
        if (icon.startsWith("audio-headphones")) return "Headphones"
        if (icon.startsWith("audio")) return "Speaker"
        if (icon === "input-mouse") return "Mouse"
        if (icon === "input-keyboard") return "Keyboard"
        if (icon === "input-gaming") return "Game controller"
        if (icon === "input-tablet") return "Tablet"
        if (icon === "phone") return "Phone"
        if (icon === "computer") return "Computer"
        if (icon === "video-display") return "Display"
        if (icon === "printer") return "Printer"
        if (icon.startsWith("camera")) return "Camera"
        return "Device"
    }
    function statusFor(d) {
        if (d.pairing) return "Pairing…"
        if (d.state === BluetoothDeviceState.Connecting) return "Connecting…"
        if (d.state === BluetoothDeviceState.Disconnecting) return "Disconnecting…"
        if (d.connected) return "Connected" + (d.batteryAvailable ? " · " + Math.round(d.battery * 100) + "% battery" : "")
        // Unpaired (found by the search): what it is, so "JBL" vs "JBL" reads.
        if (root.isMine(d)) return "Not connected"
        const t = root.typeName(d)
        return t === "Device" ? "" : t
    }
    function busy(d) {
        return d.pairing || d.state === BluetoothDeviceState.Connecting
            || d.state === BluetoothDeviceState.Disconnecting
    }

    // pair() then connect() for a new device. connect() alone pairs too, but
    // without bonding: the GuliKit came out Paired yet not Bonded or Trusted,
    // so no link key was stored and it couldn't reconnect on its own. pair()
    // alone doesn't bring up a profile (BlueZ drops the link as unused within
    // a couple of seconds), so _pairThen connects once pairing lands, and
    // marks it trusted itself: a "Just Works" device never reaches the agent,
    // which is what trusts the ones that show or ask for a code.
    property var _pairThen: null
    function activate(d) {
        if (d.pairing) d.cancelPair()
        else if (d.connected) d.disconnect()
        else if (!d.paired && !d.bonded) {
            root._pairThen = d
            d.pair()
        } else d.connect()
    }
    Connections {
        target: root._pairThen
        function onPairedChanged() {
            const d = root._pairThen
            if (!d.paired) return
            root._pairThen = null
            d.trusted = true
            d.connect()
        }
        // Failed or cancelled: nothing to connect. Checked a tick later since
        // pairing can drop before paired is set on success.
        function onPairingChanged() {
            Qt.callLater(() => {
                const d = root._pairThen
                if (d && !d.pairing && !d.paired) root._pairThen = null
            })
        }
    }
}
