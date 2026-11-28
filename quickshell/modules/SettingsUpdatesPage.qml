import QtQuick
import Quickshell
import Quickshell.Io

// Settings > Updates: the two kinds of update this machine gets.
//  - SichOS itself: the config deployed from the repo checkout by update.sh
//    (SichosVersion = `update.sh info`; recent commits = `update.sh list`).
//    Pulling deploys through the git hooks; system files need sudo, so
//    `update.sh system` runs in kitty, same as the session's notification.
//  - Packages: dnf + Flatpak, from system-update-check.py's cache (the bar's
//    System Update widget polls it every 30 min; "Check now" here runs the
//    same script, which rewrites the cache this page watches).
Column {
    id: page
    spacing: Theme.sectionSpacing + 6

    // Which subpage (SettingsState's children) is showing; "" = all of it
    property string section: ""
    function shows(s) { return page.section === "" || page.section === s }
    readonly property bool hasRepo: SichosVersion.repo !== ""

    // ── SichOS ─────────────────────────────────────────────────────────
    property var commits: []
    function refreshCommits() {
        if (!page.hasRepo || listProc.running) return
        listProc.command = [SichosVersion.repo + "/update.sh", "list", "8"]
        listProc.running = true
    }
    Process {
        id: listProc
        stdout: StdioCollector {
            onStreamFinished: {
                // "*H 5534d31 2026-11-14 (HEAD -> main, origin/main) Subject":
                // * = deployed, H = HEAD
                page.commits = text.split("\n").filter(l => l.length > 3).map(l => {
                    const m = l.slice(3).match(/^(\S+) (\S+)(?: \(([^)]*)\))? (.*)$/)
                    return m ? { deployed: l[0] === "*", head: l[1] === "H", hash: m[1], date: m[2],
                                 refs: m[3] || "", subject: m[4] } : null
                }).filter(c => c)
            }
        }
    }
    // Refresh both on open and every 30s while the page is up (with a fetch
    // when the last one is over 10 min old -- update.sh info decides)
    Timer {
        interval: 30000
        running: true
        repeat: true
        triggeredOnStart: true
        onTriggered: { SichosVersion.refresh(true); page.refreshCommits() }
    }
    Connections {
        target: SichosVersion
        function onInfoChanged() { page.refreshCommits() }
    }

    function inRepoTerminal(cmd) {
        Quickshell.execDetached(["kitty", "--class", "sichos-update-console", "--hold",
            "--directory", SichosVersion.repo, "sh", "-c", cmd])
    }
    function setAutoUpdate(on) {
        // Both conditions update.sh info checks for "hooks": the hooks path
        // (install.sh sets it) and sichos.autodeploy not false
        autoProc.command = on
            ? ["sh", "-c", "git -C \"$1\" config core.hooksPath githooks && git -C \"$1\" config --unset sichos.autodeploy; true", "sh", SichosVersion.repo]
            : ["git", "-C", SichosVersion.repo, "config", "sichos.autodeploy", "false"]
        autoProc.running = true
    }
    Process {
        id: autoProc
        onExited: SichosVersion.refresh(false)
    }

    Column {
        visible: page.shows("updates-sichos")
        width: parent.width
        spacing: 6
        SectionLabel { text: "SichOS" }

        SettingsRow {
            clickable: false
            active: true
            glyph: "\u{f06b0}" // nf-md-update
            title: SichosVersion.known ? SichosVersion.name : "SichOS"
            titleTail: SichosVersion.known ? SichosVersion.info.deployed : ""
            subtitle: !page.hasRepo ? "No repo checkout recorded (~/.local/state/sichos/repo)"
                : !SichosVersion.known ? "Reading…"
                : SichosVersion.info.deployed_subject + (SichosVersion.info.deployed_at
                    ? " · deployed " + SichosVersion.ago(SichosVersion.info.deployed_at) : "")
            SettingsButton {
                visible: page.hasRepo
                label: "Details"
                onClicked: SichosVersion.openDetails()
            }
        }
        SettingsRow {
            visible: SichosVersion.known
            clickable: false
            glyph: SichosVersion.flags.length ? "\u{f0026}" : "\u{f012c}" // nf-md-alert / check
            title: SichosVersion.flags.length ? "Needs a look" : "Up to date"
            subtitle: SichosVersion.flags.length ? SichosVersion.flags.join(" · ")
                : "Deployed commit matches " + (SichosVersion.info?.upstream || "the checkout")
        }
        SettingsRow {
            visible: SichosVersion.behindOrigin > 0
            clickable: false
            glyph: "\u{f01da}" // nf-md-download
            title: SichosVersion.behindOrigin + (SichosVersion.behindOrigin === 1 ? " new commit" : " new commits")
            subtitle: "On " + (SichosVersion.info?.upstream ?? "") + " -- pulling deploys them"
            SettingsButton {
                accent: true
                label: "Pull"
                onClicked: page.inRepoTerminal("git pull --ff-only")
            }
        }
        SettingsRow {
            visible: SichosVersion.systemPending > 0
            clickable: false
            glyph: "\u{f0483}" // nf-md-shield_lock
            title: "System changes waiting"
            subtitle: SichosVersion.systemPending + " item(s) that need sudo (system files, packages)"
            SettingsButton {
                accent: true
                label: "Apply"
                onClicked: page.inRepoTerminal("./update.sh system")
            }
        }
        SettingsRow {
            visible: page.hasRepo
            clickable: false
            glyph: "\u{f0450}" // nf-md-refresh
            title: "Automatic updates"
            subtitle: SichosVersion.hooks ? "Every commit, pull and branch switch deploys"
                : "Off -- changes deploy only with ./update.sh"
            Switch {
                checked: SichosVersion.hooks
                onToggled: page.setAutoUpdate(!SichosVersion.hooks)
            }
        }
    }

    Column {
        width: parent.width
        spacing: 4
        visible: page.shows("updates-sichos") && page.commits.length > 0
        SectionLabel { text: "Recent changes" }
        Repeater {
            model: page.commits
            delegate: SettingsRow {
                required property var modelData
                compact: true
                clickable: false
                selected: modelData.deployed
                glyph: modelData.deployed ? "\u{f012c}" : "\u{f0718}" // check / source-commit
                active: modelData.deployed
                title: modelData.subject
                subtitle: modelData.hash + " · " + modelData.date
                    + (modelData.deployed ? " · deployed" : "") + (modelData.head && !modelData.deployed ? " · HEAD" : "")
            }
        }
    }

    // ── Packages ───────────────────────────────────────────────────────
    property var pkg: null
    FileView {
        path: Quickshell.env("HOME") + "/.config/quickshell/system-update-cache.json"
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: { try { page.pkg = JSON.parse(text()) } catch (e) { } }
    }
    Process {
        id: checkProc
        command: ["python3", Quickshell.env("HOME") + "/.config/quickshell/scripts/system-update-check.py"]
        stdout: StdioCollector {
            onStreamFinished: { try { page.pkg = JSON.parse(text) } catch (e) { } }
        }
    }
    // Attached, not detached: re-check once the console closes, so the
    // count drops right away (same as SystemUpdate.qml's updateProc)
    Process {
        id: updateProc
        command: ["kitty", "--class", "sichos-update-console", "--hold",
                  "-e", "bash", Quickshell.env("HOME") + "/.config/quickshell/scripts/system-update-run.sh"]
        onExited: checkProc.running = true
    }

    readonly property int pkgCount: page.pkg?.count ?? 0
    readonly property var pkgList: page.pkg?.packages ?? []

    Column {
        visible: page.shows("updates-packages")
        width: parent.width
        spacing: 6
        SectionLabel { text: "Packages" }
        SettingsRow {
            clickable: false
            active: page.pkgCount > 0
            busy: checkProc.running
            glyph: "\u{f03d3}" // nf-md-package_variant
            title: checkProc.running ? "Checking…"
                : page.pkg === null ? "Not checked yet"
                : page.pkgCount === 0 ? "Everything is up to date"
                : page.pkgCount + (page.pkgCount === 1 ? " update" : " updates")
            subtitle: page.pkg === null ? "" : [
                page.pkgCount > 0 ? (page.pkg.dnfCount ?? 0) + " system · " + (page.pkg.flatpakCount ?? 0) + " Flatpak" : "",
                page.pkg.checkedAt ? "checked " + SichosVersion.ago(new Date(page.pkg.checkedAt * 1000).toISOString()) : "",
                page.pkg.lastCheckOk === false ? "last check failed" : ""
            ].filter(s => s).join(" · ")
            SettingsButton {
                label: "Check now"
                busy: checkProc.running
                onClicked: checkProc.running = true
            }
            SettingsButton {
                visible: page.pkgCount > 0
                accent: true
                busy: updateProc.running
                label: updateProc.running ? "Updating…" : "Update all"
                onClicked: updateProc.running = true
            }
        }
        SettingsRow {
            visible: page.pkg?.rebootNeeded === true
            clickable: false
            glyph: "\u{f0709}" // nf-md-restart
            title: "Restart required"
            subtitle: "Installed updates take effect after a restart"
            SettingsButton {
                label: "Restart"
                onClicked: Quickshell.execDetached(["quickshell", "ipc", "call", "power", "run", "reboot"])
            }
        }
        Repeater {
            model: page.pkgList.slice(0, 10)
            delegate: SettingsRow {
                required property var modelData
                compact: true
                clickable: false
                glyph: modelData.kind === "flatpak" ? "\u{f03d3}" : "\uf30a" // package / nf-linux-fedora
                title: modelData.name
                titleTail: modelData.kind === "flatpak" ? "Flatpak" : ""
                subtitle: modelData.version
            }
        }
        SettingsCaption {
            visible: page.pkgList.length > 10
            text: "and " + (page.pkgList.length - 10) + " more"
        }
    }
    // ── Firmware (fwupd, through system-status.py firmware) ──
    property var fw: null
    property bool fwLoading: false
    Process {
        id: fwProc
        command: [Quickshell.env("HOME") + "/.config/quickshell/scripts/system-status.py", "firmware"]
        onRunningChanged: page.fwLoading = running
        stdout: StdioCollector { onStreamFinished: { try { page.fw = JSON.parse(text) } catch (e) {} } }
    }
    onSectionChanged: if (page.section === "updates-firmware" && !page.fw) fwProc.running = true
    Component.onCompleted: if (page.section === "updates-firmware") fwProc.running = true
    Column {
        visible: page.shows("updates-firmware")
        width: page.width
        spacing: 6
        SectionLabel { text: "Firmware" }
        SettingsRow {
            clickable: false
            glyph: "\u{f061a}"
            busy: page.fwLoading
            active: !!page.fw && page.fw.updates.length > 0
            title: page.fwLoading ? "Checking…" : !page.fw ? "Firmware" : page.fw.updates.length === 0 ? "Firmware is up to date"
                : page.fw.updates.length + (page.fw.updates.length === 1 ? " update available" : " updates available")
            subtitle: "From LVFS, the Linux Vendor Firmware Service (fwupd)"
            SettingsButton {
                label: "Check again"
                enabled: !page.fwLoading
                onClicked: fwProc.running = true
            }
            SettingsButton {
                visible: !!page.fw && page.fw.updates.length > 0
                accent: true
                label: "Update"
                // fwupd asks for confirmation and a reboot itself
                onClicked: Quickshell.execDetached(["kitty", "--title", "Firmware update", "sh", "-c",
                    "fwupdmgr refresh; fwupdmgr update; echo; read -p 'Press Enter to close' _"])
            }
        }
        Repeater {
            model: page.fw ? page.fw.updates : []
            delegate: SettingsRow {
                required property var modelData
                x: 24
                width: page.width - 24
                compact: true
                clickable: false
                active: true
                glyph: "\u{f06b0}"
                title: modelData.name
                subtitle: modelData.from + " → " + modelData.to + (modelData.summary ? " · " + modelData.summary : "")
            }
        }
        SectionLabel { text: "Devices"; topPadding: 12 }
        Repeater {
            model: page.fw ? page.fw.devices.filter(d => d.updatable) : []
            delegate: SettingsRow {
                required property var modelData
                compact: true
                clickable: false
                glyph: "\u{f061a}"
                title: modelData.name
                subtitle: [modelData.vendor, modelData.version ? "version " + modelData.version : ""].filter(t => t).join(" · ")
            }
        }
        SettingsCaption {
            visible: !!page.fw && !page.fw.devices.some(d => d.updatable)
            text: "No device here takes firmware updates through fwupd."
        }
    }
}
