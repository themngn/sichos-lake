import QtQuick
import Quickshell
import Quickshell.Io

// Settings > Privacy & Security: Sharing & Firewall (system-status.py
// security: firewalld, what it lets in, the SSH server -- switched with
// pkexec systemctl -- fail2ban), App Permissions (the portal permission
// store: what Flatpak apps were allowed, each revocable), and History &
// Recents (everything SichOS remembers, each clearable here).
Column {
    id: page
    spacing: Theme.sectionSpacing + 6

    property string section: ""
    function shows(s) { return page.section === "" || page.section === s }

    readonly property string script: Quickshell.env("HOME") + "/.config/quickshell/scripts/system-status.py"

    // ── Sharing & Firewall ──
    property var sec: null
    Process {
        id: secProc
        command: [page.script, "security"]
        stdout: StdioCollector { onStreamFinished: { try { page.sec = JSON.parse(text) } catch (e) {} } }
    }
    property var fw: null
    Process {
        id: fwProc
        command: [page.script, "firewall"]
        stdout: StdioCollector { onStreamFinished: { try { const f = JSON.parse(text); if (f.zone) page.fw = f } catch (e) {} } }
    }
    Process {
        id: sshProc
        onExited: secProc.running = true
    }
    readonly property var serviceNames: ({
        ssh: "Remote login (SSH)", localsend: "LocalSend file sharing", mdns: "Finding devices on the network (mDNS)",
        "dhcpv6-client": "Getting an IPv6 address (DHCPv6)", "kdeconnect": "KDE Connect", samba: "Windows file sharing (Samba)",
        "samba-client": "Browsing Windows shares", ipp: "Printer sharing", "ipp-client": "Network printers"
    })

    Column {
        visible: page.shows("security")
        width: page.width
        spacing: 6
        SectionLabel { text: "Firewall" }
        SettingsRow {
            clickable: false
            glyph: "\u{f0483}"
            active: !!page.sec?.firewall
            busy: fwProc.running
            title: !page.sec ? "Checking…" : page.sec.firewall ? "Firewall on" : "Firewall off"
            subtitle: !page.sec ? "" : !page.sec.firewall ? "firewalld isn't running: nothing is filtered"
                : page.fw ? "Zone \"" + page.fw.zone + "\": everything not listed below is blocked"
                : "Incoming connections are blocked unless allowed"
            subtitleColor: page.sec && !page.sec.firewall ? Theme.critical : Theme.textMuted
            // firewalld only answers after a password (polkit), so the
            // rules are read on request, not every time the page opens
            SettingsButton {
                visible: !!page.sec?.firewall && !page.fw
                label: "Show what's allowed"
                enabled: !fwProc.running
                onClicked: fwProc.running = true
            }
        }
        Repeater {
            model: page.fw ? page.fw.services.concat(page.fw.ports) : []
            delegate: SettingsRow {
                required property string modelData
                x: 24
                width: page.width - 24
                compact: true
                clickable: false
                glyph: "\u{f0318}" // nf-md-lan_connect
                title: page.serviceNames[modelData] || modelData
                subtitle: page.serviceNames[modelData] ? modelData + " · allowed in" : "Port allowed in"
            }
        }
    }
    Column {
        visible: page.shows("security")
        width: page.width
        spacing: 6
        SectionLabel { text: "Sharing" }
        SettingsRow {
            clickable: false
            glyph: "\u{f018d}" // nf-md-console
            active: !!page.sec?.sshd
            busy: sshProc.running
            title: "Remote login (SSH)"
            subtitle: !page.sec ? "" : page.sec.sshd ? "Others on the network can log in with a key" : "Off"
            Switch {
                checked: !!page.sec?.sshd
                enabled: !!page.sec && !sshProc.running
                onToggled: {
                    sshProc.command = ["pkexec", "systemctl", page.sec.sshd ? "disable" : "enable", "--now", "sshd"]
                    sshProc.running = true
                }
            }
        }
        SettingsRow {
            clickable: false
            glyph: "\u{f0565}" // nf-md-shield_check
            active: !!page.sec?.fail2ban
            title: "Login protection (fail2ban)"
            subtitle: !page.sec ? "" : page.sec.fail2ban ? "Blocks addresses that keep failing to log in" : "Not running"
        }
        SettingsCaption {
            text: "Showing the firewall rules and switching SSH ask for your password. Rules are changed with firewall-cmd."
        }
    }

    // ── App permissions ──
    property var perms: []
    Process {
        id: permProc
        command: [page.script, "permissions"]
        stdout: StdioCollector { onStreamFinished: { try { page.perms = JSON.parse(text) } catch (e) {} } }
    }
    Process {
        id: revokeProc
        onExited: page.revokeNext()
    }
    // One app's grants of one kind, all at once (screen sharing remembers
    // one token per session), each through system-status.py's checked
    // `revoke`, never a shell string built from the store's values
    property var revokeQueue: []
    function revoke(list) {
        page.revokeQueue = list.slice()
        page.revokeNext()
    }
    function revokeNext() {
        if (page.revokeQueue.length === 0) { permProc.running = true; return }
        const p = page.revokeQueue[0]
        page.revokeQueue = page.revokeQueue.slice(1)
        revokeProc.command = [page.script, "revoke", p.table, p.id, p.app]
        revokeProc.running = true
    }
    // Grouped per app and kind: {app, label, glyph, list}
    readonly property var permGroups: {
        const m = {}, out = []
        for (const p of page.perms) {
            const k = p.app + "|" + p.label
            if (!m[k]) { m[k] = { app: p.app, label: p.label, list: [] }; out.push(m[k]) }
            m[k].list.push(p)
        }
        return out.sort((a, b) => a.app.localeCompare(b.app))
    }
    function appName(id) {
        const a = AppIndex.apps.find(x => (x.desktopId || "").replace(/\.desktop$/, "") === id || (x.exec || "").indexOf(id) >= 0)
        return a ? a.name : id.split(".").pop()
    }
    function permGlyph(label) {
        return label === "Camera" ? "\u{f0100}" : label === "Microphone" ? "\u{f036c}" : label === "Notifications" ? "\u{f009a}"
            : label === "Location" ? "\u{f034e}" : /screen/i.test(label) ? "\u{f0379}" : "\u{f033e}"
    }
    Column {
        visible: page.shows("permissions")
        width: page.width
        spacing: 6
        SectionLabel { text: "Allowed for Flatpak apps" }
        SettingsCaption {
            visible: page.permGroups.length === 0
            text: "No app has been given a permission yet."
        }
        Repeater {
            model: page.permGroups
            delegate: SettingsRow {
                required property var modelData
                compact: true
                clickable: false
                active: modelData.list.some(p => p.perms.indexOf("yes") >= 0)
                glyph: page.permGlyph(modelData.label)
                title: page.appName(modelData.app) + " · " + modelData.label
                subtitle: modelData.app + (modelData.list.length > 1 ? " · " + modelData.list.length + " remembered"
                    : modelData.list[0].perms === "yes" ? " · allowed" : modelData.list[0].perms === "no" ? " · denied" : "")
                SettingsButton {
                    label: "Forget"
                    enabled: !revokeProc.running && page.revokeQueue.length === 0
                    onClicked: page.revoke(modelData.list)
                }
            }
        }
        SettingsCaption {
            text: "Forgotten permissions are asked for again the next time the app needs them. Apps installed with dnf aren't sandboxed and don't ask."
        }
    }

    // ── History & Recents ──
    FileView {
        id: launcherRecent
        path: Quickshell.env("HOME") + "/.config/quickshell/launcher-recent.json"
        watchChanges: true
        onFileChanged: reload()
        printErrors: false
    }
    FileView {
        id: emojiRecent
        path: Quickshell.env("HOME") + "/.config/quickshell/emoji-recent.json"
        watchChanges: true
        onFileChanged: reload()
        printErrors: false
    }
    function countIn(fv, key) { try { return (JSON.parse(fv.text() || "{}")[key] || []).length } catch (e) { return 0 } }
    property int clipCount: -1
    property int recentFiles: -1
    Process {
        id: countProc
        command: ["sh", "-c", "cliphist list 2>/dev/null | wc -l; grep -c '<bookmark ' \"$HOME/.local/share/recently-used.xbel\" 2>/dev/null || echo 0"]
        stdout: StdioCollector {
            onStreamFinished: {
                const p = text.trim().split("\n")
                page.clipCount = parseInt(p[0]) || 0
                page.recentFiles = parseInt(p[1]) || 0
            }
        }
    }
    Process {
        id: clearProc
        onExited: countProc.running = true
    }
    function clearCmd(cmd) {
        clearProc.command = ["sh", "-c", cmd]
        clearProc.running = true
    }
    Column {
        visible: page.shows("history")
        width: page.width
        spacing: 6
        SectionLabel { text: "Remembered on this PC" }
        HistoryRow {
            glyph: "\u{f0147}"
            title: "Clipboard history"
            count: page.clipCount
            unit: "item"
            onClear: page.clearCmd("cliphist wipe")
        }
        HistoryRow {
            glyph: "\u{f009a}"
            title: "Notifications"
            count: NotificationHistory.entries.length
            unit: "notification"
            onClear: NotificationHistory.clear()
        }
        HistoryRow {
            glyph: "\u{f003b}"
            title: "Recent apps in the launcher"
            count: page.countIn(launcherRecent, "recent")
            unit: "app"
            onClear: launcherRecent.setText(JSON.stringify({ recent: [] }))
        }
        HistoryRow {
            glyph: "\u{f0785}"
            title: "Recent emoji"
            count: page.countIn(emojiRecent, "recent")
            unit: "emoji"
            onClear: {
                let d = {}
                try { d = JSON.parse(emojiRecent.text() || "{}") } catch (e) {}
                d.recent = []
                emojiRecent.setText(JSON.stringify(d))
            }
        }
        HistoryRow {
            glyph: "\u{f0214}" // nf-md-file_clock
            title: "Recent files"
            subtitleExtra: "what apps list under Recent"
            count: page.recentFiles
            unit: "file"
            onClear: page.clearCmd("printf '%s\\n' '<?xml version=\"1.0\" encoding=\"UTF-8\"?>' '<xbel version=\"1.0\" xmlns:bookmark=\"http://www.freedesktop.org/standards/desktop-bookmarks\" xmlns:mime=\"http://www.freedesktop.org/standards/shared-mime-info\"></xbel>' > \"$HOME/.local/share/recently-used.xbel\"")
        }
        SettingsRow {
            glyph: "\u{f0582}"
            title: "Recent VPN servers"
            subtitle: "In Proton VPN"
            chevron: true
            onClicked: SettingsState.show("vpn")
            onMore: SettingsState.show("vpn")
        }
    }

    onSectionChanged: page.loadFor(page.section)
    Component.onCompleted: page.loadFor(page.section)
    function loadFor(s) {
        if (s === "security" || s === "") secProc.running = true
        if (s === "permissions" || s === "") permProc.running = true
        if (s === "history" || s === "") countProc.running = true
    }

    component HistoryRow: SettingsRow {
        id: hr
        property int count: 0
        property string unit
        property string subtitleExtra: ""
        signal clear()
        clickable: false
        subtitle: (hr.count < 0 ? "…" : hr.count === 0 ? "Empty" : hr.count + " " + hr.unit + (hr.count === 1 || hr.unit === "emoji" ? "" : "s"))
            + (hr.subtitleExtra ? " · " + hr.subtitleExtra : "")
        SettingsButton {
            visible: hr.count > 0
            label: "Clear"
            onClicked: hr.clear()
        }
    }
}
