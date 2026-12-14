pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

// DNS (Settings > Network > DNS, the Control Center's Wi-Fi page, the
// launcher's Controls), Android's Private DNS without its Off:
//   Automatic  the network's own servers, over TLS when they offer it
//   provider   a named resolver (a preset below, or a custom hostname), DNS
//              over TLS required
// plus DNS over HTTPS for a provider (a local dnscrypt-proxy, as resolved
// only speaks TLS -- dns.py) and DNSSEC: answers must be signed with a
// provider, checked where the network's server passes signatures on with
// Automatic.
// The choice is kept in ~/.config/quickshell/dns.json and applied per
// connection by scripts/dns.py (see its header for why not NetworkManager's
// global DNS) -- so while it's on, `nmcli monitor` re-applies it whenever
// another network connects. `status` is what systemd-resolved really uses,
// not an echo of the choice: the network's own servers can be anything (a
// router here hands out Mullvad's address).
Singleton {
    id: root

    // Addresses and names from each provider's own DNS-over-TLS page,
    // every IPv4 one checked with a TLS handshake on 853 against its name
    // (dns.py does the same before applying; IPv6 couldn't be reached from
    // the network they were checked on).
    readonly property var providers: [
        { id: "mullvad", name: "Mullvad", desc: "No logging, from the VPN company", variants: [
            { id: "base", label: "Base", desc: "Blocks ads, trackers and malware", host: "base.dns.mullvad.net", ips: ["194.242.2.4", "2a07:e340::4"] },
            { id: "plain", label: "Unfiltered", desc: "No blocking", host: "dns.mullvad.net", ips: ["194.242.2.2", "2a07:e340::2"] },
            { id: "adblock", label: "Ads", desc: "Blocks ads and trackers", host: "adblock.dns.mullvad.net", ips: ["194.242.2.3", "2a07:e340::3"] },
            { id: "extended", label: "Extended", desc: "Base, plus social media", host: "extended.dns.mullvad.net", ips: ["194.242.2.5", "2a07:e340::5"] },
            { id: "family", label: "Family", desc: "Base, plus adult content and gambling", host: "family.dns.mullvad.net", ips: ["194.242.2.6", "2a07:e340::6"] },
            { id: "all", label: "All", desc: "Every list Mullvad has", host: "all.dns.mullvad.net", ips: ["194.242.2.9", "2a07:e340::9"] }
        ] },
        { id: "cloudflare", name: "Cloudflare", desc: "1.1.1.1, the fastest in most places", variants: [
            { id: "plain", label: "Unfiltered", desc: "No blocking", host: "cloudflare-dns.com", ips: ["1.1.1.1", "1.0.0.1", "2606:4700:4700::1111", "2606:4700:4700::1001"] },
            { id: "security", label: "Malware", desc: "Blocks malware", host: "security.cloudflare-dns.com", ips: ["1.1.1.2", "1.0.0.2", "2606:4700:4700::1112", "2606:4700:4700::1002"] },
            { id: "family", label: "Family", desc: "Blocks malware and adult content", host: "family.cloudflare-dns.com", ips: ["1.1.1.3", "1.0.0.3", "2606:4700:4700::1113", "2606:4700:4700::1003"] }
        ] },
        { id: "quad9", name: "Quad9", desc: "Non-profit, Swiss privacy law", variants: [
            { id: "security", label: "Malware", desc: "Blocks malware and phishing", host: "dns.quad9.net", ips: ["9.9.9.9", "149.112.112.112", "2620:fe::fe", "2620:fe::9"] },
            { id: "plain", label: "Unfiltered", desc: "No blocking", host: "dns10.quad9.net", ips: ["9.9.9.10", "149.112.112.10", "2620:fe::10", "2620:fe::fe:10"] }
        ] },
        { id: "adguard", name: "AdGuard", desc: "Ad blocking resolver", variants: [
            { id: "default", label: "Ads", desc: "Blocks ads, trackers and phishing", host: "dns.adguard-dns.com", ips: ["94.140.14.14", "94.140.15.15", "2a10:50c0::ad1:ff", "2a10:50c0::ad2:ff"] },
            { id: "family", label: "Family", desc: "Ads, plus adult content; safe search", host: "family.adguard-dns.com", ips: ["94.140.14.15", "94.140.15.16", "2a10:50c0::bad1:ff", "2a10:50c0::bad2:ff"] },
            { id: "plain", label: "Unfiltered", desc: "No blocking", host: "unfiltered.adguard-dns.com", ips: ["94.140.14.140", "94.140.14.141", "2a10:50c0::1:ff", "2a10:50c0::2:ff"] }
        ] },
        { id: "google", name: "Google", desc: "Google Public DNS", variants: [
            { id: "plain", label: "Unfiltered", desc: "No blocking", host: "dns.google", ips: ["8.8.8.8", "8.8.4.4", "2001:4860:4860::8888", "2001:4860:4860::8844"] }
        ] },
        { id: "custom", name: "Custom", desc: "Any resolver with DNS over TLS or HTTPS", variants: [] }
    ]
    function provider(id) { return root.providers.find(p => p.id === id) || null }
    function variantOf(pid) {
        const p = root.provider(pid)
        if (!p || p.variants.length === 0) return null
        const want = _adapter.variants[pid]
        return p.variants.find(v => v.id === want) || p.variants[0]
    }

    // dns.json's `preset`: "auto" = Automatic, or a provider id. There's no
    // Off: Automatic already falls back to plain DNS where the network's
    // server has no TLS, so Off only took encryption away. (Older files:
    // "auto" was Off and "opportunistic" Automatic -- both are Automatic
    // now; "base" was Mullvad Base.)
    readonly property string _preset: _adapter.preset === "base" ? "mullvad" : _adapter.preset
    readonly property string mode: root.provider(_preset) ? "provider" : "auto"
    readonly property string providerId: root.mode === "provider" ? _preset : ""
    readonly property string customHost: _adapter.customHost
    readonly property string customIps: _adapter.customIps
    readonly property bool dnssec: _adapter.dnssec
    // A provider over HTTPS (dns.py's local dnscrypt-proxy) instead of TLS
    readonly property bool doh: _adapter.doh
    // The resolver in use: { host, ips, label } (a provider only)
    readonly property var target: {
        if (root.mode !== "provider") return null
        if (root.providerId === "custom")
            return root.customHost ? { host: root.customHost, ips: root.customIps.split(/[\s,]+/).filter(s => s), label: root.customHost } : null
        const p = root.provider(root.providerId), v = root.variantOf(root.providerId)
        return { host: v.host, ips: v.ips, label: p.variants.length > 1 ? p.name + " " + v.label : p.name }
    }

    // What the launcher and the Wi-Fi page's switch read: on = a provider.
    readonly property bool active: root.mode === "provider"
    readonly property string name: root.target ? root.target.label : "Automatic"
    readonly property string desc: root.mode === "auto" ? "The network's own, encrypted when it can be"
        : root.providerId === "custom" ? root.customHost
        : root.variantOf(root.providerId).desc
    property bool busy: false
    property string error: ""

    // The tap (launcher, Wi-Fi page): Automatic, or back to the last
    // provider that worked.
    function toggle() {
        const back = root.provider(_adapter.lastOn) ? _adapter.lastOn : "cloudflare"
        root.use(root.active ? "auto" : back)
    }

    // "auto" or a provider id. Custom needs a hostname first (setCustom).
    function use(id) {
        if (id === "base") id = "mullvad"
        if (id === root._preset || (id !== "auto" && !root.provider(id))) return
        if (id === "custom" && !root.customHost) return
        const before = { preset: _adapter.preset, lastOn: _adapter.lastOn }
        _adapter.preset = id
        if (id !== "auto") _adapter.lastOn = id
        // A provider that doesn't answer leaves the choice as it was
        root._apply(() => { _adapter.preset = before.preset; _adapter.lastOn = before.lastOn })
    }
    function setVariant(pid, vid) {
        const v = Object.assign({}, _adapter.variants)
        if (v[pid] === vid) return
        const before = JSON.parse(JSON.stringify(_adapter.variants))
        v[pid] = vid
        _adapter.variants = v
        if (root.providerId === pid) root._apply(() => { _adapter.variants = before })
    }
    function setCustom(host, ips) {
        const before = { host: _adapter.customHost, ips: _adapter.customIps, preset: _adapter.preset, lastOn: _adapter.lastOn }
        // An https:// address keeps its path's case
        _adapter.customHost = /^https:\/\//i.test(host.trim()) ? host.trim() : host.trim().toLowerCase()
        _adapter.customIps = ips.trim()
        _adapter.preset = "custom"
        _adapter.lastOn = "custom"
        root._apply(() => {
            _adapter.customHost = before.host; _adapter.customIps = before.ips
            _adapter.preset = before.preset; _adapter.lastOn = before.lastOn
        })
    }
    function setDoh(on) {
        if (on === _adapter.doh) return
        _adapter.doh = on
        // Back to TLS if the provider doesn't answer over HTTPS
        if (root.active) root._apply(() => { _adapter.doh = !on })
    }
    function setDnssec(on) {
        if (on === _adapter.dnssec) return
        _adapter.dnssec = on
        root._apply()
    }

    // undo: run when dns.py refuses before changing anything (exit 3: the
    // resolver didn't answer over TLS, a bad name) -- only for a change
    // made here, not the re-apply on a network connecting.
    function _apply(undo) {
        const script = Quickshell.env("HOME") + "/.config/quickshell/scripts/dns.py"
        // A second change while one runs: queued, applied when it exits.
        // Its undo is kept for then: the state it restores is the one the
        // running change left, and a refusal of the running one doesn't
        // matter any more (this newer choice replaces it).
        if (root._proc.running) { root._again = true; root._queuedUndo = undo || null; return }
        root.error = ""
        root.busy = true
        root._undo = undo || null
        const t = root.target
        const base = [script, "apply"].concat(root.dnssec ? ["--dnssec"] : [])
        // A custom https:// address is for HTTPS; over TLS only its host
        root._proc.command = !t ? base.concat(["auto"])
            : root.doh ? base.concat(["https", t.host]).concat(t.ips)
            : base.concat(["strict", t.host.replace(/^https:\/\//, "").split("/")[0]]).concat(t.ips)
        root._proc.running = true
    }
    property var _undo: null
    property var _queuedUndo: null
    property bool _again: false
    property Process _proc: Process {
        stderr: StdioCollector { id: _err }
        onExited: (code) => {
            root.busy = false
            if (code !== 0) root.error = _err.text.trim().split("\n").pop() || "Couldn't change DNS"
            if (code === 3 && root._undo && !root._again) root._undo()
            root._undo = null
            if (root._again) {
                const u = root._queuedUndo
                root._again = false
                root._queuedUndo = null
                root._apply(u)
            }
            root.refresh()
        }
    }

    // Another network connecting gets the resolver too. Debounced: one
    // connect is a burst of lines, and dns.py's own reapply adds more (it
    // leaves connections that already match alone, so that settles).
    property Process _monitor: Process {
        command: ["nmcli", "monitor"]
        running: root._loaded
        stdout: SplitParser {
            onRead: (line) => { if (/: connected/.test(line)) root._reapply.restart() }
        }
    }
    property Timer _reapply: Timer { interval: 1500; onTriggered: root._apply() }

    // ── Live state (Settings page) ──
    // status: { links: [{ ifname, dot: yes|opportunistic|no, current, servers: [{ip}] }] }
    property var status: ({ links: [] })
    readonly property var link: root.status.links.length > 0 ? root.status.links[0] : null
    // test: { ok, ms, encrypted, signed, error } after Test, null before
    property var test: null
    property bool testing: false
    // Settings page open: status kept fresh
    property bool watching: false
    onWatchingChanged: if (root.watching) { root.test = null; root.refresh() }

    function refresh() { if (!root._status.running) root._status.running = true }
    function runTest() {
        if (root._test.running) return
        root.testing = true
        root._test.running = true
    }
    property Process _status: Process {
        command: [Quickshell.env("HOME") + "/.config/quickshell/scripts/dns.py", "status"]
        stdout: StdioCollector {
            onStreamFinished: { try { root.status = JSON.parse(text) } catch (e) {} }
        }
    }
    property Process _test: Process {
        command: [Quickshell.env("HOME") + "/.config/quickshell/scripts/dns.py", "test"]
        stdout: StdioCollector {
            onStreamFinished: {
                root.testing = false
                try { root.test = JSON.parse(text) } catch (e) { root.test = { ok: false, error: "Test failed" } }
            }
        }
    }
    property Timer _poll: Timer {
        interval: 5000
        repeat: true
        running: root.watching
        onTriggered: root.refresh()
    }

    property bool _loaded: false
    property Timer _write: Timer { interval: 0; onTriggered: root._file.writeAdapter() }
    property FileView _file: FileView {
        path: Quickshell.env("HOME") + "/.config/quickshell/dns.json"
        printErrors: false
        // One write after a change's last property, not one per property:
        // each write reloads the file, and the reload of a write made
        // halfway through _set() (preset already new, last not yet) put the
        // old `last` back -- seen in a throwaway instance.
        // Never before the load: the defaults assigned at creation fire
        // this too, and a write then replaced the file with them (seen in
        // a throwaway instance). blockLoading: loaded before anything can
        // call use()/setDoh().
        blockLoading: true
        onAdapterUpdated: if (root._loaded) root._write.restart()
        // Networks joined while the shell wasn't running.
        onLoaded: { root._loaded = true; root._apply() }
        onLoadFailed: { root._loaded = true; root._apply() }
        adapter: JsonAdapter {
            id: _adapter
            property string preset: "auto"
            // The last provider that was on (what the switch goes back to)
            property string lastOn: ""
            property bool dnssec: false
            property bool doh: false
            property var variants: ({})
            property string customHost: ""
            property string customIps: ""
        }
    }
}
