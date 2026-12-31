import QtQuick
import Quickshell

// Settings > Bar: the right side's widgets -- on/off and order
// (BarSettings, what the launcher's Bar Widgets folder edits) -- the
// toggle row's pins (which switches stay showing beside the clock while
// on), and Custom Widgets (CustomWidgets: user widgets under
// ~/.config/quickshell/custom/, installed from a folder or a git URL by
// custom-widget.py).
Column {
    id: page
    spacing: Theme.sectionSpacing + 6

    property string section: ""
    function shows(s) { return page.section === "" || page.section === s }

    Component.onCompleted: CustomWidgets.refresh()

    readonly property var widgetGlyphs: ({
        "ai-model-usage": "\u{f06a9}", memory: "\u{efc5}", "system-update": "\u{f06b0}", tray: "\u{f0a5f}", language: "\u{f030c}",
        bluetooth: "\u{f00af}", network: "\u{f05a9}", volume: "\u{f057e}", backlight: "\u{f00df}",
        display: "\u{f0379}", phone: "\u{f011c}", powerprofile: "\u{f0079}", battery: "\u{f0079}",
        privacy: "\u{f036c}"
    })

    // ── Widgets & order ──
    Column {
        visible: page.shows("bar-widgets")
        width: parent.width
        spacing: 6
        SectionLabel { text: "Right side, left to right" }
        Repeater {
            model: BarSettings.orderedIds()
            delegate: SettingsRow {
                required property string modelData
                required property int index
                readonly property var info: BarSettings.widgets.find(w => w.id === modelData) || { name: modelData }
                compact: true
                clickable: false
                active: BarSettings.isEnabled(modelData)
                glyph: page.widgetGlyphs[modelData] || "\u{f1001}"
                title: info.name
                subtitle: BarSettings.isEnabled(modelData) ? "Shown" : "Hidden"
                StepButton {
                    glyph: "\u{f0143}"
                    enabled: index > 0
                    onClicked: BarSettings.moveUp(modelData)
                }
                StepButton {
                    glyph: "\u{f0140}"
                    enabled: index < BarSettings.widgets.length - 1
                    onClicked: BarSettings.moveDown(modelData)
                }
                Switch {
                    checked: BarSettings.isEnabled(modelData)
                    onToggled: BarSettings.toggle(modelData)
                }
            }
        }
        SettingsCaption {
            text: "AI Model Usage and System Update only appear when there's something to show. Most of the others are also in the Control Center (SUPER+N), which is why they start hidden."
        }
    }
    Column {
        visible: page.shows("bar-widgets")
        width: parent.width
        spacing: 6
        SectionLabel { text: "Beside the clock" }
        Repeater {
            model: [
                { id: "idle", name: "Stay Awake", glyph: "\u{f0176}" },
                { id: "mic", name: "Microphone muted", glyph: "\u{f036d}" },
                { id: "notifmute", name: "Do Not Disturb", glyph: "\u{f009b}" }
            ]
            delegate: SettingsRow {
                required property var modelData
                compact: true
                clickable: false
                active: BarSettings.isPinned(modelData.id)
                glyph: modelData.glyph
                title: modelData.name
                subtitle: BarSettings.isPinned(modelData.id) ? "Stays showing while on" : "Only on hover"
                Switch {
                    checked: BarSettings.isPinned(modelData.id)
                    onToggled: BarSettings.togglePin(modelData.id)
                }
            }
        }
        SettingsCaption {
            text: "These switches sit left of the clock and fold away; hover there to see them all."
        }
    }

    // ── Custom widgets ──
    Column {
        visible: page.shows("bar-custom")
        width: parent.width
        spacing: 6
        SectionLabel { text: "Installed" }
        SettingsCaption {
            visible: CustomWidgets.widgets.length === 0
            text: "No custom widgets yet."
        }
        Repeater {
            model: CustomWidgets.orderedIds()
            delegate: SettingsRow {
                required property string modelData
                required property int index
                readonly property var info: CustomWidgets.widgets.find(w => w.id === modelData) || { label: modelData }
                compact: true
                clickable: false
                active: CustomWidgets.isEnabled(modelData)
                glyph: "\u{f0431}"
                title: info.label || modelData
                subtitle: modelData
                StepButton {
                    glyph: "\u{f0143}"
                    enabled: index > 0
                    onClicked: CustomWidgets.moveUp(modelData)
                }
                StepButton {
                    glyph: "\u{f0140}"
                    enabled: index < CustomWidgets.widgets.length - 1
                    onClicked: CustomWidgets.moveDown(modelData)
                }
                Switch {
                    checked: CustomWidgets.isEnabled(modelData)
                    onToggled: CustomWidgets.toggle(modelData)
                }
                SettingsButton {
                    label: "Remove"
                    enabled: !CustomWidgets.busy
                    onClicked: CustomWidgets.remove(modelData)
                }
            }
        }
    }
    Column {
        visible: page.shows("bar-custom")
        width: parent.width
        spacing: 6
        SectionLabel { text: "Add" }
        SettingsField {
            id: source
            glyph: "\u{f0431}"
            placeholder: "A folder (~/Work/my-widget) or a git URL"
            onAccepted: addBtn.clicked()
            SettingsButton {
                id: addBtn
                accent: true
                label: CustomWidgets.busy ? "Installing…" : "Install"
                onClicked: {
                    const s = source.text.trim().replace(/^~/, Quickshell.env("HOME"))
                    if (s === "" || CustomWidgets.busy) return
                    CustomWidgets.install(s, "")
                    source.text = ""
                }
            }
        }
        SettingsCaption {
            text: CustomWidgets.lastError !== "" ? CustomWidgets.lastError
            : "A widget is a folder with a main.qml. A folder is linked, not copied; a git URL is cloned. Changing an installed widget's files needs a quickshell restart."
            color: CustomWidgets.lastError !== "" ? Theme.critical : Theme.textMuted
        }
    }
}
