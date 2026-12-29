pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

// Text rendering for QD-OLED screens (Settings > Displays > Text Rendering).
// oled-text/build.sh's `launch` wrapper reads the strengths from this JSON
// when it starts quickshell or Firefox: 0 = plain grayscale, 100 = the
// measured subpixel positions. FreeType takes them once per process, so a
// change needs a restart of the app, and applies on every screen.
QtObject {
    id: root

    readonly property int shell: _adapter.shell
    readonly property int firefox: _adapter.firefox
    function setShell(v) { _adapter.shell = v }
    function setFirefox(v) { _adapter.firefox = v }

    // What this process was started with (`launch` exports it; unset = plain)
    readonly property int running: parseInt(Quickshell.env("SICHOS_OLED_TEXT") || "0")
    readonly property bool restartNeeded: root.installed && root.running !== root.shell

    readonly property string dir: Quickshell.env("HOME") + "/.local/lib/sichos-oled-text"
    // Built on this machine; Firefox wired to `launch` (by hand, per machine)
    property bool installed: false
    property bool firefoxWired: false
    property bool checked: false
    function refresh() { _check.running = true }

    // Detached, since it outlives this process; Settings comes back on the same page.
    function restartShell() {
        Quickshell.execDetached(["sh", "-c",
            "quickshell kill; sleep 0.7; hyprctl eval \"hl.exec_cmd('$1/launch quickshell')\"; "
            + "for i in $(seq 30); do sleep 0.3; quickshell ipc call settings open text-rendering 2>/dev/null && break; done",
            "sh", root.dir])
    }

    property Process _check: Process {
        command: ["sh", "-c", "[ -x \"$1/launch\" ] && echo installed; "
            + "grep -lsq sichos-oled-text/launch ~/.local/bin/*firefox* ~/.local/share/applications/*irefox*.desktop && echo firefox",
            "sh", root.dir]
        stdout: StdioCollector {
            onStreamFinished: {
                root.installed = this.text.includes("installed")
                root.firefoxWired = this.text.includes("firefox")
                root.checked = true
            }
        }
    }
    property FileView _file: FileView {
        path: Quickshell.env("HOME") + "/.config/quickshell/oled-text.json"
        printErrors: false
        onAdapterUpdated: writeAdapter()

        adapter: JsonAdapter {
            id: _adapter
            property int shell: 50
            property int firefox: 50
        }
    }
}
