import QtQuick
import Quickshell
import Quickshell.Io

// Settings > Storage & Drives: how full each filesystem is (system-status.py
// storage: df, one row per filesystem, not per btrfs subvolume) and
// removable drives (lsblk), mounted, opened and ejected through udisksctl
// -- no root needed for a drive the user plugged in.
Column {
    id: page
    spacing: Theme.sectionSpacing + 6

    property string section: ""

    readonly property string script: Quickshell.env("HOME") + "/.config/quickshell/scripts/system-status.py"
    property var st: ({ mounts: [], removable: [] })
    Process {
        id: stProc
        running: true
        command: [page.script, "storage"]
        stdout: StdioCollector { onStreamFinished: { try { page.st = JSON.parse(text) } catch (e) {} } }
    }
    // Drives come and go: re-read every few seconds while the page is up
    Timer { interval: 4000; running: true; repeat: true; onTriggered: if (!stProc.running) stProc.running = true }
    Process {
        id: actProc
        stderr: StdioCollector { id: actErr }
        onExited: code => {
            page.error = code === 0 ? "" : (actErr.text.trim().split("\n").pop() || "Failed")
            stProc.running = true
        }
    }
    property string error: ""
    function act(args) {
        if (actProc.running) return
        actProc.command = args
        actProc.running = true
    }

    function size(b) {
        const u = ["B", "KB", "MB", "GB", "TB"]
        let i = 0
        while (b >= 1000 && i < u.length - 1) { b /= 1000; i++ }
        return (b >= 100 || i === 0 ? Math.round(b) : b.toFixed(1)) + " " + u[i]
    }
    function mountTitle(m) {
        if (m.target === "/") return "System"
        if (m.fstype === "fuse.sshfs") return m.target.split("/").pop() + " (over the network)"
        return m.target.split("/").pop() || m.target
    }

    Column {
        width: page.width
        spacing: 6
        SectionLabel { text: "Disks" }
        Repeater {
            model: page.st.mounts
            delegate: SettingsCard {
                id: disk
                required property var modelData
                readonly property real frac: disk.modelData.size > 0 ? disk.modelData.used / disk.modelData.size : 0
                glyph: disk.modelData.fstype === "fuse.sshfs" ? "\u{f011c}" : "\u{f02ca}" // cellphone / harddisk
                active: disk.modelData.target === "/"
                title: page.mountTitle(disk.modelData)
                subtitle: disk.modelData.target + " · " + disk.modelData.fstype
                trailing: Text {
                    text: page.size(disk.modelData.avail) + " free of " + page.size(disk.modelData.size)
                    color: Theme.text
                    font.family: Theme.uiFontFamily
                    font.pixelSize: Theme.fontSize - 1
                    font.bold: true
                }
                Rectangle {
                    width: parent.width
                    height: Theme.trackHeight
                    radius: height / 2
                    color: Theme.track
                    Rectangle {
                        width: parent.width * disk.frac
                        height: parent.height
                        radius: parent.radius
                        color: disk.frac > 0.9 ? Theme.danger : Theme.accent
                    }
                }
            }
        }
        SettingsRow {
            glyph: "\u{f0349}" // nf-md-magnify
            title: "See what takes space"
            subtitle: "Disk Usage Analyzer, or ncdu in a terminal"
            chevron: true
            // GNOME's Disk Usage Analyzer if installed, else ncdu/du in a terminal
            onClicked: Quickshell.execDetached(["sh", "-c", "command -v baobab >/dev/null && exec baobab || exec kitty sh -c 'command -v ncdu >/dev/null && ncdu ~ || du -h -d1 ~ | sort -h; read _'"])
            onMore: clicked()
        }
    }

    Column {
        width: page.width
        spacing: 6
        SectionLabel { text: "Removable drives" }
        SettingsRow {
            visible: page.st.removable.length === 0
            clickable: false
            compact: true
            glyph: "\u{f0553}" // nf-md-usb
            title: "Nothing plugged in"
            subtitle: "USB drives and SD cards show up here"
        }
        Repeater {
            model: page.st.removable
            delegate: SettingsRow {
                required property var modelData
                clickable: false
                active: modelData.mount !== ""
                busy: actProc.running
                glyph: "\u{f02ca}"
                title: modelData.label || modelData.model || modelData.path
                subtitle: page.size(modelData.size) + " · " + modelData.fstype + (modelData.mount ? " · " + modelData.mount : " · not mounted")
                SettingsButton {
                    visible: modelData.mount === ""
                    label: "Mount"
                    onClicked: page.act(["udisksctl", "mount", "-b", modelData.path])
                }
                SettingsButton {
                    visible: modelData.mount !== ""
                    label: "Open"
                    onClicked: Quickshell.execDetached(["nautilus", "--new-window", modelData.mount])
                }
                SettingsButton {
                    label: "Eject"
                    onClicked: page.act(["sh", "-c", "udisksctl unmount -b \"$1\" 2>/dev/null; udisksctl power-off -b \"$2\"", "sh", modelData.path, modelData.disk])
                }
            }
        }
        SettingsCaption {
            visible: page.error !== ""
            text: page.error
            color: Theme.critical
        }
    }
}
