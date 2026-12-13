import QtQuick
import Quickshell
import Quickshell.Services.Pipewire

// Settings > Sound: output and input volume (up to 150%, like the Control
// Center's Sound page), the device to use for each, and a fader per app
// that's playing or recording. All of it is AudioInfo's (the same lists the
// Control Center shows); `active` makes it track every node while the page
// is up -- node properties and stream links read empty otherwise.
Column {
    id: page
    spacing: Theme.sectionSpacing + 6

    Binding { target: AudioInfo; property: "active"; value: true }

    // Which subpage (SettingsState's children) is showing; "" = all of it
    property string section: ""
    function shows(s) { return page.section === "" || page.section === s }

    readonly property var sink: AudioInfo.sink
    readonly property var source: AudioInfo.source
    function nodeName(n) { return n ? (n.description || n.nickname || n.name || "") : "" }
    function pct(v) { return Math.round(v * 100) + "%" }
    function outGlyph(a) {
        if (!a || a.muted || a.volume < 0.01) return "\u{f075f}" // nf-md-volume_off
        return a.volume < 0.34 ? "\u{f057f}" : a.volume < 0.67 ? "\u{f0580}" : "\u{f057e}" // volume low/medium/high
    }
    function deviceGlyph(n, input) {
        const p = n.properties || {}
        if (p["device.api"] === "bluez5" || (n.name || "").startsWith("bluez")) return "\u{f02cb}" // headphones
        if (/hdmi|displayport/i.test(n.name || "")) return "\u{f0379}" // monitor
        if (p["device.bus"] === "usb") return input ? "\u{f036c}" : "\u{f02cb}" // mic / headphones
        return input ? "\u{f036c}" : "\u{f04c3}" // mic / speaker
    }

    Column {
        visible: page.shows("sound-devices")
        width: parent.width
        spacing: 6
        SectionLabel { text: "Output" }
        SettingsSlider {
            title: "Volume"
            subtitle: page.sink?.audio?.muted ? "Muted · click the icon to unmute" : page.nodeName(page.sink)
            glyph: page.outGlyph(page.sink?.audio)
            glyphClickable: true
            maxValue: 1.5
            dim: !!page.sink?.audio?.muted
            value: page.sink?.audio?.volume ?? 0
            valueText: page.pct(page.sink?.audio?.volume ?? 0)
            onGlyphClicked: if (page.sink?.audio) page.sink.audio.muted = !page.sink.audio.muted
            onMoved: v => { if (page.sink?.audio) page.sink.audio.volume = v }
        }
        Repeater {
            model: AudioInfo.sinks
            delegate: SettingsRow {
                required property var modelData
                compact: true
                glyph: page.deviceGlyph(modelData, false)
                title: page.nodeName(modelData)
                subtitle: modelData === page.sink ? "In use" : ""
                active: modelData === page.sink
                selected: modelData === page.sink
                onClicked: Pipewire.preferredDefaultAudioSink = modelData
            }
        }
    }

    Column {
        visible: page.shows("sound-devices")
        width: parent.width
        spacing: 6
        SectionLabel { text: "Input" }
        SettingsSlider {
            title: "Microphone"
            subtitle: page.source?.audio?.muted ? "Muted · click the icon to unmute" : page.nodeName(page.source)
            glyph: page.source?.audio?.muted ? "\u{f036d}" : "\u{f036c}" // nf-md-microphone_off / microphone
            glyphClickable: true
            maxValue: 1.5
            dim: !!page.source?.audio?.muted
            value: page.source?.audio?.volume ?? 0
            valueText: page.pct(page.source?.audio?.volume ?? 0)
            onGlyphClicked: if (page.source?.audio) page.source.audio.muted = !page.source.audio.muted
            onMoved: v => { if (page.source?.audio) page.source.audio.volume = v }
        }
        Repeater {
            model: AudioInfo.sources
            delegate: SettingsRow {
                required property var modelData
                compact: true
                glyph: page.deviceGlyph(modelData, true)
                title: page.nodeName(modelData)
                subtitle: modelData === page.source ? "In use" : ""
                active: modelData === page.source
                selected: modelData === page.source
                onClicked: Pipewire.preferredDefaultAudioSource = modelData
            }
        }
    }

    // One fader per app over all of its streams (AudioInfo.setAppVolume)
    Repeater {
        model: [
            { label: "Playing", list: AudioInfo.outputStreams, input: false },
            { label: "Recording", list: AudioInfo.inputStreams, input: true }
        ]
        delegate: Column {
            id: appGroup
            required property var modelData
            visible: page.shows("sound-apps") && appGroup.modelData.list.length > 0
            width: page.width
            spacing: 6
            SectionLabel { text: appGroup.modelData.label }
            Repeater {
                model: appGroup.modelData.list
                delegate: SettingsSlider {
                    id: app
                    required property var modelData
                    readonly property var audio: app.modelData.node?.audio
                    title: app.modelData.name
                    subtitle: app.audio?.muted ? "Muted" : ""
                    glyph: app.audio?.muted ? "\u{f075f}" : appGroup.modelData.input ? "\u{f036c}" : "\u{f075a}" // volume_off / microphone / music_note
                    glyphClickable: true
                    maxValue: 1.5
                    dim: !!app.audio?.muted
                    value: app.audio?.volume ?? 0
                    valueText: page.pct(app.audio?.volume ?? 0)
                    onGlyphClicked: AudioInfo.setAppMuted(app.modelData, !app.audio?.muted)
                    onMoved: v => AudioInfo.setAppVolume(app.modelData, v)
                }
            }
        }
    }

    SettingsCaption {
        visible: page.shows("sound-apps") && AudioInfo.outputStreams.length === 0 && AudioInfo.inputStreams.length === 0
        text: "No apps are playing or recording right now."
    }

    // Lyrics in the Now playing card and on the bar (LyricsSettings, Lyrics.qml).
    Column {
        visible: page.shows("sound-apps")
        width: parent.width
        spacing: 6
        SectionLabel { text: "Now playing" }
        SettingsRow {
            glyph: "\u{f075a}" // nf-md-music_note
            active: LyricsSettings.shown
            title: "Lyrics"
            subtitle: "In the Now playing card, time-synced where available · lrclib.net"
            trailing: Switch {
                checked: LyricsSettings.shown
                onToggled: LyricsSettings.setShown(!LyricsSettings.shown)
            }
        }
        SettingsRow {
            glyph: "\u{f075a}"
            active: LyricsSettings.ticker
            title: "Lyrics on the bar"
            subtitle: "The line being sung, typed in beside the playing app's icon like a song name"
            trailing: Switch {
                checked: LyricsSettings.ticker
                onToggled: LyricsSettings.setTicker(!LyricsSettings.ticker)
            }
        }
    }

    Row {
        visible: page.shows("sound-apps")
        spacing: 8
        SettingsButton {
            label: "Advanced mixer"
            // See Volume.qml for why pavucontrol gets its own GTK theme.
            onClicked: Quickshell.execDetached(["env", "GTK_THEME=pavucontrol-dark", "pavucontrol"])
        }
    }
}
