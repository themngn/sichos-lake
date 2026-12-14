import QtQuick
import Quickshell
import Quickshell.Networking

// Settings > Network: the connection in use (NetInfo: address, gateway,
// band/rate), Wi-Fi (power, the scanned list -- connect, disconnect, forget,
// password asked inline), DNS (DnsSettings: what's in use and a test,
// Automatic or a provider and its blocking level, a custom one, DNSSEC) and the Hotspot (Hotspot / hotspot.py, the Control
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

    // ── DNS (DnsSettings, scripts/dns.py) ──
    // One list: Automatic or a provider (no Off -- Automatic already falls
    // back to plain DNS), the provider's blocking level, DNSSEC.
    Binding { target: DnsSettings; property: "watching"; value: page.shows("dns") }
    // Custom picked but no hostname applied yet: its fields show
    property bool dnsCustomOpen: false
    Column {
        visible: page.shows("dns")
        width: parent.width
        spacing: 6

        // What systemd-resolved really uses (dns.py status), not the choice
        SettingsRow {
            readonly property var l: DnsSettings.link
            readonly property string dot: l ? l.dot : "no"
            clickable: false
            glyph: dot === "no" ? "\u{f0b8c}" : "\u{f033e}" // nf-md-dns / lock
            active: dot !== "no"
            title: !l ? "Not connected"
                : dot === "https" ? "Encrypted · HTTPS" : dot === "yes" ? "Encrypted · TLS"
                : dot === "opportunistic" ? "Encrypted when possible" : "Not encrypted"
            subtitle: {
                if (!l) return "No network with a DNS server"
                const ips = l.servers.map(s => s.ip)
                // The provider's name only once the link really is on it
                const t = dot === "yes" || dot === "https" ? DnsSettings.target : null
                return (t ? t.host.replace(/^https:\/\//, "").split("/")[0] + " · " : "") + (ips.length ? ips.slice(0, 3).join(", ") + (ips.length > 3 ? " …" : "") : "No DNS server")
            }
            SettingsButton {
                label: DnsSettings.testing ? "Testing…" : "Test"
                busy: DnsSettings.testing || DnsSettings.busy
                onClicked: DnsSettings.runTest()
            }
        }
        SettingsCaption {
            visible: !!DnsSettings.test
            readonly property var t: DnsSettings.test || {}
            text: !t.ok ? (t.error || "The lookup failed") + " -- nothing resolves right now."
                : t.name + " in " + t.ms + " ms · " + (t.encrypted ? "encrypted" : "not encrypted")
                    + " · " + (t.signed ? "signature checked" : "not signature-checked")
            color: t.ok ? Theme.textMuted : Theme.critical
        }

        SectionLabel { text: "Server"; topPadding: 12 }
        SettingsOptionRow {
            glyph: "\u{f0317}"
            title: "Automatic"
            subtitle: "The network's own, encrypted when it can be"
            checked: DnsSettings.mode === "auto" && !page.dnsCustomOpen
            busy: DnsSettings.busy && checked
            available: !DnsSettings.busy
            onClicked: { page.dnsCustomOpen = false; DnsSettings.use("auto") }
        }
        // Each provider with its own options right under it: the blocking
        // level of the picked one, the custom resolver's fields.
        Repeater {
            model: DnsSettings.providers
            delegate: Column {
                id: prov
                required property var modelData
                readonly property bool custom: modelData.id === "custom"
                readonly property bool picked: custom ? page.dnsCustomOpen || DnsSettings.providerId === "custom"
                    : DnsSettings.providerId === modelData.id && !page.dnsCustomOpen
                readonly property var variant: DnsSettings.variantOf(modelData.id)
                width: parent.width
                spacing: 6
                SettingsOptionRow {
                    glyph: prov.custom ? "\u{f0493}" : "\u{f0b8c}" // cog / dns
                    title: prov.modelData.name
                    subtitle: prov.custom && DnsSettings.customHost ? DnsSettings.customHost : prov.modelData.desc
                    checked: prov.picked
                    busy: DnsSettings.busy && checked
                    available: !DnsSettings.busy
                    onClicked: {
                        page.dnsCustomOpen = prov.custom && !DnsSettings.customHost
                        DnsSettings.use(prov.modelData.id)
                    }
                }
                SettingsCard {
                    visible: prov.picked && prov.modelData.variants.length > 1
                    glyph: "\u{f0565}" // shield-check
                    title: "Blocking"
                    subtitle: prov.variant ? prov.variant.desc : ""
                    SettingsSegmented {
                        width: parent.width
                        options: prov.modelData.variants.map(x => ({ value: x.id, label: x.label }))
                        current: prov.variant ? prov.variant.id : ""
                        busy: DnsSettings.busy
                        onPicked: v => DnsSettings.setVariant(prov.modelData.id, v)
                    }
                }
                Column {
                    visible: prov.custom && prov.picked
                    width: parent.width
                    spacing: 6
                    SettingsField {
                        id: customHost
                        glyph: "\u{f0b8c}"
                        placeholder: DnsSettings.doh ? "Hostname or https:// address" : "Hostname, e.g. dns.example.com"
                        text: DnsSettings.customHost
                        onAccepted: customIps.focusField()
                    }
                    SettingsField {
                        id: customIps
                        glyph: "\u{f0317}"
                        placeholder: "Addresses (optional)"
                        text: DnsSettings.customIps
                        onAccepted: useCustom.clicked()
                        SettingsButton {
                            id: useCustom
                            accent: true
                            label: DnsSettings.busy ? "Checking…" : "Use"
                            busy: DnsSettings.busy || customHost.text.trim() === ""
                            onClicked: {
                                if (customHost.text.trim() === "") return
                                page.dnsCustomOpen = false
                                DnsSettings.setCustom(customHost.text, customIps.text)
                            }
                        }
                    }
                }
            }
        }
        SettingsCaption {
            text: DnsSettings.busy ? "Checking the server…"
                : DnsSettings.error || (DnsSettings.active
                    ? "Every lookup goes to this server, encrypted, on every network. A server that can't be reached is refused before anything changes."
                    : "Falls back to unencrypted DNS where the network's server doesn't support encryption.")
            color: DnsSettings.error && !DnsSettings.busy ? Theme.critical : Theme.textMuted
        }

        SectionLabel { text: "Security"; topPadding: 12 }
        SettingsRow {
            glyph: "\u{f033e}" // lock
            title: "DNS over HTTPS"
            active: DnsSettings.doh && DnsSettings.active
            available: DnsSettings.active
            subtitle: !DnsSettings.active ? "With a provider only"
                : DnsSettings.doh ? "Looks like web traffic, so networks that block DNS over TLS let it through"
                : "Off · DNS over TLS"
            Switch {
                checked: DnsSettings.doh
                opacity: DnsSettings.busy ? 0.5 : 1
                onToggled: DnsSettings.setDoh(!DnsSettings.doh)
            }
        }
        SettingsRow {
            glyph: "\u{f0565}" // shield-check
            title: "DNSSEC"
            active: DnsSettings.dnssec
            subtitle: !DnsSettings.dnssec ? "Off · answers aren't signature-checked"
                : DnsSettings.active ? "Answers that aren't signed correctly are rejected"
                : "Signatures checked when the network's server passes them on"
            Switch {
                checked: DnsSettings.dnssec
                opacity: DnsSettings.busy ? 0.5 : 1
                onToggled: DnsSettings.setDnssec(!DnsSettings.dnssec)
            }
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
