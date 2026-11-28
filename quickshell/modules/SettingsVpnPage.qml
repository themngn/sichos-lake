import QtQuick
import Quickshell

// Settings > Proton VPN: the Control Center's VPN page with room -- status
// and connect/disconnect, one-tap profiles, favorites and recent servers,
// every country (search, expand for its cities and servers) and the
// settings Proton's CLI can change. Everything is VpnStatus (the CLI the
// Flatpak ships, sharing the app's sign-in; state from nmcli), so
// connections made here, in the Control Center or in the app all show.
// The search is a plain TextInput: this is a real window, no keySink.
Column {
    id: page
    spacing: Theme.sectionSpacing + 6

    property string section: ""

    Binding { target: VpnStatus; property: "settingsShown"; value: true }
    Component.onCompleted: VpnStatus.loadCountries()

    property string query: ""
    property string expanded: ""
    property string cityFilter: ""
    property int serverLimit: 20
    readonly property string serverQuery: /^[a-z]{2}(-[a-z]{2})?#\d+$/i.test(page.query.trim()) ? page.query.trim().toUpperCase() : ""
    readonly property var filtered: {
        const q = page.query.trim().toLowerCase()
        if (q === "" || page.serverQuery) return VpnStatus.countries
        return VpnStatus.countries.filter(c => c.n.toLowerCase().includes(q) || c.c.toLowerCase() === q
            || c.cities.some(ct => ct[0].toLowerCase().includes(q)))
    }
    function toggleExpand(code) {
        page.cityFilter = ""
        page.serverLimit = 20
        page.expanded = page.expanded === code ? "" : code
        if (page.expanded) VpnStatus.loadServers(code)
    }
    // Proton feature bits: 1 Secure Core, 2 Tor, 4 P2P, 8 Streaming
    function featureText(f) {
        return [f & 4 ? "P2P" : "", f & 2 ? "Tor" : "", f & 8 ? "Streaming" : ""].filter(t => t).join(" · ")
    }
    function isCurrentCountry(code) {
        return VpnStatus.connected && (VpnStatus.country === code || (VpnStatus.country === "GB" && code === "UK"))
    }
    readonly property string statusLine: {
        if (VpnStatus.error) return VpnStatus.error
        if (VpnStatus.pending === "connect")
            return (VpnStatus.connected ? "Switching to " : "Connecting to ") + VpnStatus.pendingLabel
        if (VpnStatus.pending === "disconnect") return "Disconnecting…"
        if (!VpnStatus.connected) return VpnStatus.lastServer ? "Last used: " + VpnStatus.lastServer
            : VpnStatus.killSwitch ? "Kill switch is on" : "Your traffic isn't protected"
        return [VpnStatus.city, VpnStatus.secureCore ? "Secure Core" : "", VpnStatus.protocol,
            VpnStatus.load >= 0 ? "load " + VpnStatus.load + "%" : ""].filter(t => t).join(" · ")
    }

    // ── Status ──
    Column {
        width: page.width
        spacing: 6
        SettingsRow {
            clickable: false
            active: VpnStatus.connected
            busy: VpnStatus.connecting || VpnStatus.pending !== ""
            glyph: "\u{f0582}"
            badge: Text {
                visible: VpnStatus.connected && VpnStatus.countryFlag !== ""
                anchors.centerIn: parent
                text: VpnStatus.countryFlag
                font.pixelSize: 18
            }
            title: VpnStatus.connected ? VpnStatus.server : VpnStatus.connecting ? "Connecting…" : "Not connected"
            subtitle: page.statusLine
            subtitleColor: VpnStatus.error ? Theme.critical : Theme.textMuted
            SettingsButton {
                accent: !VpnStatus.connected
                label: VpnStatus.connected || VpnStatus.connecting ? "Disconnect"
                    : VpnStatus.lastServer ? "Connect" : "Quick connect"
                onClicked: VpnStatus.toggle()
            }
        }
        SettingsCard {
            glyph: "\u{f0241}" // nf-md-flash
            title: "Quick connect"
            subtitle: "The fastest server of a kind"
            Flow {
                width: parent.width
                spacing: 6
                Repeater {
                    model: [
                        { label: "Fastest", opts: { label: "Fastest" } },
                        { label: "Random", opts: { random: true, label: "a random server" } },
                        { label: "Secure Core", opts: { secureCore: true, label: "Secure Core" } },
                        { label: "P2P", opts: { p2p: true, label: "the fastest P2P server" } },
                        { label: "Tor", opts: { tor: true, label: "the fastest Tor server" } }
                    ]
                    delegate: SettingsButton {
                        required property var modelData
                        centered: false
                        label: modelData.label
                        onClicked: VpnStatus.connect(modelData.opts)
                    }
                }
            }
        }
    }

    // ── Favorites and recent ──
    Column {
        visible: VpnStatus.favorites.length > 0
        width: page.width
        spacing: 6
        SectionLabel { text: "Favorites" }
        Repeater {
            model: VpnStatus.favorites
            delegate: ServerRow {
                required property var modelData
                flag: VpnStatus.flagFor(modelData.country)
                title: modelData.label
                subtitle: modelData.kind === "country" ? "Fastest server" : modelData.city || ""
                selected: modelData.kind === "server" ? VpnStatus.connected && VpnStatus.server === modelData.id
                    : page.isCurrentCountry(modelData.id)
                favorite: true
                onClicked: VpnStatus.connectFavorite(modelData)
                onFavoriteClicked: VpnStatus.toggleFavorite(modelData)
            }
        }
    }
    Column {
        readonly property var items: (VpnStatus.recent || []).filter(r => r.name !== VpnStatus.server)
        visible: items.length > 0
        width: page.width
        spacing: 6
        SectionLabel { text: "Recent" }
        Repeater {
            model: parent.items
            delegate: ServerRow {
                required property var modelData
                flag: VpnStatus.flagFor(modelData.country)
                title: modelData.name
                subtitle: modelData.city || ""
                favorite: VpnStatus.isFavorite("server", modelData.name)
                onClicked: VpnStatus.connect({ server: modelData.name })
                onFavoriteClicked: VpnStatus.toggleFavorite({ kind: "server", id: modelData.name, label: modelData.name,
                    country: modelData.country, city: modelData.city || "" })
            }
        }
    }

    // ── Countries ──
    Column {
        width: page.width
        spacing: 6
        SectionLabel { text: "Countries" }
        SettingsField {
            id: search
            glyph: "\u{f0349}" // nf-md-magnify
            placeholder: "Search a country, a city, or a server (DE#12)"
            onTextChanged: page.query = text
            onEscaped: text = ""
            onAccepted: {
                if (page.serverQuery) VpnStatus.connect({ server: page.serverQuery })
                else if (page.filtered.length === 1) page.toggleExpand(page.filtered[0].c)
            }
        }
        ServerRow {
            visible: page.serverQuery !== ""
            flag: VpnStatus.flagFor(page.serverQuery.replace(/^[A-Z]{2}-/, "").slice(0, 2))
            title: "Connect to " + page.serverQuery
            canFavorite: false
            onClicked: VpnStatus.connect({ server: page.serverQuery })
        }
        SettingsCaption {
            visible: !VpnStatus.loadingCountries && page.filtered.length === 0
            text: VpnStatus.countries.length === 0 ? "No server list yet: open the Proton VPN app once" : "No matches"
        }
        Repeater {
            model: page.filtered
            delegate: Column {
                id: country
                required property var modelData
                readonly property bool open: page.expanded === country.modelData.c
                width: page.width
                spacing: 4
                ServerRow {
                    flag: VpnStatus.flagFor(country.modelData.c)
                    title: country.modelData.n
                    subtitle: country.modelData.s + (country.modelData.s === 1 ? " server" : " servers")
                        + (country.modelData.l >= 0 ? " · " + country.modelData.l + "% load" : "")
                        + (page.featureText(country.modelData.f) ? " · " + page.featureText(country.modelData.f) : "")
                    selected: page.isCurrentCountry(country.modelData.c) || country.open
                    favorite: VpnStatus.isFavorite("country", country.modelData.c)
                    expandable: true
                    expandedState: country.open
                    onClicked: page.toggleExpand(country.modelData.c)
                    onFavoriteClicked: VpnStatus.toggleFavorite({ kind: "country", id: country.modelData.c,
                        label: country.modelData.n, country: country.modelData.c })
                }
                // Open: connect buttons, the city filter, its servers
                Flow {
                    visible: country.open
                    x: 24
                    width: page.width - 24
                    spacing: 6
                    SettingsButton {
                        centered: false
                        accent: true
                        label: page.cityFilter ? "Fastest in " + page.cityFilter : "Fastest in " + country.modelData.n
                        onClicked: page.cityFilter
                            ? VpnStatus.connect({ city: page.cityFilter, label: page.cityFilter })
                            : VpnStatus.connect({ country: country.modelData.c, label: country.modelData.n })
                    }
                    SettingsButton {
                        centered: false
                        visible: country.modelData.sc > 0
                        label: "Via Secure Core"
                        onClicked: VpnStatus.connect({ country: country.modelData.c, secureCore: true,
                            label: country.modelData.n + " via Secure Core" })
                    }
                    SettingsButton {
                        centered: false
                        visible: (country.modelData.f & 4) !== 0
                        label: "P2P"
                        onClicked: VpnStatus.connect({ country: country.modelData.c, p2p: true,
                            label: country.modelData.n + " (P2P)" })
                    }
                    Repeater {
                        model: country.open && country.modelData.cities.length > 1 ? country.modelData.cities : []
                        delegate: SettingsButton {
                        centered: false
                            required property var modelData
                            label: modelData[0]
                            accent: page.cityFilter === modelData[0]
                            onClicked: page.cityFilter = page.cityFilter === modelData[0] ? "" : modelData[0]
                        }
                    }
                }
                SettingsCaption {
                    visible: country.open && !VpnStatus.servers[country.modelData.c]
                    leftPadding: 26
                    text: "Loading servers…"
                }
                Repeater {
                    id: serverList
                    readonly property var all: country.open
                        ? (VpnStatus.servers[country.modelData.c] || []).filter(s => !page.cityFilter || s[1] === page.cityFilter) : []
                    model: serverList.all.slice(0, page.serverLimit)
                    delegate: ServerRow {
                        required property var modelData
                        x: 24
                        width: page.width - 24
                        compact: true
                        flag: ""
                        glyph: "\u{f048b}" // nf-md-server
                        title: modelData[0]
                        subtitle: [modelData[1], modelData[2] >= 0 ? modelData[2] + "% load" : "", page.featureText(modelData[3])]
                            .filter(t => t).join(" · ")
                        selected: VpnStatus.connected && VpnStatus.server === modelData[0]
                        favorite: VpnStatus.isFavorite("server", modelData[0])
                        onClicked: VpnStatus.connect({ server: modelData[0] })
                        onFavoriteClicked: VpnStatus.toggleFavorite({ kind: "server", id: modelData[0], label: modelData[0],
                            country: country.modelData.c, city: modelData[1] })
                    }
                }
                SettingsButton {
                    visible: country.open && serverList.all.length > page.serverLimit
                    x: 24
                    label: "Show " + Math.min(20, serverList.all.length - page.serverLimit) + " more"
                    onClicked: page.serverLimit += 20
                }
            }
        }
    }

    // ── Settings ──
    Column {
        width: page.width
        spacing: 6
        SectionLabel { text: "Settings" }
        SettingsRow {
            clickable: false
            glyph: "\u{f0483}"
            active: VpnStatus.killSwitch
            title: "Kill switch"
            subtitle: "Block the internet if the VPN drops"
            Switch {
                checked: VpnStatus.killSwitch
                onToggled: VpnStatus.setSetting("kill-switch", VpnStatus.killSwitch ? "off" : "standard")
            }
        }
        SettingsRow {
            clickable: false
            glyph: "\u{f0565}"
            active: VpnStatus.netShieldLevel > 0
            title: "NetShield"
            subtitle: ["DNS filtering off", "Blocks malware", "Blocks malware, ads and trackers"][VpnStatus.netShieldLevel] || ""
            SettingsSegmented {
                options: [{ value: "off", label: "Off" }, { value: "malware-only", label: "Malware" },
                    { value: "malware-ads-trackers", label: "+ Ads" }]
                current: ["off", "malware-only", "malware-ads-trackers"][VpnStatus.netShieldLevel] || "off"
                onPicked: v => VpnStatus.setSetting("netshield", v)
            }
        }
        OnOffRow { glyph: "\u{f0318}"; title: "Port forwarding"; subtitle: "On P2P servers"; on: VpnStatus.portForwarding; setting: "port-forwarding" }
        OnOffRow { glyph: "\u{f14de}"; title: "VPN Accelerator"; subtitle: "Faster on distant servers"; on: VpnStatus.vpnAccelerator; setting: "vpn-accelerator" }
        OnOffRow { glyph: "\u{f0297}"; title: "Moderate NAT"; subtitle: "For games and P2P"; on: VpnStatus.moderateNat; setting: "moderate-nat" }
        OnOffRow {
            glyph: "\u{f0a60}"
            title: "IPv6"
            subtitle: VpnStatus.protocolSetting ? "Protocol: " + VpnStatus.protocolSetting + " (changed in the app)" : ""
            on: VpnStatus.ipv6
            setting: "ipv6"
        }
        SettingsRow {
            glyph: "\u{f03cc}" // nf-md-open_in_new
            title: "Open the Proton VPN app"
            subtitle: "Sign-in, protocol, split tunneling, account"
            onClicked: VpnStatus.openApp()
        }
        SettingsCaption {
            text: "Settings apply on the next connection."
        }
    }

    component OnOffRow: SettingsRow {
        id: oo
        property bool on: false
        property string setting
        clickable: false
        glyph: "\u{f0582}"
        active: oo.on
        Switch {
            checked: oo.on
            onToggled: VpnStatus.setSetting(oo.setting, oo.on ? "off" : "on")
        }
    }

    // A country or server: flag badge, title, a star, optionally a chevron
    component ServerRow: SettingsRow {
        id: sr
        property string flag: ""
        property bool favorite: false
        property bool canFavorite: true
        property bool expandable: false
        property bool expandedState: false
        signal favoriteClicked()
        compact: true
        glyph: "\u{f0582}"
        badge: Text {
            visible: sr.flag !== ""
            anchors.centerIn: parent
            text: sr.flag
            font.pixelSize: 16
        }
        active: sr.selected
        Item {
            visible: sr.canFavorite
            anchors.verticalCenter: parent ? parent.verticalCenter : undefined
            width: 28
            height: 28
            Rectangle {
                anchors.fill: parent
                radius: width / 2
                color: starArea.containsMouse ? Theme.hoverFill : "transparent"
            }
            HeaderIcon {
                anchors.centerIn: parent
                glyph: sr.favorite ? "\u{f04ce}" : "\u{f04d2}" // nf-md-star / star_outline
                inkHeight: 14
                inkWidth: 15
                color: sr.favorite ? Theme.accent : starArea.containsMouse ? Theme.text : Theme.textDim
            }
            MouseArea {
                id: starArea
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: sr.favoriteClicked()
            }
        }
        Text {
            visible: sr.expandable
            anchors.verticalCenter: parent ? parent.verticalCenter : undefined
            text: "\u{f0140}"
            rotation: sr.expandedState ? 180 : 0
            color: Theme.textMuted
            font.family: Theme.fontFamily
            font.pixelSize: Theme.fontSize + 2
        }
    }
}
