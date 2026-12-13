import QtQuick
import Quickshell

// Settings > Apps > Dictation: Dictation's settings (dictation.json, read
// by scripts/dictation.py on every press, so each change applies at the
// next one), the engine/model install, and a Try button. Its own file so
// SettingsAppsPage only holds a Loader for it.
Column {
    id: sec
    spacing: 6

    Component.onCompleted: { Dictation.refreshInfo(); Dictation.refreshMics() }

    readonly property var info: Dictation.info
    readonly property bool settingUp: Dictation.phase === "setup" || !!(sec.info && sec.info.setup)
    readonly property int modelBytes: sec.info ? sec.info.models[Dictation.settings.model] || 0 : 0

    SectionLabel { text: "Talk to type" }
    SettingsRow {
        clickable: false
        active: Dictation.listening
        glyph: "\u{f036c}"
        title: Dictation.listening ? "Listening…" : Dictation.phase === "transcribing" ? "Transcribing…"
            : "Hold the key, speak, let go"
        subtitle: "Or tap to start and tap to stop. Recognised on this computer: no audio leaves it"
        Rectangle {
            anchors.verticalCenter: parent ? parent.verticalCenter : undefined
            width: dictKey.implicitWidth + 16
            height: 24
            radius: 6
            color: Qt.rgba(1, 1, 1, 0.08)
            Text {
                id: dictKey
                anchors.centerIn: parent
                text: "SUPER+H"
                color: Theme.text
                font.family: Theme.uiFontFamily
                font.pixelSize: Theme.fontSize - 2
                font.bold: true
            }
        }
    }
    // First use: the engine (a Python venv, ~400 MB) and the model.
    SettingsRow {
        clickable: false
        glyph: "\u{f01da}"
        title: sec.settingUp ? (Dictation.state && Dictation.state.message ? Dictation.state.message : "Setting up")
            + (Dictation.state && Dictation.state.progress >= 0 ? " · " + Math.round(Dictation.state.progress * 100) + "%" : "…")
            : Dictation.ready ? "Speech model ready" : "Not set up yet"
        subtitle: !sec.info ? ""
            : Dictation.ready ? "The " + Dictation.settings.model + " model, " + Dictation.sizeText(sec.modelBytes) + " on disk"
            : !sec.info.engine && !sec.info.python ? "Needs python3.14: run ./update.sh system"
            : "Downloads the speech engine and the " + Dictation.settings.model + " model once (the key does too)"
        SettingsButton {
            visible: !Dictation.ready && !sec.settingUp && !!sec.info && (sec.info.engine || sec.info.python)
            label: "Download"
            onClicked: Dictation.setup(Dictation.settings.model)
        }
    }

    SectionLabel { text: "Speech"; topPadding: 12 }
    SettingsChoiceRow {
        glyph: "\u{f05ca}"
        title: "Language"
        options: Dictation.languages
        current: Dictation.settings.language
        onPicked: v => Dictation.settings.language = v
    }
    SettingsChoiceRow {
        glyph: "\u{f035b}"
        title: "Model"
        subtitle: "Bigger hears better and takes longer. A new one downloads at its first use"
        options: Dictation.models.map(m => Object.assign({}, m, {
            note: m.note + (sec.info && sec.info.models[m.value] > 0 ? " · downloaded" : "") }))
        current: Dictation.settings.model
        onPicked: v => Dictation.settings.model = v
    }
    SettingsChoiceRow {
        glyph: "\u{f036c}"
        title: "Microphone"
        options: [{ value: "", label: "Default", note: "Follows the system's input" }].concat(Dictation.mics)
        current: Dictation.settings.mic
        onPicked: v => Dictation.settings.mic = v
    }

    SectionLabel { text: "Key and text"; topPadding: 12 }
    SettingsChoiceRow {
        glyph: "\u{f030c}"
        title: "Key"
        options: [{ value: "auto", label: "Hold or tap", note: "Hold to talk, or tap to start and tap to stop" },
                  { value: "hold", label: "Hold to talk", note: "Only while held" },
                  { value: "toggle", label: "Tap to start and stop" }]
        current: Dictation.settings.mode
        onPicked: v => Dictation.settings.mode = v
    }
    SettingsChoiceRow {
        glyph: "\u{f0147}"
        title: "Text goes"
        options: [{ value: "type", label: "Typed in", note: "Into the focused window" },
                  { value: "paste", label: "Pasted in", note: "Through the clipboard, for apps that drop typed letters" },
                  { value: "clipboard", label: "To the clipboard only" }]
        current: Dictation.settings.output
        onPicked: v => Dictation.settings.output = v
    }
    SettingsCaption {
        text: "Stays listening for at most two minutes. The microphone shows as in use while it listens. "
            + "The engine keeps the model loaded for ten minutes after the last use, then frees its memory."
    }
}
