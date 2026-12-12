import QtQuick
import Quickshell
import Quickshell.Io

// Settings > Snapshots: snapper's "root" config (install.sh's Btrfs step) --
// the hourly timeline and how much of it is kept, taking a snapshot by
// hand, and the snapshots themselves (browse, keep, delete).
//
// Everything runs as the user through snapperd, which only answers users the
// config's ALLOW_USERS/ALLOW_GROUPS name: install.sh sets ALLOW_GROUPS=wheel
// (the people who can sudo anyway) plus SYNC_ACL, which also opens
// /.snapshots to them for browsing; a machine installed before that gets the
// same set-config here, once, through pkexec.
//
// Restoring stays in Btrfs Assistant. No `snapper rollback` button: it
// expects openSUSE's subvolume layout (the root a snapshot of its own, booted
// through the default subvolume), which a Fedora install doesn't have.
Column {
    id: page
    spacing: Theme.sectionSpacing + 6

    property string section: ""

    readonly property string script: Quickshell.env("HOME") + "/.config/quickshell/scripts/system-status.py"
    property var st: null
    readonly property var cfg: page.st?.config ?? {}
    readonly property bool ready: !!page.st && page.st.btrfs && page.st.installed && page.st.configured && page.st.allowed
    Process {
        id: stProc
        running: true
        command: [page.script, "snapshots"]
        stdout: StdioCollector { onStreamFinished: { try { page.st = JSON.parse(text) } catch (e) {} } }
    }
    // The timeline adds one an hour; a minute is plenty while the page is up
    Timer { interval: 60000; running: true; repeat: true; onTriggered: if (!stProc.running) stProc.running = true }

    Process {
        id: actProc
        stderr: StdioCollector { id: actErr }
        onExited: code => {
            page.error = code === 0 ? "" : (actErr.text.trim().split("\n").pop() || "Failed")
            page.pendingCfg = ({})
            stProc.running = true
        }
    }
    property string error: ""
    function act(args) {
        if (actProc.running) return
        page.error = ""
        actProc.command = args
        actProc.running = true
    }
    function snapper(args) { page.act(["snapper", "-c", "root"].concat(args)) }
    // set-config is root-only even for ALLOW_GROUPS members ("No permissions."
    // as the user, checked live), unlike create/modify/delete -- so settings go
    // through pkexec. The −/+ clicks collect in pendingCfg (shown right away)
    // and go out together once they stop, one password prompt per burst
    // rather than one per click; the switch applies at once.
    property var pendingCfg: ({})
    function setConfig(key, value, now) {
        const p = Object.assign({}, page.pendingCfg)
        p[key] = String(value)
        page.pendingCfg = p
        if (now) applyCfg.triggered()
        else applyCfg.restart()
    }
    Timer {
        id: applyCfg
        interval: 1500
        onTriggered: {
            applyCfg.stop()
            const pairs = Object.keys(page.pendingCfg).map(k => k + "=" + page.pendingCfg[k])
            if (pairs.length === 0) return
            if (actProc.running) { applyCfg.restart(); return }
            page.act(["pkexec", "snapper", "-c", "root", "set-config"].concat(pairs))
        }
    }
    function cfgValue(key) { return page.pendingCfg[key] ?? page.cfg[key] ?? "" }

    // Delete asks twice: the first click arms the button for a few seconds
    property int armed: 0
    Timer { id: disarm; interval: 3000; onTriggered: page.armed = 0 }

    property bool showAll: false
    readonly property var snaps: (page.st?.snapshots ?? []).slice().reverse() // newest first
    readonly property int shownCount: 8

    function limit(key) { return parseInt(page.cfgValue(key)) || 0 }
    readonly property bool timeline: page.cfgValue("TIMELINE_CREATE") === "yes"
    readonly property string keepText: {
        const parts = []
        for (const [k, n] of [["HOURLY", "hourly"], ["DAILY", "daily"], ["WEEKLY", "weekly"],
                              ["MONTHLY", "monthly"], ["YEARLY", "yearly"]]) {
            const v = page.limit("TIMELINE_LIMIT_" + k)
            if (v > 0) parts.push(v + " " + n)
        }
        return parts.length ? "keeps " + parts.join(", ") : "keeps none"
    }

    function when(s) {
        const d = new Date(String(s).replace(" ", "T"))
        if (isNaN(d)) return s
        const day = new Date(d); day.setHours(0, 0, 0, 0)
        const today = new Date(); today.setHours(0, 0, 0, 0)
        const diff = Math.round((today - day) / 86400000)
        const time = Qt.formatTime(d, TimeRegion.use24Hour ? "HH:mm" : "h:mm AP")
        if (diff === 0) return "Today " + time
        if (diff === 1) return "Yesterday " + time
        if (diff < 7) return Qt.formatDate(d, "dddd") + " " + time
        return Qt.formatDate(d, d.getFullYear() === new Date().getFullYear() ? "d MMM" : "d MMM yyyy") + " " + time
    }
    function snapTitle(s) {
        if (s.description === "timeline") return "Automatic snapshot"
        if (s.description) return s.description
        return s.type === "pre" ? "Before a change" : s.type === "post" ? "After a change" : "Snapshot"
    }
    function snapNote(s) {
        if (s.cleanup === "timeline") return "removed over time"
        if (s.cleanup === "number") return "removed when there are too many"
        if (s.cleanup === "") return "kept until you delete it"
        return s.cleanup
    }

    // ── Not usable (yet) ──
    Column {
        visible: !page.ready
        width: page.width
        spacing: 6
        SectionLabel { text: "Snapshots" }
        SettingsRow {
            clickable: false
            busy: !page.st || actProc.running
            glyph: "\u{f006f}" // nf-md-backup_restore
            title: !page.st ? "Checking…"
                : !page.st.btrfs ? "Not available"
                : !page.st.installed ? "Snapper isn't installed"
                : !page.st.configured ? "Snapshots aren't set up"
                : "Snapshots need your permission"
            subtitle: !page.st ? ""
                : !page.st.btrfs ? "The system drive isn't Btrfs, which snapshots need"
                : !page.st.installed ? "Install snapper and btrfs-assistant to take snapshots"
                : !page.st.configured ? "No snapper config for the system drive (install.sh creates one)"
                : "Snapper only answers accounts it's told about. Allow administrators (the wheel group) once to see and manage them here."
            SettingsButton {
                visible: !!page.st && page.st.btrfs && page.st.installed && page.st.configured && !page.st.allowed
                accent: true
                label: "Allow"
                busy: actProc.running
                // SYNC_ACL also lets the group into /.snapshots, for Browse
                onClicked: page.act(["pkexec", "snapper", "-c", "root", "set-config", "ALLOW_GROUPS=wheel", "SYNC_ACL=yes"])
            }
        }
        SettingsCaption {
            visible: page.error !== ""
            text: page.error
            color: Theme.critical
        }
    }

    // ── Automatic snapshots ──
    Column {
        visible: page.ready
        width: page.width
        spacing: 6
        SectionLabel { text: "Automatic snapshots" }
        SettingsRow {
            glyph: "\u{f0150}" // nf-md-clock_outline
            active: page.timeline && !!page.st?.timer
            busy: actProc.running
            title: "Snapshot every hour"
            subtitle: !page.st?.timer ? "snapper-timeline.timer is off, so nothing is taken"
                : page.timeline ? "Of the system drive; " + page.keepText : "Off"
            subtitleColor: !!page.st?.timer ? Theme.textMuted : Theme.critical
            Switch {
                checked: page.timeline
                enabled: !actProc.running
                onToggled: page.setConfig("TIMELINE_CREATE", page.timeline ? "no" : "yes", true)
            }
        }
        Repeater {
            model: [
                { key: "TIMELINE_LIMIT_HOURLY", title: "Hourly snapshots to keep", max: 48, glyph: "\u{f0150}" },
                { key: "TIMELINE_LIMIT_DAILY", title: "Daily snapshots to keep", max: 31, glyph: "\u{f00f0}" },
                { key: "TIMELINE_LIMIT_WEEKLY", title: "Weekly snapshots to keep", max: 12, glyph: "\u{f00f0}" },
                { key: "TIMELINE_LIMIT_MONTHLY", title: "Monthly snapshots to keep", max: 24, glyph: "\u{f00f0}" }
            ]
            delegate: SettingsStepRow {
                required property var modelData
                readonly property int value: page.limit(modelData.key)
                visible: page.timeline
                x: 24
                width: page.width - 24
                compact: true
                glyph: modelData.glyph // clock_outline / calendar_clock
                title: modelData.title
                valueText: String(value)
                canDecrease: value > 0 && !actProc.running
                canIncrease: value < modelData.max && !actProc.running
                onDecrease: page.setConfig(modelData.key, value - 1)
                onIncrease: page.setConfig(modelData.key, value + 1)
            }
        }
        SettingsCaption {
            text: "A snapshot is the system drive (not your home folder) as it was at that moment. It takes almost no space until files change, and old automatic ones are cleaned up each day. Changing these asks for your password."
        }
    }

    // ── Take one now ──
    Column {
        visible: page.ready
        width: page.width
        spacing: 6
        SectionLabel { text: "Take a snapshot" }
        SettingsField {
            id: descField
            glyph: "\u{f0100}" // nf-md-camera
            placeholder: "What's about to change? (optional)"
            onAccepted: takeBtn.clicked()
            SettingsButton {
                id: takeBtn
                accent: true
                label: "Take snapshot"
                busy: actProc.running
                onClicked: {
                    // Manual snapshots get no cleanup algorithm: kept until deleted
                    page.snapper(["create", "--description", descField.text.trim() || "Taken from Settings"])
                    descField.text = ""
                }
            }
        }
    }

    // ── The snapshots ──
    Column {
        visible: page.ready
        width: page.width
        spacing: 6
        SectionLabel { text: "Snapshots" + (page.snaps.length ? " (" + page.snaps.length + ")" : "") }
        SettingsRow {
            visible: page.snaps.length === 0
            clickable: false
            compact: true
            glyph: "\u{f006f}"
            title: "No snapshots yet"
            subtitle: page.timeline ? "The first automatic one is taken on the hour" : "Take one above"
        }
        Repeater {
            model: page.showAll ? page.snaps : page.snaps.slice(0, page.shownCount)
            delegate: SettingsRow {
                id: snap
                required property var modelData
                readonly property bool kept: snap.modelData.cleanup === ""
                clickable: false
                compact: true
                active: snap.kept
                glyph: snap.modelData.description === "timeline" ? "\u{f0150}" : "\u{f0100}"
                title: page.snapTitle(snap.modelData)
                titleTail: "#" + snap.modelData.number
                subtitle: page.when(snap.modelData.date) + " · " + page.snapNote(snap.modelData)
                SettingsButton {
                    label: "Browse"
                    onClicked: Quickshell.execDetached(["nautilus", "--new-window", "/.snapshots/" + snap.modelData.number + "/snapshot"])
                }
                // An automatic one can be pinned so the cleanup leaves it alone
                SettingsButton {
                    visible: !snap.kept
                    label: "Keep"
                    busy: actProc.running
                    onClicked: page.snapper(["modify", "--cleanup-algorithm", "", String(snap.modelData.number)])
                }
                SettingsButton {
                    readonly property bool isArmed: page.armed === snap.modelData.number
                    label: isArmed ? "Delete?" : "Delete"
                    accent: isArmed
                    busy: actProc.running
                    onClicked: {
                        if (!isArmed) { page.armed = snap.modelData.number; disarm.restart(); return }
                        page.armed = 0
                        page.snapper(["delete", String(snap.modelData.number)])
                    }
                }
            }
        }
        SettingsRow {
            visible: page.snaps.length > page.shownCount
            compact: true
            glyph: "\u{f006f}"
            title: page.showAll ? "Show fewer" : "Show all " + page.snaps.length
            onClicked: page.showAll = !page.showAll
            Text {
                anchors.verticalCenter: parent ? parent.verticalCenter : undefined
                rightPadding: 4
                text: "\u{f0140}" // nf-md-chevron_down
                rotation: page.showAll ? 180 : 0
                color: Theme.textMuted
                font.family: Theme.fontFamily
                font.pixelSize: Theme.fontSize + 2
            }
        }
        SettingsCaption {
            visible: page.error !== ""
            text: page.error
            color: Theme.critical
        }
    }

    // ── Restore ──
    Column {
        visible: page.ready
        width: page.width
        spacing: 6
        SectionLabel { text: "Restore" }
        SettingsRow {
            glyph: "\u{f006f}"
            title: "Open Btrfs Assistant"
            subtitle: "Put the whole system back to a snapshot, or compare and restore files"
            chevron: true
            onClicked: Quickshell.execDetached(["btrfs-assistant-launcher"])
            onMore: clicked()
        }
        SettingsCaption {
            text: "To get back a single file, Browse a snapshot and copy it out. Restoring the whole system asks for your password and needs a restart."
        }
    }
}
