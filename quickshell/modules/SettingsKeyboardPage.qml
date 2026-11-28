import QtQuick
import Quickshell

// Settings > Keyboard: layouts (order = SUPER+SPACE's cycle), Caps Lock
// and Compose options, key repeat, Num Lock, the keyboard backlight -- all
// KeyboardSettings (keyboard.json, read by hypr/input.lua). Changing the
// layouts or options reloads the keymap, which goes back to the first
// layout.
Column {
    id: page
    spacing: Theme.sectionSpacing + 6

    property string section: ""

    Component.onCompleted: {
        KeyboardSettings.loadCatalog()
        KeyboardSettings.refreshBacklight()
    }

    property bool adding: false
    property string query: ""
    readonly property var matches: {
        const q = page.query.trim().toLowerCase()
        return KeyboardSettings.catalog.filter(l => !KeyboardSettings.layouts.includes(l.code)
            && (q === "" || l.name.toLowerCase().indexOf(q) >= 0 || l.code === q)).slice(0, 8)
    }

    // ── Layouts ──
    Column {
        width: parent.width
        spacing: 6
        SectionLabel { text: "Layouts" }
        Repeater {
            model: KeyboardSettings.layouts
            delegate: SettingsRow {
                required property string modelData
                required property int index
                compact: true
                clickable: false
                active: index === 0
                glyph: "\u{f030c}"
                title: KeyboardSettings.layoutName(modelData)
                subtitle: modelData + (index === 0 ? " · first" : "")
                StepButton {
                    glyph: "\u{f0143}" // nf-md-chevron_up
                    enabled: index > 0
                    onClicked: KeyboardSettings.moveLayout(modelData, -1)
                }
                StepButton {
                    glyph: "\u{f0140}" // nf-md-chevron_down
                    enabled: index < KeyboardSettings.layouts.length - 1
                    onClicked: KeyboardSettings.moveLayout(modelData, 1)
                }
                SettingsButton {
                    visible: KeyboardSettings.layouts.length > 1
                    label: "Remove"
                    onClicked: KeyboardSettings.removeLayout(modelData)
                }
            }
        }
        SettingsRow {
            visible: !page.adding
            compact: true
            glyph: "\u{f0415}"
            title: "Add a layout"
            onClicked: { page.adding = true; page.query = ""; Qt.callLater(() => search.focusField()) }
        }
        SettingsField {
            id: search
            visible: page.adding
            glyph: "\u{f0349}" // nf-md-magnify
            placeholder: "Search layouts (Ukrainian, German, de …)"
            onTextChanged: page.query = text
            onEscaped: page.adding = false
            onAccepted: if (page.matches.length > 0) { KeyboardSettings.addLayout(page.matches[0].code); page.adding = false }
            SettingsButton { label: "Cancel"; onClicked: page.adding = false }
        }
        Repeater {
            model: page.adding ? page.matches : []
            delegate: SettingsRow {
                required property var modelData
                x: 24
                width: page.width - 24
                compact: true
                glyph: "\u{f030c}"
                title: modelData.name
                subtitle: modelData.code
                onClicked: { KeyboardSettings.addLayout(modelData.code); page.adding = false }
            }
        }
        SettingsCaption {
            text: "SUPER+SPACE switches to the next layout; so does clicking the language in the bar."
        }
    }

    // ── Special keys ──
    Column {
        width: parent.width
        spacing: 6
        SectionLabel { text: "Special keys" }
        SettingsChoiceRow {
            glyph: "\u{f0632}" // nf-md-apple_keyboard_caps
            title: "Caps Lock key"
            subtitle: "What pressing it does"
            options: [{ value: "", label: "Caps Lock" }, { value: "caps:escape", label: "Escape" },
                { value: "ctrl:nocaps", label: "Ctrl" }, { value: "caps:backspace", label: "Backspace" },
                { value: "caps:none", label: "Nothing" }]
            current: KeyboardSettings.caps
            onPicked: v => KeyboardSettings.set("caps", v)
        }
        SettingsChoiceRow {
            glyph: "\u{f030c}" // nf-md-keyboard
            title: "Compose key"
            subtitle: KeyboardSettings.compose !== "" ? "Press it, then two keys: ' e → é, o / → ø, - - - → —"
                : "Types accented letters and symbols"
            options: [{ value: "", label: "None" }, { value: "compose:ralt", label: "Right Alt" },
                { value: "compose:rctrl", label: "Right Ctrl" }, { value: "compose:menu", label: "Menu key" }]
            current: KeyboardSettings.compose
            onPicked: v => KeyboardSettings.set("compose", v)
        }
        SettingsRow {
            clickable: false
            glyph: "\u{f03a0}" // nf-md-numeric
            active: KeyboardSettings.numlock
            title: "Num Lock on at login"
            subtitle: "Takes effect the next time you log in"
            Switch {
                checked: KeyboardSettings.numlock
                onToggled: KeyboardSettings.set("numlock", !KeyboardSettings.numlock)
            }
        }
    }

    // ── Repeat ──
    Column {
        width: parent.width
        spacing: 6
        SectionLabel { text: "Key repeat" }
        // 200..1000 ms
        SettingsSlider {
            title: "Delay before repeating"
            glyph: "\u{f0150}"
            value: (KeyboardSettings.repeatDelay - 200) / 800
            valueText: KeyboardSettings.repeatDelay + " ms"
            onMoved: v => KeyboardSettings.set("repeatDelay", Math.round((200 + v * 800) / 50) * 50)
        }
        // 10..60 per second
        SettingsSlider {
            title: "Repeat speed"
            glyph: "\u{f04c5}"
            value: (KeyboardSettings.repeatRate - 10) / 50
            valueText: KeyboardSettings.repeatRate + " / s"
            onMoved: v => KeyboardSettings.set("repeatRate", Math.round(10 + v * 50))
        }
        SettingsField {
            glyph: "\u{f030c}" // nf-md-keyboard
            placeholder: "Hold a key here to try it"
        }
    }

    // ── Backlight ──
    Column {
        visible: KeyboardSettings.backlightDevice !== ""
        width: parent.width
        spacing: 6
        SectionLabel { text: "Backlight" }
        SettingsRow {
            clickable: false
            glyph: "\u{f0336}" // nf-md-lightbulb_outline
            active: KeyboardSettings.backlight > 0
            title: "Keyboard backlight"
            subtitle: KeyboardSettings.backlight === 0 ? "Off" : "On"
            SettingsSegmented {
                options: {
                    const o = []
                    for (let i = 0; i <= KeyboardSettings.backlightMax; i++)
                        o.push({ value: i, label: i === 0 ? "Off" : i === KeyboardSettings.backlightMax ? "Full" : String(i) })
                    return o
                }
                current: KeyboardSettings.backlight
                onPicked: v => KeyboardSettings.setBacklight(v)
            }
        }
    }
}
