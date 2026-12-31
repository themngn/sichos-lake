pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

// Memory use for the bar's MemoryUsage widget, sampled once for every
// screen's bar. Separate from SystemStats, which reads a dozen sensors and
// only while the Controls card is open; this one has to run all the time, so
// it reads nothing but /proc/meminfo.
QtObject {
    id: root

    readonly property real threshold: 0.9
    property real used: 0      // 0..1, same definition as SystemStats.ram
    property real usedGb: 0
    property real totalGb: 0
    readonly property bool high: root.used > root.threshold
    // Above the threshold at some point in the last 15 seconds. Its own flag,
    // not the timer's `running`: restart() drops that to false for a moment,
    // which hid and re-showed the widget on every sample.
    property bool recentlyHigh: false

    property Timer _hold: Timer {
        interval: 15000
        onTriggered: root.recentlyHigh = false
    }

    property Timer _poll: Timer {
        interval: 2000
        repeat: true
        triggeredOnStart: true
        running: BarSettings.isEnabled("memory")
        onTriggered: root._mem.reload()
    }

    property FileView _mem: FileView {
        path: "/proc/meminfo"
        printErrors: false
        onLoaded: {
            const text = root._mem.text()
            const kb = (key) => Number((text.match(new RegExp("^" + key + ":\\s+(\\d+)", "m")) || [])[1] || 0)
            const total = kb("MemTotal")
            if (total <= 0) return
            const usedKb = total - kb("MemAvailable")
            root.used = usedKb / total
            root.usedGb = usedKb / 1048576
            root.totalGb = total / 1048576
            if (root.high) {
                root.recentlyHigh = true
                root._hold.restart()
            }
        }
    }
}
