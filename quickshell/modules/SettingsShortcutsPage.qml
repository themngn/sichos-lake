import QtQuick
import Quickshell
import Quickshell.Io

// Settings > Shortcuts: a searchable cheat sheet of SichOS's keybindings.
// Hand-written from hypr/keybindings.lua and workspaces.lua (whose binds
// are code, with developer comments, not something to show as-is) -- a
// bind added there belongs here too. SUPER reads as whatever the deployed
// keybindings.lua's mainMod is (install.sh --alt makes it ALT).
Column {
    id: page
    spacing: Theme.sectionSpacing + 6

    property string section: ""

    FileView {
        id: binds
        path: Quickshell.env("HOME") + "/.config/hypr/keybindings.lua"
        printErrors: false
    }
    readonly property string mod: (/local mainMod = "(\w+)"/.exec(binds.text()) || [, "SUPER"])[1]
    function k(s) { return s.replace(/SUPER/g, page.mod) }

    readonly property var groups: [
        { name: "Apps", items: [
            ["SUPER+Q", "Launcher: search everything"], ["SUPER+SHIFT+Q", "Launcher: apps"],
            ["SUPER+Return", "Terminal"], ["SUPER+SHIFT+Return", "Web browser"], ["SUPER+E", "Files"],
            ["SUPER+I", "Settings"], ["SUPER+N", "Control Center and notifications"],
            ["SUPER+SHIFT+V", "Clipboard history"], ["SUPER+.", "Emoji"], ["SUPER+SHIFT+W", "Wallpapers"],
            ["SUPER+C", "Pick a colour from the screen (copies it)"], ["SUPER+B", "Resource monitor (btop)"],
            ["SUPER+X", "Phone mirror: open, hide, show"], ["SUPER+SHIFT+X", "Phone mirror: disconnect"] ] },
        { name: "Windows", items: [
            ["SUPER+W", "Close the window"], ["SUPER+F", "Fullscreen"], ["SUPER+V", "Float / tile"],
            ["SUPER+arrows", "Focus the window in that direction"], ["SUPER+SHIFT+arrows", "Swap with the window there"],
            ["SUPER+J", "Switch the split direction"], ["SUPER+SHIFT+P", "Pseudo-tile"],
            ["SUPER+left drag", "Move a window"], ["SUPER+right drag", "Resize a window"] ] },
        { name: "Workspaces", items: [
            ["SUPER+1…0", "Go to a workspace"], ["SUPER+SHIFT+1…0", "Move the window there"],
            ["SUPER+SHIFT+ALT+1…0", "Move the window there, stay here"],
            ["SUPER+TAB / SUPER+SHIFT+TAB", "Next / previous workspace"], ["SUPER+CTRL+TAB", "The last workspace"],
            ["SUPER+scroll", "Step through workspaces"],
            ["SUPER+A / S / D", "Show or hide a scratchpad"], ["SUPER+SHIFT+A / S / D", "Move the window to a scratchpad"],
            ["SUPER+CTRL+arrows", "Move the window to the monitor there"],
            ["SUPER+SHIFT+ALT+arrows", "Move the workspace to another monitor"],
            ["CTRL+ALT+TAB", "Focus the next monitor"] ] },
        { name: "System", items: [
            ["SUPER+L", "Lock the screen"], ["SUPER+SPACE", "Next keyboard layout"],
            ["SUPER+P", "Multiple displays: extend, mirror, one only"], ["SUPER+SHIFT+H", "HDR on / off"],
            ["SUPER+SHIFT+B", "Bar on this monitor only / everywhere"], ["CTRL+SUPER+I", "Keep awake on / off"],
            ["SUPER+CTRL+SHIFT+R", "Restart the shell"], ["Power key", "Power menu"],
            ["Print", "Screenshot: region or window"], ["SHIFT+Print", "Screenshot a window"],
            ["CTRL+Print", "Screenshot to the clipboard"], ["SUPER+SHIFT+T", "Text grab: copy the text in an area"],
            ["SUPER+R", "Screen Recording: record the screen under the pointer / stop"],
            ["SUPER+SHIFT+R", "Screen Recording: the bar with settings, then Record / stop"],
            ["SUPER+H (hold)", "Dictation: speak, let go to type it (or tap to start, tap to stop)"] ] },
        { name: "Media", items: [
            ["SUPER+Z", "Play / pause"], ["SUPER+SHIFT+M", "Music Search: identify the song that's playing"], ["Media keys", "Volume, mute, microphone, brightness, track"] ] },
        { name: "In Settings", items: [
            ["↑ / ↓", "Move through pages"], ["→ / Enter", "Open a section"], ["←", "Close it"],
            ["CTRL+1…9", "Jump to a group"], ["/ or typing", "Search"], ["CTRL+W", "Close Settings"] ] }
    ]

    property string query: ""
    function matches(it) {
        const q = page.query.trim().toLowerCase()
        return q === "" || it[1].toLowerCase().indexOf(q) >= 0 || page.k(it[0]).toLowerCase().indexOf(q) >= 0
    }

    SettingsField {
        id: filter
        width: page.width
        glyph: "\u{f0349}" // nf-md-magnify
        placeholder: "Filter shortcuts (screenshot, workspace, SHIFT …)"
        onTextChanged: page.query = text
        onEscaped: text = ""
    }

    Repeater {
        model: page.groups
        delegate: Column {
            id: grp
            required property var modelData
            readonly property var shown: grp.modelData.items.filter(it => page.matches(it))
            visible: grp.shown.length > 0
            width: page.width
            spacing: 6
            SectionLabel { text: grp.modelData.name }
            Repeater {
                model: grp.shown
                delegate: Rectangle {
                    required property var modelData
                    width: page.width
                    height: 36
                    radius: Theme.controlRadius
                    color: Theme.settingsFill
                    Text {
                        anchors.left: parent.left
                        anchors.leftMargin: 14
                        anchors.right: keyBox.left
                        anchors.rightMargin: 10
                        anchors.verticalCenter: parent.verticalCenter
                        elide: Text.ElideRight
                        text: modelData[1]
                        color: Theme.text
                        font.family: Theme.uiFontFamily
                        font.pixelSize: Theme.fontSize - 1
                    }
                    Rectangle {
                        id: keyBox
                        anchors.right: parent.right
                        anchors.rightMargin: 8
                        anchors.verticalCenter: parent.verticalCenter
                        width: keyText.implicitWidth + 16
                        height: 24
                        radius: 6
                        color: Qt.rgba(1, 1, 1, 0.08)
                        Text {
                            id: keyText
                            anchors.centerIn: parent
                            text: page.k(modelData[0])
                            color: Theme.text
                            font.family: Theme.uiFontFamily
                            font.pixelSize: Theme.fontSize - 2
                            font.bold: true
                        }
                    }
                }
            }
        }
    }
}
