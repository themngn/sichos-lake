import QtQuick
import Quickshell
import Quickshell.Io

// Settings > Wallpaper & Colors: the wallpapers in ~/Pictures/Wallpapers as
// a grid (scripts/wallpaper.py list/set -- the same backend as the
// full-screen picker, SUPER+SHIFT+W, which this can also open) and "Match
// colors", the shell's palette following the wallpaper (wallpaper.py
// colors on|off).
Column {
    id: page
    spacing: Theme.sectionSpacing + 6

    property string section: ""

    readonly property string script: Quickshell.env("HOME") + "/.config/quickshell/scripts/wallpaper.py"
    property var wp: ({ items: [], current: "", follow: true, dir: "" })
    Process {
        id: listProc
        running: true
        command: [page.script, "list"]
        stdout: StdioCollector {
            onStreamFinished: { try { page.wp = JSON.parse(text) } catch (e) {} }
        }
    }
    Process {
        id: actProc
        onExited: listProc.running = true
    }
    function run(args) {
        if (actProc.running) return
        actProc.command = [page.script].concat(args)
        actProc.running = true
    }
    property string setting: ""
    function setWallpaper(path) {
        page.setting = path
        page.wp = Object.assign({}, page.wp, { current: path })
        page.run(["set", path])
    }

    Column {
        width: page.width
        spacing: 6
        SectionLabel { text: "Wallpaper" }
        Flow {
            width: parent.width
            spacing: 10
            readonly property real tileW: (width - 2 * spacing) / 3
            Repeater {
                model: page.wp.items || []
                delegate: Rectangle {
                    id: tile
                    required property var modelData
                    readonly property bool current: tile.modelData.path === page.wp.current
                    width: parent.tileW
                    height: Math.round(width * 9 / 16) + 28
                    radius: Theme.controlRadius
                    color: tile.current ? Theme.settingsTint(Theme.selectedFill)
                        : tileArea.containsMouse ? Theme.settingsTint(Theme.hoverFill) : Theme.settingsFill
                    border.width: tile.current ? 2 : 0
                    border.color: Theme.accent
                    Image {
                        x: 6
                        y: 6
                        width: parent.width - 12
                        height: Math.round(tile.width * 9 / 16) - 6
                        source: "file://" + tile.modelData.thumb
                        fillMode: Image.PreserveAspectCrop
                        asynchronous: true
                        sourceSize.width: 360
                    }
                    Text {
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.bottom: parent.bottom
                        anchors.margins: 8
                        anchors.bottomMargin: 6
                        elide: Text.ElideRight
                        text: tile.modelData.name
                        color: tile.current ? Theme.text : Theme.textMuted
                        font.family: Theme.uiFontFamily
                        font.pixelSize: Theme.fontSize - 2
                        font.bold: tile.current
                    }
                    MouseArea {
                        id: tileArea
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: if (!tile.current) page.setWallpaper(tile.modelData.path)
                    }
                }
            }
        }
        SettingsRow {
            clickable: false
            glyph: "\u{f03d8}"
            title: (page.wp.items || []).length > 0 ? "More wallpapers" : "No wallpapers yet"
            subtitle: "Images in ~/Pictures/Wallpapers show up here"
            SettingsButton {
                label: "Open folder"
                onClicked: Quickshell.execDetached(["sh", "-c", "mkdir -p \"$1\" && exec nautilus --new-window \"$1\"", "sh",
                    page.wp.dir || Quickshell.env("HOME") + "/Pictures/Wallpapers"])
            }
            SettingsButton {
                label: "Full-screen picker"
                onClicked: Quickshell.execDetached(["quickshell", "ipc", "call", "wallpaper", "toggle"])
            }
        }
        SettingsCaption {
            text: "The lock screen uses the same wallpaper. SUPER+SHIFT+W opens the full-screen picker."
        }
    }

    Column {
        width: page.width
        spacing: 6
        SectionLabel { text: "Colors" }
        SettingsCard {
            glyph: "\u{f03d8}"
            active: !!page.wp.follow
            title: "Match colors"
            subtitle: page.wp.follow ? "The accent and tints follow the wallpaper" : "SichOS's own green palette"
            trailing: Switch {
                checked: !!page.wp.follow
                onToggled: {
                    page.wp = Object.assign({}, page.wp, { follow: !page.wp.follow })
                    page.run(["colors", page.wp.follow ? "on" : "off"])
                }
            }
            Row {
                spacing: 6
                opacity: actProc.running ? 0.5 : 1
                Repeater {
                    model: ["accent", "accentHover", "success", "surfaceRaised", "cardBackground", "text"]
                    delegate: Rectangle {
                        required property string modelData
                        width: 24
                        height: 24
                        radius: 12
                        color: Theme[modelData] ?? "transparent"
                        border.width: 1
                        border.color: Qt.rgba(1, 1, 1, 0.15)
                    }
                }
            }
        }
    }
}
