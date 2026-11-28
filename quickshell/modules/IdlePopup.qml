import QtQuick
import Quickshell
import Quickshell.Io

// Idle timeout settings popup panel for IdleToggle.qml (and the Control
// Center's Stay Awake page): the Stay Awake switch, then lock, dim and
// screen-off timers stepped with − / + (Never past the longest), written
// to hypridle.conf by themselves. Hover-driven with persistent hover.
MorphContent {
    id: popup
    // Set when the Control Center embeds this as one of its pages: the
    // header's back button returns there.
    property string backPopupId: ""
    // Wider when embedded, to match the Control Center card.
    property real contentWidth: Theme.togglePopupWidth

    property bool active: false

    // HoverHandler rather than a background MouseArea: a MouseArea only reports
    // containsMouse while it's the topmost hover-accepting item, so it goes false
    // the moment the cursor is over a descendant control that sets hoverEnabled
    // itself (the step buttons) — closing the
    // popup mid-interaction. HoverHandler tracks its own item's bounds
    // independently of what's on top.
    readonly property bool popupHovered: popupHoverHandler.hovered

    implicitWidth: column.implicitWidth + 2 * Theme.surfacePadding
    implicitHeight: column.implicitHeight + 2 * Theme.surfacePadding

    // The timers themselves (reading/writing hypridle.conf, restarting
    // hypridle) are IdleSettings', shared with Settings > Power.

    Item {
        id: bg
        anchors.fill: parent

        HoverHandler {
            id: popupHoverHandler
        }

        Column {
            id: column
            anchors.centerIn: parent
            spacing: Theme.sectionSpacing

            PageHeader {
                width: popup.contentWidth
                title: "Stay Awake"
                showBack: popup.backPopupId !== ""
                onBack: ShellState.activePopup = popup.backPopupId
                PinButton {
                    toggleId: "idle"
                    anchors.verticalCenter: parent.verticalCenter
                }
                Switch {
                    checked: popup.active
                    onToggled: ShellState.setIdleActive(!ShellState.idleActive, 0)
                }
            }

            PageRow {
                width: popup.contentWidth
                clickable: false
                glyph: "\u{f0176}"
                active: popup.active
                title: popup.active ? "Staying awake" : "Off"
                subtitle: popup.active ? "No lock, dimming or screen off until switched off"
                    : "The timers below apply when idle"
            }

            Column {
                width: popup.contentWidth
                spacing: 6
                SectionLabel {
                    text: "When idle"
                }
                StepRow {
                    glyph: "\u{f033e}"
                    title: "Lock"
                    never: IdleSettings.lockNever
                    valueText: IdleSettings.minutesText(IdleSettings.lockTotal)
                    steps: IdleSettings.stepsWith(IdleSettings.minuteSteps, IdleSettings.lockTotal)
                    current: IdleSettings.lockTotal
                    onPick: (v) => IdleSettings.setLock(v)
                }
                StepRow {
                    glyph: "\u{f00de}"
                    title: "Dim first"
                    // Lead time before the lock, so nothing without one.
                    available: !IdleSettings.lockNever
                    never: IdleSettings.dimNever
                    valueText: IdleSettings.dimSeconds + " s before"
                    steps: IdleSettings.stepsWith(IdleSettings.secondSteps, IdleSettings.dimSeconds)
                    current: IdleSettings.dimSeconds
                    onPick: (v) => IdleSettings.setDim(v)
                }
                StepRow {
                    glyph: "\u{f0e51}"
                    title: "Screen off"
                    never: IdleSettings.offNever
                    valueText: IdleSettings.minutesText(IdleSettings.offTotal)
                    steps: IdleSettings.stepsWith(IdleSettings.minuteSteps, IdleSettings.offTotal)
                    current: IdleSettings.offTotal
                    onPick: (v) => IdleSettings.setOff(v)
                }
            }
        }
    }

    // A timer as a page row: its value under the title, − / + walking the
    // steps, "Never" past the last one (− from Never comes back to it).
    component StepRow: PageRow {
        id: sr
        property bool never: false
        property string valueText: ""
        property var steps: []
        property int current: 0
        signal pick(int value) // -1 = never
        readonly property int index: sr.steps.indexOf(sr.current)
        clickable: false
        active: !sr.never && sr.available
        subtitle: sr.never ? "Never" : sr.valueText
        StepButton {
            glyph: "\u{f0374}" // nf-md-minus
            enabled: sr.never || sr.index > 0
            onClicked: sr.pick(sr.never ? sr.steps[sr.steps.length - 1] : sr.steps[sr.index - 1])
        }
        StepButton {
            glyph: "\u{f0415}" // nf-md-plus
            enabled: !sr.never
            onClicked: sr.pick(sr.index >= sr.steps.length - 1 ? -1 : sr.steps[sr.index + 1])
        }
    }
}
