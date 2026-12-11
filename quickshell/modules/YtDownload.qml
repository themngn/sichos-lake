pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

// The launcher's YouTube downloader (Launcher.qml shows it when the query is
// a YouTube link): `probe` reads the video once per URL through
// scripts/yt-download.py, `download` starts that script detached -- so a
// shell reload doesn't cut a download off -- and `jobs` is its progress,
// read back with `status` while the launcher is open.
QtObject {
    id: root
    readonly property string script: Quickshell.env("HOME") + "/.config/quickshell/scripts/yt-download.py"

    // youtube.com/watch?v=, youtu.be/, /shorts/, /live/, music.youtube.com,
    // m.youtube.com -- the 11-character video id, so a channel or playlist
    // link isn't taken for a video.
    function isVideoUrl(text) {
        return /^\s*(https?:\/\/)?((www|m|music)\.)?(youtube\.com\/(watch\?(.*&)?v=|shorts\/|live\/|embed\/)|youtu\.be\/)[\w-]{11}/i.test(text)
    }
    function normalize(text) {
        const t = text.trim()
        return /^https?:\/\//i.test(t) ? t : "https://" + t
    }

    // url -> probe result ({title, channel, duration, views, thumb, heights,
    // sizes, audioSize} or {error}). Reassigned, never mutated in place, so
    // bindings on it (the launcher's `filtered`) update.
    property var infos: ({})
    property string loadingUrl: ""
    property string _pending: ""

    function probe(text) {
        const url = root.normalize(text)
        // A failed probe (a network blip) is tried again on the next paste.
        if ((root.infos[url] && !root.infos[url].error) || url === root.loadingUrl) return
        // Wait until the running probe exits: stopping and restarting a
        // Process in one tick doesn't reliably run it again.
        root._pending = url
        if (!root._probe.running) root._startPending()
    }
    function _startPending() {
        if (!root._pending) return
        root.loadingUrl = root._pending
        root._pending = ""
        root._probe.command = ["python3", root.script, "probe", root.loadingUrl]
        root._probe.running = true
    }
    property Process _probe: Process {
        stdout: StdioCollector {
            onStreamFinished: {
                let info
                try { info = JSON.parse(text) } catch (e) { info = { error: "Couldn't read this video" } }
                const next = Object.assign({}, root.infos)
                next[root.loadingUrl] = info
                root.infos = next
            }
        }
        onExited: {
            root.loadingUrl = ""
            root._startPending()
        }
    }

    // [{key, url, preset, title, status: running|done|failed, percent,
    // speed, eta, file, error}]
    property var jobs: []
    function jobFor(url, preset) {
        for (const j of root.jobs) if (j.url === url && j.preset === preset) return j
        return null
    }
    readonly property bool anyRunning: root.jobs.some(j => j.status === "running")

    function download(url, preset, title, thumb) {
        Quickshell.execDetached(["python3", root.script, "get", url, preset, title || "", thumb || ""])
        // Show it as started right away; the first status read replaces this.
        const others = root.jobs.filter(j => !(j.url === url && j.preset === preset))
        root.jobs = others.concat([{ url: url, preset: preset, title: title, status: "running", percent: 0, speed: "", eta: "Starting…", file: "", error: "" }])
        root._statusSoon.restart()
    }

    function refresh() {
        if (!root._status.running) root._status.running = true
    }
    property Process _status: Process {
        command: ["python3", root.script, "status"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const list = JSON.parse(text)
                    if (!Array.isArray(list)) return
                    // Keep an optimistic "started" entry until the script's
                    // own file for it exists (it takes a moment to start).
                    const pending = root.jobs.filter(j => !j.key && !list.some(l => l.url === j.url && l.preset === j.preset))
                    root.jobs = list.concat(pending)
                } catch (e) {}
            }
        }
    }
    property Timer _statusSoon: Timer { interval: 1500; onTriggered: root.refresh() }
    // Polled only while someone is looking (the launcher sets `watching`).
    property bool watching: false
    onWatchingChanged: if (root.watching) root.refresh()
    property Timer _poll: Timer {
        interval: 1000
        repeat: true
        running: root.watching && root.anyRunning
        onTriggered: root.refresh()
    }
}
