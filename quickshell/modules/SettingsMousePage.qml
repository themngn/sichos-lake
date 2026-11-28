import QtQuick
import Quickshell

// Settings > Mouse & Touchpad: Pointer (speed, acceleration, left-handed,
// wheel speed, focus follows mouse), Touchpad (natural scroll, tap to
// click, disable while typing, click method, scroll speed) and Gestures
// (the workspace swipe). Everything is MouseSettings -- Hyprland options,
// applied live and kept in pointer.json for hypr/input.lua.
Column {
    id: page
    spacing: Theme.sectionSpacing + 6

    // Which subpage (SettingsState's children) is showing; "" = all of it
    property string section: ""
    function shows(s) { return page.section === "" || page.section === s }

    Component.onCompleted: MouseSettings.refreshDevices()

    // ── Pointer ──
    Column {
        visible: page.shows("mouse-pointer")
        width: parent.width
        spacing: 6
        SectionLabel { text: "Pointer" }
        SettingsSlider {
            title: "Speed"
            // -1..1 on a 0..1 slider; the middle is libinput's own speed
            value: (MouseSettings.sensitivity + 1) / 2
            valueText: MouseSettings.sensitivity === 0 ? "Default"
                : (MouseSettings.sensitivity > 0 ? "+" : "") + Math.round(MouseSettings.sensitivity * 100) + "%"
            glyph: "\u{f037d}" // nf-md-mouse
            onMoved: v => {
                let s = v * 2 - 1
                if (Math.abs(s) < 0.04) s = 0 // snap to the middle
                MouseSettings.set("sensitivity", Math.round(s * 100) / 100)
            }
        }
        SettingsRow {
            clickable: false
            glyph: "\u{f04c5}" // nf-md-speedometer
            title: "Acceleration"
            subtitle: MouseSettings.accelProfile === "flat"
                ? "Off: the pointer moves the same distance however fast you go"
                : "On: faster movements carry the pointer further"
            SettingsSegmented {
                options: [{ value: "adaptive", label: "On" }, { value: "flat", label: "Off" }]
                current: MouseSettings.accelProfile
                onPicked: v => MouseSettings.set("accelProfile", v)
            }
        }
        SettingsSlider {
            title: "Wheel scroll speed"
            // 0.25x..3x on a 0..1 slider, 1x at 0.27
            value: (MouseSettings.scrollFactor - 0.25) / 2.75
            valueText: MouseSettings.scrollFactor.toFixed(2).replace(/0$/, "") + "×"
            glyph: "\u{f0e79}" // nf-md-arrow_up_down
            onMoved: v => {
                let f = 0.25 + v * 2.75
                if (Math.abs(f - 1) < 0.08) f = 1
                MouseSettings.set("scrollFactor", Math.round(f * 20) / 20)
            }
        }
        SettingsRow {
            clickable: false
            active: MouseSettings.leftHanded
            glyph: "\u{f0e47}" // nf-md-hand
            title: "Left-handed"
            subtitle: "Swap the left and right buttons"
            Switch {
                checked: MouseSettings.leftHanded
                onToggled: MouseSettings.set("leftHanded", !MouseSettings.leftHanded)
            }
        }
        SettingsRow {
            clickable: false
            glyph: "\u{f0cfd}" // nf-md-cursor_default_click
            title: "Focus windows"
            subtitle: MouseSettings.followMouse === 1 ? "The window under the pointer gets the keyboard"
                : "Click a window to type into it"
            SettingsSegmented {
                options: [{ value: 1, label: "On hover" }, { value: 0, label: "On click" }]
                current: MouseSettings.followMouse
                onPicked: v => MouseSettings.set("followMouse", v)
            }
        }
    }

    // ── Touchpad ──
    Column {
        visible: page.shows("mouse-touchpad")
        width: parent.width
        spacing: 6
        SectionLabel { text: "Touchpad" }
        SettingsCaption {
            visible: !MouseSettings.hasTouchpad
            text: "No touchpad found. These settings apply when one is connected."
        }
        ToggleRow {
            key: "naturalScroll"
            glyph: "\u{f04e2}" // nf-md-swap_vertical
            title: "Natural scrolling"
            subtitle: "Content moves with your fingers, like on a phone"
        }
        ToggleRow {
            key: "tapToClick"
            glyph: "\u{f0742}" // nf-md-gesture_tap
            title: "Tap to click"
            subtitle: "Tap with one finger to click, two to right-click"
        }
        ToggleRow {
            key: "disableWhileTyping"
            glyph: "\u{f030c}" // nf-md-keyboard
            title: "Disable while typing"
            subtitle: "Ignore the touchpad for a moment after a key press"
        }
        SettingsRow {
            clickable: false
            glyph: "\u{f0cfd}" // nf-md-cursor_default_click
            title: "Right-click"
            subtitle: MouseSettings.clickfinger ? "Press the touchpad with two fingers"
                : "Press the touchpad's bottom-right corner"
            SettingsSegmented {
                options: [{ value: false, label: "Corner" }, { value: true, label: "Two fingers" }]
                current: MouseSettings.clickfinger
                onPicked: v => MouseSettings.set("clickfinger", v)
            }
        }
        ToggleRow {
            key: "middleEmulation"
            glyph: "\u{f037d}" // nf-md-mouse
            title: "Middle-click emulation"
            subtitle: "Press left and right together for a middle click"
        }
        SettingsSlider {
            title: "Scroll speed"
            value: (MouseSettings.touchpadScroll - 0.25) / 2.75
            valueText: MouseSettings.touchpadScroll.toFixed(2).replace(/0$/, "") + "×"
            glyph: "\u{f0e79}"
            onMoved: v => {
                let f = 0.25 + v * 2.75
                if (Math.abs(f - 1) < 0.08) f = 1
                MouseSettings.set("touchpadScroll", Math.round(f * 20) / 20)
            }
        }
    }

    // ── Gestures ──
    Column {
        visible: page.shows("mouse-gestures")
        width: parent.width
        spacing: 6
        SectionLabel { text: "Gestures" }
        ToggleRow {
            key: "swipe"
            glyph: "\u{f0743}" // nf-md-gesture_swipe
            title: "Swipe between workspaces"
            subtitle: "Swipe sideways with " + MouseSettings.swipeFingers + " fingers"
        }
        SettingsRow {
            visible: MouseSettings.swipe
            clickable: false
            glyph: "\u{f0743}"
            title: "Fingers"
            SettingsSegmented {
                options: [{ value: 3, label: "3" }, { value: 4, label: "4" }]
                current: MouseSettings.swipeFingers
                onPicked: v => MouseSettings.set("swipeFingers", v)
            }
        }
        ToggleRow {
            visible: MouseSettings.swipe
            key: "swipeInvert"
            glyph: "\u{f04e1}" // nf-md-swap_horizontal
            title: "Natural direction"
            subtitle: MouseSettings.swipeInvert ? "Swipe left to go to the next workspace"
                : "Swipe right to go to the next workspace"
        }
        SettingsCaption {
            text: "Turning the swipe on or off, or changing fingers, reloads the Hyprland config."
        }
    }

    // A switch row bound to one MouseSettings key
    component ToggleRow: SettingsRow {
        id: tr
        property string key
        clickable: false
        active: !!MouseSettings[tr.key]
        Switch {
            checked: !!MouseSettings[tr.key]
            onToggled: MouseSettings.set(tr.key, !MouseSettings[tr.key])
        }
    }
}
