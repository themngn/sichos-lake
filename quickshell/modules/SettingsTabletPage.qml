import QtQuick
import Quickshell

// Settings > Pen Tablet: everything the Control Center's Tablet page has
// (TabletSettings -- Hyprland's input.tablet / cursor options, applied live
// and kept in tablet.json for hypr/input.lua; the button bindings run
// pen-buttons.py), laid out with room: the button actions as inline
// choices instead of a list page.
Column {
    id: page
    spacing: Theme.sectionSpacing + 6

    property string section: ""
    function shows(s) { return page.section === "" || page.section === s }

    Component.onCompleted: TabletSettings.refresh()

    function pct(v) { return Math.round(v * 100) + "%" }
    readonly property var outputOptions: [{ value: "", label: "All" }]
        .concat(TabletSettings.monitors.map(m => ({ value: m.name, label: m.friendly })))

    SettingsRow {
        clickable: false
        glyph: "\u{f04f7}" // nf-md-tablet
        active: TabletSettings.connected
        title: TabletSettings.tabletName || "Pen tablet"
        subtitle: [TabletSettings.connected ? (TabletSettings.bus ? "Connected · " + TabletSettings.bus : "Connected")
                : TabletSettings.tabletName ? "Not connected · settings apply when it is" : "No tablet seen yet",
            TabletSettings.sizeKnown ? Math.round(TabletSettings.tabletWidth) + " × " + Math.round(TabletSettings.tabletHeight) + " mm" : ""]
            .filter(t => t).join(" · ")
    }

    Column {
        width: parent.width
        spacing: 6
        SectionLabel { text: "Display" }
        SettingsCard {
            glyph: "\u{f0379}" // nf-md-monitor
            title: "Draws on"
            subtitle: TabletSettings.output === "" ? "The tablet covers every monitor" : "The tablet covers one monitor"
            SettingsSegmented {
                width: parent.width
                options: page.outputOptions
                current: TabletSettings.output
                onPicked: v => TabletSettings.setOutput(v)
            }
        }
    }

    Column {
        width: parent.width
        spacing: 6
        SectionLabel { text: "Area" }
        SettingsRow {
            glyph: "\u{f0a24}" // nf-md-aspect_ratio
            title: "Keep proportions"
            subtitle: !TabletSettings.sizeKnown ? "Tablet size unknown"
                : TabletSettings.relative ? "Not used in mouse mode"
                : TabletSettings.keepRatio ? "Circles stay round" : "Whole tablet, stretched"
            available: TabletSettings.sizeKnown && !TabletSettings.relative
            active: TabletSettings.keepRatio
            onClicked: TabletSettings.setKeepRatio(!TabletSettings.keepRatio)
            Switch {
                checked: TabletSettings.keepRatio
                onToggled: TabletSettings.setKeepRatio(!TabletSettings.keepRatio)
            }
        }
        // 30%..100% of the tablet, centred: less hand movement
        SettingsSlider {
            title: "Area used"
            subtitle: "Less of the tablet, less hand movement"
            available: TabletSettings.sizeKnown
            glyph: "\u{f0a24}"
            value: (TabletSettings.area - 0.3) / 0.7
            valueText: page.pct(TabletSettings.area)
            onMoved: v => TabletSettings.setArea(0.3 + v * 0.7)
        }
    }

    Column {
        width: parent.width
        spacing: 6
        SectionLabel { text: "Orientation" }
        SettingsCard {
            glyph: "\u{f0467}" // nf-md-rotate_right
            title: "Rotation"
            subtitle: TabletSettings.rotation === 180 ? "Upside down, for the left hand" : "Turn it to match how the tablet lies"
            SettingsSegmented {
                width: parent.width
                options: [{ value: 0, label: "0°" }, { value: 90, label: "90°" },
                    { value: 180, label: "180°" }, { value: 270, label: "270°" }]
                current: TabletSettings.rotation
                onPicked: v => TabletSettings.setRotation(v)
            }
        }
        SettingsRow {
            clickable: false
            glyph: "\u{f03ea}" // nf-md-pen
            title: "Mode"
            subtitle: TabletSettings.relative ? "The pen moves the pointer like a mouse" : "Each spot on the tablet is a spot on the screen"
            SettingsSegmented {
                options: [{ value: false, label: "Pen" }, { value: true, label: "Mouse" }]
                current: TabletSettings.relative
                onPicked: v => TabletSettings.setRelative(v)
            }
        }
    }

    // One choice list per side button, open one at a time
    property string editing: ""
    Column {
        width: parent.width
        spacing: 6
        SectionLabel { text: "Buttons" }
        Repeater {
            model: ["upper", "lower"]
            delegate: Column {
                id: btn
                required property string modelData
                readonly property string current: btn.modelData === "upper" ? TabletSettings.upperButton : TabletSettings.lowerButton
                width: page.width
                spacing: 4
                SettingsRow {
                    glyph: (TabletSettings.actions.find(a => a.id === btn.current) || {}).glyph || "\u{f03ea}"
                    title: btn.modelData === "upper" ? "Upper button" : "Lower button"
                    subtitle: TabletSettings.actionLabel(btn.modelData)
                    active: btn.current !== "default"
                    selected: page.editing === btn.modelData
                    onClicked: page.editing = page.editing === btn.modelData ? "" : btn.modelData
                    // It opens a list underneath, like a dropdown
                    Text {
                        anchors.verticalCenter: parent ? parent.verticalCenter : undefined
                        rightPadding: 4
                        text: "\u{f0140}" // nf-md-chevron_down
                        rotation: page.editing === btn.modelData ? 180 : 0
                        color: Theme.textMuted
                        font.family: Theme.fontFamily
                        font.pixelSize: Theme.fontSize + 2
                    }
                }
                Repeater {
                    model: page.editing === btn.modelData ? TabletSettings.actionsFor(btn.modelData) : []
                    delegate: SettingsRow {
                        required property var modelData
                        x: 24
                        width: page.width - 24
                        compact: true
                        glyph: modelData.glyph
                        title: modelData.id === "default" ? (btn.modelData === "upper" ? "Eraser" : "Middle click") : modelData.label
                        subtitle: modelData.id === "default" ? "What the pen does by itself" : modelData.hint
                        selected: btn.current === modelData.id
                        active: btn.current === modelData.id
                        onClicked: {
                            TabletSettings.setButton(btn.modelData, modelData.id)
                            page.editing = ""
                        }
                    }
                }
            }
        }
    }

    Column {
        width: parent.width
        spacing: 6
        SectionLabel { text: "Pressure" }
        // libinput's pressure range: below the minimum counts as no
        // pressure, at the maximum it's full -- a lower maximum makes a
        // light hand reach full strokes
        SettingsSlider {
            title: "Full pressure at"
            glyph: "\u{f03ea}" // nf-md-pen
            value: (TabletSettings.pressureMax - 0.3) / 0.7
            valueText: page.pct(TabletSettings.pressureMax)
            onMoved: v => TabletSettings.setPressureMax(0.3 + v * 0.7)
        }
        SettingsSlider {
            title: "Ignore light touches below"
            glyph: "\u{f03ea}"
            value: TabletSettings.pressureMin / 0.3
            valueText: page.pct(TabletSettings.pressureMin)
            onMoved: v => TabletSettings.setPressureMin(v * 0.3)
        }
        Row {
            visible: TabletSettings.pressureMin > 0 || TabletSettings.pressureMax < 1
            SettingsButton { label: "Reset pressure"; onClicked: TabletSettings.resetPressure() }
        }
    }

    Column {
        width: parent.width
        spacing: 6
        SectionLabel { text: "Cursor" }
        SettingsRow {
            glyph: "\u{f01c0}" // nf-md-cursor_default
            title: "Hide cursor while drawing"
            subtitle: TabletSettings.hideCursor ? "Pointer hidden near the pen" : "Off"
            active: TabletSettings.hideCursor
            onClicked: TabletSettings.setHideCursor(!TabletSettings.hideCursor)
            Switch {
                checked: TabletSettings.hideCursor
                onToggled: TabletSettings.setHideCursor(!TabletSettings.hideCursor)
            }
        }
    }
}
