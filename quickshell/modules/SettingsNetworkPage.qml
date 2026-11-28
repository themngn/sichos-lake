import QtQuick
import Quickshell
import Quickshell.Networking

// Settings > Network: the connection in use (NetInfo: address, gateway,
// band/rate), Wi-Fi (power, the scanned list -- connect, disconnect, forget,
// password asked inline), and DNS (DnsSettings presets, same as the Control
// Center's Wi-Fi page) and the Hotspot (Hotspot / hotspot.py, the Control
// Center's Hotspot page's calls). The list rules are WifiMenu's: one row per SSID,
// connected, then saved, then by signal; never the hotspot's sichos-ap0.
Column {
    id: page
    spacing: Theme.sectionSpacing + 6

    Binding { target: NetInfo; property: "active"; value: true }

    // Which subpage (SettingsState's children) is showing; "" = all of it
    property string section: ""
    function shows(s) { return page.section === "" || page.section === s }

    readonly property var device: {
        const ds = Networking.devices.values.filter(d => d.type === DeviceType.Wifi && d.name !== "sichos-ap0")
        return ds.find(d => d.connected) || ds[0] || null
    }
    readonly property bool wifiOn: Networking.wifiEnabled
    readonly property var networks: {
        if (!page.device) return []
        const byName = {}
        for (const n of page.device.networks.values) {
            if (!n.name) continue
            const cur = byName[n.name]
            if (!cur || n.connected || (!cur.connected && n.signalStrength > cur.signalStrength)) byName[n.name] = n
        }
        return Object.values(byName).sort((a, b) => {
            if (a.connected !== b.connected) return a.connected ? -1 : 1
            if (a.known !== b.known) return a.known ? -1 : 1
            return b.signalStrength - a.signalStrength
        })
    }
    // Scan only while the page is up (the Loader destroys it when it isn't)
    Binding {
        target: page.device
        property: "scannerEnabled"
        value: true
        when: !!page.device
    }

    function secured(n) { return n.security !== WifiSecurityType.Open && n.security !== WifiSecurityType.Owe }
    function signalGlyph(n) {
        const s = n.signalStrength * 100, lock = page.secured(n)
        // nf-md-wifi_strength_1..4 (and _lock variants)
        if (s > 75) return lock ? "\u{f0929}" : "\u{f0928}"
        if (s > 50) return lock ? "\u{f0926}" : "\u{f0925}"
        if (s > 25) return lock ? "\u{f0923}" : "\u{f0922}"
        return lock ? "\u{f0920}" : "\u{f091f}"
    }
    function statusText(n) {
        if (n.state === ConnectionState.Connecting) return "Connecting…"
        if (n.state === ConnectionState.Disconnecting) return "Disconnecting…"
        const sig = Math.round(n.signalStrength * 100) + "%"
        if (n.connected) return "Connected · " + sig
        return (n.known ? "Saved · " : page.secured(n) ? "Secured · " : "Open · ") + sig
    }

    // Password entry for a secured network that isn't saved yet
    property var passwordFor: null
    property string error: ""
    function activate(n) {
        if (n.connected) return
        if (n.known || !page.secured(n)) n.connect()
        else { page.passwordFor = n; page.error = "" }
    }

    readonly property var connectedNet: page.networks.find(n => n.connected) ?? null

    // ── Wi-Fi on/off ──
    SettingsRow {
        visible: page.shows("wifi")
        clickable: false
        available: !!page.device
        active: page.wifiOn && !!page.device
        glyph: page.wifiOn ? "\u{f05a9}" : "\u{f05aa}" // wifi / wifi_off
        title: "Wi-Fi"
        subtitle: !page.device ? "No Wi-Fi adapter" : !page.wifiOn ? "Off"
            : page.connectedNet ? "Connected to " + page.connectedNet.name : "On · not connected"
        Switch {
            checked: page.wifiOn
            onToggled: Networking.wifiEnabled = !Networking.wifiEnabled
        }
    }

    // ── The connection in use (Wi-Fi or wired) ──
    Column {
        visible: page.shows("wifi") && NetInfo.iface !== ""
        width: parent.width
        spacing: 6
        SectionLabel { text: "Connected" }
        SettingsRow {
            clickable: false
            active: true
            glyph: NetInfo.isWifi ? (page.connectedNet ? page.signalGlyph(page.connectedNet) : "\u{f05a9}") : "\u{f0200}" // wifi / ethernet
            title: NetInfo.isWifi ? (page.connectedNet?.name ?? "Wi-Fi") : "Wired"
            titleTail: NetInfo.isWifi && NetInfo.wifiBand ? NetInfo.wifiBand : NetInfo.wiredSpeed > 0 ? NetInfo.wiredSpeed + " Mb/s" : ""
            subtitle: [
                NetInfo.ipv4, NetInfo.gateway ? "gateway " + NetInfo.gateway : "",
                NetInfo.wifiRate > 0 ? NetInfo.wifiRate + " Mb/s" : "",
                NetInfo.connectivity
            ].filter(s => s).join(" · ")
            SettingsButton {
                visible: !!page.connectedNet
                label: "Disconnect"
                onClicked: page.connectedNet.disconnect()
            }
            SettingsButton {
                visible: !!page.connectedNet && page.connectedNet.known
                label: "Forget"
                onClicked: page.connectedNet.forget()
            }
        }
    }

    // ── Other networks ──
    Column {
        visible: page.shows("wifi") && page.wifiOn && !!page.device
        width: parent.width
        spacing: 6
        SectionLabel { text: "Networks" }
        SettingsCaption {
            visible: page.networks.filter(n => !n.connected).length === 0
            text: "Searching…"
        }
        Repeater {
            model: page.wifiOn ? page.networks.filter(n => !n.connected) : []
            delegate: Column {
                id: entry
                required property var modelData
                readonly property var n: modelData
                readonly property bool asking: page.passwordFor === entry.n
                width: page.width
                spacing: 4

                // A wrong/missing password comes back as a failed connection
                Connections {
                    target: entry.n
                    function onConnectionFailed(reason) {
                        if (reason === ConnectionFailReason.NoSecrets || reason === ConnectionFailReason.WifiAuthTimeout
                            || reason === ConnectionFailReason.WifiClientFailed) {
                            page.passwordFor = entry.n
                            page.error = "Couldn't connect — check the password"
                        }
                    }
                }

                SettingsRow {
                    compact: true
                    glyph: page.signalGlyph(entry.n)
                    title: entry.n.name
                    subtitle: page.statusText(entry.n)
                    subtitleColor: entry.n.connected ? Theme.success : Theme.textMuted
                    active: entry.n.connected
                    selected: entry.n.connected || entry.asking
                    busy: entry.n.state === ConnectionState.Connecting
                    onClicked: entry.asking ? page.passwordFor = null : page.activate(entry.n)
                    SettingsButton {
                        visible: entry.n.known
                        label: "Forget"
                        onClicked: entry.n.forget()
                    }
                }

                // Inline password row
                SettingsField {
                    id: pwField
                    visible: entry.asking
                    x: 24
                    width: parent.width - 24
                    echoMode: TextInput.Password
                    glyph: "\u{f0306}" // nf-md-key
                    placeholder: page.error || "Password for " + entry.n.name
                    placeholderColor: page.error ? Theme.critical : Theme.textMuted
                    onVisibleChanged: if (visible) Qt.callLater(() => pwField.focusField())
                    onAccepted: joinBtn.clicked()
                    onEscaped: page.passwordFor = null
                    SettingsButton {
                        label: "Cancel"
                        onClicked: page.passwordFor = null
                    }
                    SettingsButton {
                        id: joinBtn
                        accent: true
                        label: "Connect"
                        onClicked: {
                            if (pwField.text.length === 0) return
                            entry.n.connectWithPsk(pwField.text)
                            pwField.text = ""
                            page.passwordFor = null
                        }
                    }
                }
            }
        }
    }

    // ── DNS ──
    Column {
        visible: page.shows("dns")
        width: parent.width
        spacing: 6
        SectionLabel { text: "Resolver" }
        Repeater {
            model: DnsSettings.presets
            delegate: SettingsOptionRow {
                required property var modelData
                glyph: "\u{f0b8c}" // nf-md-dns
                title: modelData.label
                subtitle: modelData.desc + (modelData.host ? " · " + modelData.host : "")
                checked: DnsSettings.current === modelData.id
                busy: DnsSettings.busy && checked
                available: !DnsSettings.busy
                onClicked: if (!checked) DnsSettings.set(modelData.id)
            }
        }
        SettingsCaption {
            text: DnsSettings.busy ? "Switching…" : DnsSettings.error
                || "Applied to every network this PC connects to."
            color: DnsSettings.error ? Theme.critical : Theme.textMuted
        }
    }

    // ── Hotspot (Hotspot singleton, scripts/hotspot.py) ──
    Binding { target: Hotspot; property: "settingsShown"; value: page.shows("hotspot") }
    property bool reveal: false
    property bool qrShown: false
    // Mode the next start uses: sharing when the Wi-Fi allows it, unless
    // picked otherwise; while running, the mode it runs in
    property string picked: ""
    readonly property string hotspotMode: Hotspot.active ? Hotspot.mode
        : page.picked === "shared" && Hotspot.canShare ? "shared"
        : page.picked === "standalone" ? "standalone"
        : Hotspot.canShare ? "shared" : "standalone"
    onSectionChanged: if (page.section === "hotspot") Hotspot.prepare()
    Component.onCompleted: if (page.section === "hotspot") Hotspot.prepare()
    function clientsText(n) { return n === 0 ? "None yet" : n + (n === 1 ? " device" : " devices") }

    Column {
        visible: page.shows("hotspot")
        width: parent.width
        spacing: 6
        SettingsRow {
            clickable: false
            glyph: Hotspot.active ? "\u{f0003}" : "\u{f1511}"
            active: Hotspot.active
            busy: Hotspot.busy
            title: Hotspot.active ? Hotspot.ssid : "Hotspot"
            subtitle: Hotspot.error !== "" ? Hotspot.error
                : Hotspot.pending === "on" || Hotspot.starting ? "Starting…"
                : Hotspot.pending === "off" ? "Stopping…"
                : Hotspot.active ? (Hotspot.mode === "shared" ? "Sharing " + Hotspot.wifiName + " · " + page.clientsText(Hotspot.clients)
                    : "Instead of Wi-Fi · " + page.clientsText(Hotspot.clients))
                : "Off · share this PC's internet with other devices"
            subtitleColor: Hotspot.error !== "" ? Theme.critical : Theme.textMuted
            Switch {
                checked: Hotspot.pending === "on" || (Hotspot.active && Hotspot.pending !== "off") || Hotspot.starting
                onToggled: {
                    if (Hotspot.pending === "on" || Hotspot.pending === "off") return
                    if (Hotspot.active || Hotspot.starting) Hotspot.stop()
                    else Hotspot.start(page.hotspotMode)
                }
            }
        }
    }
    Column {
        visible: page.shows("hotspot")
        width: parent.width
        spacing: 6
        SectionLabel { text: "Internet" }
        SettingsCard {
            glyph: "\u{f05a9}"
            title: "Devices get internet"
            subtitle: Hotspot.active ? "Stop the hotspot to change this"
                : page.hotspotMode === "shared" ? "Wi-Fi stays connected and devices use " + Hotspot.wifiName
                : (Hotspot.wifiConnected ? (Hotspot.shareProblem ? Hotspot.shareProblem + ": " : "")
                    + "Wi-Fi disconnects while the hotspot runs" : "Devices get no internet unless this PC is online another way")
            SettingsSegmented {
                width: parent.width
                options: [{ value: "shared", label: "Share Wi-Fi" }, { value: "standalone", label: "Without Wi-Fi" }]
                current: page.hotspotMode
                busy: Hotspot.active
                onPicked: v => { if (v !== "shared" || Hotspot.canShare) page.picked = v }
            }
        }
    }
    Column {
        visible: page.shows("hotspot")
        width: parent.width
        spacing: 6
        SectionLabel { text: "Network" }
        SettingsRow {
            compact: true
            clickable: false
            glyph: "\u{f05a9}"
            title: "Name"
            subtitle: Hotspot.ssid || "…"
        }
        SettingsRow {
            compact: true
            clickable: false
            glyph: "\u{f0306}" // nf-md-key
            title: "Password"
            subtitle: Hotspot.password === "" ? "…" : page.reveal ? Hotspot.password : "••••••••••••"
            SettingsButton { label: page.reveal ? "Hide" : "Show"; onClicked: page.reveal = !page.reveal }
            SettingsButton { label: "Copy"; onClicked: Hotspot.copyPassword() }
        }
        SettingsRow {
            compact: true
            available: Hotspot.password !== ""
            glyph: "\u{f0432}" // nf-md-qrcode
            title: page.qrShown ? "Hide QR code" : "Show QR code"
            subtitle: "Scan with a phone's camera to join"
            selected: page.qrShown
            onClicked: {
                page.qrShown = !page.qrShown
                if (page.qrShown && Hotspot.qrRev === 0) Hotspot.makeQr()
            }
        }
        // Black on white with a quiet zone, whatever the theme: what phone
        // cameras read reliably
        Rectangle {
            visible: page.qrShown
            anchors.horizontalCenter: parent.horizontalCenter
            width: 216
            height: 216
            radius: Theme.controlRadius
            color: "white"
            Image {
                anchors.centerIn: parent
                width: 200
                height: 200
                visible: Hotspot.qrRev > 0
                source: Hotspot.qrRev > 0 ? "file://" + Hotspot.qrPath + "?" + Hotspot.qrRev : ""
                cache: false
                smooth: false
                fillMode: Image.PreserveAspectFit
            }
            Text {
                visible: Hotspot.qrRev === 0
                anchors.centerIn: parent
                width: parent.width - 24
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.WordWrap
                text: Hotspot.qrError || "…"
                color: Theme.textOnLight
                font.family: Theme.uiFontFamily
                font.pixelSize: Theme.fontSize - 2
            }
        }
    }

    Row {
        visible: page.shows("wifi")
        spacing: 8
        SettingsButton {
            label: "Advanced connections"
            // NetworkManager's own editor for VPNs, static IPs, 802.1X ...
            onClicked: Quickshell.execDetached(["sh", "-c", "command -v nm-connection-editor >/dev/null && exec nm-connection-editor || exec kitty -e nmtui"])
        }
    }
}
