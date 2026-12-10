import QtQuick
import Quickshell
import Quickshell.Io

// Settings > About: this machine and the software stack it runs.
// Hardware/OS facts come from scripts/system-info.py (read once per page
// open -- none of it changes while the window is up, except uptime, which
// is computed from the boot time here); the SichOS version is
// SichosVersion's, same as the Control Center footer.
Column {
    id: page
    property string section: "" // set by SettingsWindow; no subpages here
    spacing: Theme.sectionSpacing + 6

    property var info: null

    function bytes(n) {
        if (!n) return ""
        const gb = n / 1e9
        return gb >= 1000 ? (gb / 1000).toFixed(1) + " TB" : Math.round(gb) + " GB"
    }
    // The size printed on the box: MemTotal is a bit under it (firmware and
    // iGPU reservations -- 14.9 GiB on a 16 GB machine), so round up to even
    function memText(n) { return n ? Math.ceil(n / 1073741824 / 2) * 2 + " GB" : "" }
    function uptimeText(boot) {
        if (!boot) return ""
        const m = Math.floor((Date.now() / 1000 - boot) / 60)
        const d = Math.floor(m / 1440), h = Math.floor(m % 1440 / 60)
        return (d > 0 ? d + (d === 1 ? " day, " : " days, ") : "") + (d > 0 || h > 0 ? h + " h " : "") + (m % 60) + " min"
    }
    property real _now: Date.now()
    Timer { interval: 60000; running: true; repeat: true; onTriggered: page._now = Date.now() }

    Process {
        running: true
        command: ["python3", Quickshell.env("HOME") + "/.config/quickshell/scripts/system-info.py"]
        stdout: StdioCollector {
            onStreamFinished: { try { page.info = JSON.parse(text) } catch (e) { } }
        }
    }
    Component.onCompleted: SichosVersion.refresh(false)

    // ── Hero: the machine's name and what it is ──
    Rectangle {
        width: parent.width
        height: 96
        radius: Theme.surfaceRadius
        color: Theme.settingsFill
        Rectangle {
            id: logo
            x: 20
            anchors.verticalCenter: parent.verticalCenter
            width: 56
            height: 56
            radius: 28
            color: Theme.accent
            Text {
                anchors.centerIn: parent
                text: "\uf30a" // nf-linux-fedora
                color: Theme.textOnLight
                font.family: Theme.fontFamily
                font.pixelSize: 30
            }
        }
        Column {
            anchors.left: logo.right
            anchors.leftMargin: 16
            anchors.right: parent.right
            anchors.rightMargin: 20
            anchors.verticalCenter: parent.verticalCenter
            spacing: 3
            Text {
                text: page.info ? page.info.hostname : ""
                color: Theme.text
                font.family: Theme.uiFontFamily
                font.pixelSize: Theme.fontSize + 6
                font.bold: true
            }
            Text {
                width: parent.width
                elide: Text.ElideRight
                text: page.info ? [page.info.model, "SichOS on " + page.info.os].filter(s => s).join(" · ") : "…"
                color: Theme.textMuted
                font.family: Theme.uiFontFamily
                font.pixelSize: Theme.fontSize - 1
            }
        }
    }

    Column {
        width: parent.width
        spacing: 6
        SectionLabel { text: "Hardware" }
        SettingsRow {
            clickable: false
            glyph: "\u{f0ee0}" // nf-md-cpu_64_bit
            title: "Processor"
            subtitle: page.info ? page.info.cpu.model + " · " + page.info.cpu.threads + " threads" : "…"
        }
        SettingsRow {
            clickable: false
            glyph: "\u{f08ae}" // nf-md-expansion_card
            title: "Graphics"
            subtitle: page.info ? page.info.gpus.join(", ") || "Unknown" : "…"
        }
        SettingsRow {
            clickable: false
            glyph: "\u{f035b}" // nf-md-memory
            title: "Memory"
            subtitle: page.info ? page.memText(page.info.memory) : "…"
        }
        SettingsRow {
            id: diskRow
            clickable: false
            glyph: "\u{f02ca}" // nf-md-harddisk
            title: "Storage"
            readonly property real used: page.info ? page.info.disk.used / page.info.disk.total : 0
            subtitle: page.info ? page.bytes(page.info.disk.used) + " of " + page.bytes(page.info.disk.total) + " used" : "…"
            // Fill bar on the right, like the Controls card's system strip
            Rectangle {
                width: 120
                height: 6
                radius: 3
                color: Theme.track
                Rectangle {
                    width: parent.width * diskRow.used
                    height: parent.height
                    radius: 3
                    color: diskRow.used > 0.9 ? Theme.critical : Theme.accent
                }
            }
        }
    }

    Column {
        width: parent.width
        spacing: 6
        SectionLabel { text: "Software" }
        SettingsRow {
            glyph: "\u{f06b0}" // nf-md-update
            title: "SichOS"
            titleTail: SichosVersion.known ? SichosVersion.info.deployed + " · " + SichosVersion.name : ""
            subtitle: SichosVersion.known ? SichosVersion.info.deployed_subject : "Version unknown"
            chevron: true
            onClicked: SettingsState.show("updates")
            onMore: SettingsState.show("updates")
        }
        SettingsRow {
            clickable: false
            glyph: "\u{f033d}" // nf-md-linux
            title: "Kernel"
            subtitle: page.info ? page.info.kernel : "…"
        }
        SettingsRow {
            clickable: false
            glyph: "\u{f056e}" // nf-md-view_dashboard
            title: "Desktop"
            subtitle: page.info ? ["Hyprland " + page.info.hyprland, "Quickshell " + page.info.quickshell].join(" · ") : "…"
        }
        SettingsRow {
            clickable: false
            glyph: "\u{f0954}" // nf-md-clock_outline
            title: "Uptime"
            subtitle: page._now && page.info ? page.uptimeText(page.info.bootTime) : "…"
        }
    }

    Row {
        spacing: 8
        SettingsButton {
            label: "Copy details"
            onClicked: {
                const i = page.info
                if (!i) return
                Quickshell.execDetached(["wl-copy", [
                    "Host: " + i.hostname, "Model: " + i.model, "OS: " + i.os,
                    "SichOS: " + (SichosVersion.known ? SichosVersion.info.deployed + " (" + SichosVersion.name + ")" : "?"),
                    "Kernel: " + i.kernel, "CPU: " + i.cpu.model + " (" + i.cpu.threads + " threads)",
                    "GPU: " + i.gpus.join(", "), "Memory: " + page.memText(i.memory),
                    "Hyprland: " + i.hyprland, "Quickshell: " + i.quickshell
                ].join("\n")])
            }
        }
        SettingsButton {
            label: "Open fastfetch"
            // Same window as the launcher's System Info (float-center-info rule)
            onClicked: Quickshell.execDetached(["kitty", "--hold", "--class", "sichos-info", "-e", "fastfetch"])
        }
    }
}
