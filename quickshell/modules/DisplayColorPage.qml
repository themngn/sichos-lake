import QtQuick
import Quickshell

// Color page of the Control Center (QuickSettings.qml, popupId
// "qs-display-color"; the Display page's Color row opens it for the monitor
// picked there): the monitor's own color preset, contrast and white balance
// over DDC/CI (MonitorColor). The gains only work in the monitor's custom
// ("User") preset, so moving one switches to it; the other presets keep
// their sliders dimmed. Settings apply as they change and stay in the
// monitor.
MorphContent {
    id: page
    property real contentWidth: 360
    signal back()

    implicitWidth: page.contentWidth + 2 * Theme.surfacePadding
    implicitHeight: column.implicitHeight + 2 * Theme.surfacePadding

    onShownChanged: if (page.shown) MonitorColor.refresh()

    readonly property var st: MonitorColor.state
    function pct(pair) { return pair ? Math.round(MonitorColor.frac(pair) * 100) + "" : "–" }

    Column {
        id: column
        anchors.centerIn: parent
        width: page.contentWidth
        spacing: Theme.sectionSpacing

        PageHeader {
            title: "Color"
            onBack: page.back()
        }

        PageRow {
            clickable: false
            glyph: "\u{f0e51}" // nf-md-monitor
            active: !!page.st
            title: MonitorColor.title || MonitorColor.output
            subtitle: MonitorColor.loading ? "Reading the monitor…"
                : !page.st ? "Not answering over DDC/CI"
                : MonitorColor.output + " · " + (MonitorColor.custom ? "Custom white balance"
                    : ((page.st.presets.find(p => p.value === page.st.preset) || {}).label || "Preset") + " preset")
        }

        Column {
            width: parent.width
            spacing: 6
            SectionLabel { text: "Preset" }
            Segmented {
                width: parent.width
                opacity: page.st && page.st.presets.length ? 1 : 0.45
                enabled: !!page.st && page.st.presets.length > 0
                // Placeholders keep the row's height while it reads.
                options: page.st && page.st.presets.length
                    ? page.st.presets.map(p => ({ value: p.value, label: MonitorColor.presetLabel(p) }))
                    : [{ value: -1, label: "sRGB" }, { value: -2, label: "Custom" }]
                current: page.st ? page.st.preset : -1
                onPicked: (v) => MonitorColor.setPreset(v)
            }
        }

        Column {
            width: parent.width
            spacing: 6
            SectionLabel { text: "Contrast" }
            SliderRow {
                width: parent.width
                opacity: page.st && page.st.contrast ? 1 : 0.45
                enabled: !!page.st && !!page.st.contrast
                glyph: "\uf042" // nf-fa-adjust (half-filled circle)
                hasMore: false
                value: MonitorColor.frac(page.st ? page.st.contrast : null)
                valueText: page.pct(page.st ? page.st.contrast : null)
                onMoved: (v) => MonitorColor.setContrast(v)
            }
        }

        Column {
            width: parent.width
            spacing: 6
            SectionLabel {
                text: MonitorColor.custom || !page.st || page.st.user === null
                    ? "White balance" : "White balance · moves to Custom"
            }
            Repeater {
                model: [{ key: "red", glyph: "R" }, { key: "green", glyph: "G" }, { key: "blue", glyph: "B" }]
                SliderRow {
                    required property var modelData
                    readonly property var pair: page.st ? page.st[modelData.key] : null
                    width: parent.width
                    opacity: !MonitorColor.hasGains ? 0.45 : MonitorColor.custom ? 1 : 0.7
                    enabled: MonitorColor.hasGains
                    glyph: modelData.glyph
                    hasMore: false
                    value: MonitorColor.frac(pair)
                    valueText: page.pct(pair)
                    onMoved: (v) => MonitorColor.setGain(modelData.key, v)
                }
            }
        }

        Text {
            width: parent.width
            wrapMode: Text.WordWrap
            text: "Saved in the monitor, the same settings as its own menu."
            color: Theme.textDim
            font.family: Theme.uiFontFamily
            font.pixelSize: Theme.fontSize - 3
        }
    }
}
