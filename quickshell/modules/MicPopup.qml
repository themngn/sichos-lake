import QtQuick
import Quickshell
import Quickshell.Services.Pipewire

// Microphone popup for MicMuteToggle.qml: Live/Muted switch, input volume,
// and the list of input devices to pick the default from. Same
// MorphContent shape as GameFocusPopup.qml. Everything here
// acts on PipeWire directly (the default source's own mute/volume, and
// Pipewire.preferredDefaultAudioSource for switching), the same objects the
// XF86AudioMicMute key and wpctl go through, so they all stay in agreement.
MorphContent {
    id: popup

    property var source: Pipewire.defaultAudioSource


    readonly property bool popupHovered: popupHoverHandler.hovered
    readonly property bool hasAudio: popup.source !== null && popup.source.audio !== null
    readonly property bool muted: popup.hasAudio && popup.source.audio.muted
    readonly property real volume: popup.hasAudio ? popup.source.audio.volume : 0
    // Hardware/virtual inputs only: no sinks, no app capture streams, no
    // video nodes (cameras have no audio interface).
    readonly property var inputs: Pipewire.nodes.values.filter(n => n.audio && !n.isSink && !n.isStream)

    implicitWidth: column.implicitWidth + 2 * Theme.surfacePadding
    implicitHeight: column.implicitHeight + 2 * Theme.surfacePadding

    function setVolume(v) {
        if (popup.hasAudio) popup.source.audio.volume = Math.max(0, Math.min(1, v))
    }

    function nodeLabel(n) {
        return n.description || n.nickname || n.name
    }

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
                width: Theme.togglePopupWidth
                title: "Microphone"
                showBack: false
                PinButton {
                    toggleId: "mic"
                    anchors.verticalCenter: parent.verticalCenter
                }
            }

            Text {
                visible: !popup.hasAudio
                text: "No microphone"
                color: Theme.textDim
                font.family: Theme.uiFontFamily
                font.pixelSize: Theme.fontSize - 1
            }

            Segmented {
                visible: popup.hasAudio
                width: Theme.togglePopupWidth
                options: [{ value: false, label: "Live" }, { value: true, label: "Muted" }]
                current: popup.muted
                onPicked: v => { if (popup.hasAudio) popup.source.audio.muted = v }
            }

            Column {
                visible: popup.hasAudio
                width: Theme.togglePopupWidth
                spacing: 2

                SectionLabel { text: "Input volume" }
                SliderRow {
                    width: parent.width
                    hasMore: false
                    glyph: popup.muted ? "\u{f036d}" : "\u{f036c}"
                    dim: popup.muted
                    value: popup.volume
                    onGlyphClicked: if (popup.hasAudio) popup.source.audio.muted = !popup.muted
                    onMoved: v => popup.setVolume(v)
                }
            }

            Column {
                visible: popup.inputs.length > 0
                width: Theme.togglePopupWidth
                spacing: 6

                SectionLabel { text: "Input device" }
                Repeater {
                    model: popup.inputs
                    delegate: PageRow {
                        id: deviceRow
                        required property var modelData
                        readonly property bool current: popup.source !== null && popup.source.id === modelData.id
                        compact: true
                        glyph: "\u{f036c}"
                        title: popup.nodeLabel(deviceRow.modelData)
                        active: deviceRow.current
                        selected: deviceRow.current
                        onClicked: if (!deviceRow.current) Pipewire.preferredDefaultAudioSource = deviceRow.modelData
                    }
                }
            }
        }
    }
}
