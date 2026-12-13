import QtQuick
import Quickshell
import Quickshell.Io

// Settings > Apps: Default Apps (scripts/default-apps.py: xdg-mime, plus
// programs.json for the SUPER+key launchers), Startup Apps (AutostartApps
// -- the curated start-minimized list autostart-launch.py runs -- and the
// XDG autostart entries packages install, scripts/xdg-autostart.py),
// Hidden Apps (HiddenApps, what the launcher leaves out), Search &
// Launcher, Clipboard & Emoji and Screenshots (what each keeps, and
// clearing it), Screen Recording (ScreenRecord's settings, which
// scripts/screen-record.py reads), Dictation (SettingsDictation.qml).
Column {
    id: page
    spacing: Theme.sectionSpacing + 6

    property string section: ""
    function shows(s) { return page.section === "" || page.section === s }

    readonly property string scripts: Quickshell.env("HOME") + "/.config/quickshell/scripts/"
    function iconFor(icon) {
        if (!icon) return ""
        return icon.startsWith("/") ? "file://" + icon : Quickshell.iconPath(icon, true)
    }

    // ── Default apps ──
    property var defaults: []
    property string openCategory: ""
    function loadDefaults() { defaultsProc.running = true }
    Process {
        id: defaultsProc
        command: [page.scripts + "default-apps.py", "list"]
        stdout: StdioCollector {
            onStreamFinished: { try { page.defaults = JSON.parse(text) } catch (e) {} }
        }
    }
    Process {
        id: setDefaultProc
        property bool reloadAfter: false
        onExited: {
            page.loadDefaults()
            // Binds take the program at load (see hypr/programs.lua)
            if (setDefaultProc.reloadAfter) Quickshell.execDetached(["hyprctl", "reload"])
        }
    }
    function setDefault(cid, value) {
        page.openCategory = ""
        setDefaultProc.reloadAfter = cid === "browser" || cid === "files" || cid === "terminal"
        setDefaultProc.command = [page.scripts + "default-apps.py", "set", cid, value]
        setDefaultProc.running = true
    }
    readonly property var categoryGlyphs: ({
        browser: "\u{f059f}", mail: "\u{f01ee}", files: "\u{f024b}", images: "\u{f02e9}",
        video: "\u{f0567}", music: "\u{f075a}", pdf: "\u{f0226}", text: "\u{f0219}", terminal: "\u{f018d}"
    })

    Column {
        visible: page.shows("default-apps")
        width: parent.width
        spacing: 6
        SectionLabel { text: "Open with" }
        Repeater {
            model: page.defaults
            delegate: Column {
                id: cat
                required property var modelData
                width: page.width
                spacing: 4
                SettingsRow {
                    glyph: page.categoryGlyphs[cat.modelData.id] || "\u{f003b}"
                    title: cat.modelData.label
                    subtitle: cat.modelData.currentName || "Nothing set"
                    active: !!cat.modelData.current
                    selected: page.openCategory === cat.modelData.id
                    clickable: cat.modelData.options.length > 0
                    onClicked: page.openCategory = page.openCategory === cat.modelData.id ? "" : cat.modelData.id
                    // Opens the choices underneath, like a dropdown
                    Text {
                        visible: cat.modelData.options.length > 0
                        anchors.verticalCenter: parent ? parent.verticalCenter : undefined
                        rightPadding: 4
                        text: "\u{f0140}" // nf-md-chevron_down
                        rotation: page.openCategory === cat.modelData.id ? 180 : 0
                        color: Theme.textMuted
                        font.family: Theme.fontFamily
                        font.pixelSize: Theme.fontSize + 2
                    }
                }
                Repeater {
                    model: page.openCategory === cat.modelData.id ? cat.modelData.options : []
                    delegate: SettingsRow {
                        required property var modelData
                        x: 24
                        width: page.width - 24
                        compact: true
                        title: modelData.name
                        selected: modelData.id === cat.modelData.current
                        active: modelData.id === cat.modelData.current
                        glyph: "\u{f003b}"
                        badge: Image {
                            visible: status === Image.Ready
                            anchors.centerIn: parent
                            width: 20
                            height: 20
                            sourceSize: Qt.size(40, 40)
                            source: page.iconFor(modelData.icon)
                        }
                        onClicked: page.setDefault(cat.modelData.id, modelData.id)
                    }
                }
            }
        }
        SettingsCaption {
            text: "The browser, files and terminal choices also set what SUPER+SHIFT+Return, SUPER+E and SUPER+Return open (that reloads the Hyprland config)."
        }
    }

    // ── Startup apps ──
    readonly property var autostartCandidates: ["Telegram", "Element", "Vesktop", "Discord", "Steam"]
    property var xdgAutostart: []
    function loadXdg() { xdgProc.running = true }
    Process {
        id: xdgProc
        command: [page.scripts + "xdg-autostart.py", "list"]
        stdout: StdioCollector {
            onStreamFinished: { try { page.xdgAutostart = JSON.parse(text) } catch (e) {} }
        }
    }
    Process {
        id: xdgSetProc
        onExited: page.loadXdg()
    }

    Column {
        visible: page.shows("startup-apps")
        width: parent.width
        spacing: 6
        SectionLabel { text: "Start minimized at login" }
        Repeater {
            model: AppIndex.apps.filter(a => page.autostartCandidates.includes(a.name))
            delegate: SettingsRow {
                required property var modelData
                compact: true
                clickable: false
                active: AutostartApps.isEnabled(modelData.name)
                title: modelData.name
                subtitle: AutostartApps.isEnabled(modelData.name) ? "Starts in the tray" : "Off"
                glyph: "\u{f003b}"
                badge: Image {
                    visible: status === Image.Ready
                    anchors.centerIn: parent
                    width: 20
                    height: 20
                    sourceSize: Qt.size(40, 40)
                    source: modelData.iconFile ? "file://" + modelData.iconFile : page.iconFor(modelData.icon)
                }
                Switch {
                    checked: AutostartApps.isEnabled(modelData.name)
                    onToggled: AutostartApps.toggle(modelData.name)
                }
            }
        }
        SettingsCaption {
            text: "Only apps with a real start-in-tray option are offered, so nothing opens a window at login."
        }
    }
    Column {
        visible: page.shows("startup-apps") && page.xdgAutostart.length > 0
        width: parent.width
        spacing: 6
        SectionLabel { text: "Background services" }
        Repeater {
            model: page.xdgAutostart
            delegate: SettingsRow {
                required property var modelData
                compact: true
                clickable: false
                active: modelData.enabled
                glyph: "\u{f14de}"
                title: modelData.name
                subtitle: modelData.comment || modelData.id
                Switch {
                    checked: modelData.enabled
                    onToggled: {
                        xdgSetProc.command = [page.scripts + "xdg-autostart.py", "set", modelData.id, modelData.enabled ? "off" : "on"]
                        xdgSetProc.running = true
                    }
                }
            }
        }
    }

    // ── Hidden apps ──
    property bool hiding: false
    property string hideQuery: ""
    Column {
        visible: page.shows("hidden-apps")
        width: parent.width
        spacing: 6
        SectionLabel { text: "Hidden from the launcher" }
        SettingsCaption {
            visible: !AppIndex.apps.some(a => HiddenApps.isHidden(a.name))
            text: "No hidden apps."
        }
        Repeater {
            model: AppIndex.apps.filter(a => HiddenApps.isHidden(a.name))
            delegate: SettingsRow {
                required property var modelData
                compact: true
                clickable: false
                title: modelData.name
                glyph: "\u{f0209}"
                badge: Image {
                    visible: status === Image.Ready
                    anchors.centerIn: parent
                    width: 20
                    height: 20
                    sourceSize: Qt.size(40, 40)
                    opacity: 0.6
                    source: modelData.iconFile ? "file://" + modelData.iconFile : page.iconFor(modelData.icon)
                }
                SettingsButton { label: "Show again"; onClicked: HiddenApps.unhide(modelData.name) }
            }
        }
        SettingsRow {
            visible: !page.hiding
            compact: true
            glyph: "\u{f0415}"
            title: "Hide an app"
            onClicked: { page.hiding = true; page.hideQuery = ""; Qt.callLater(() => hideSearch.focusField()) }
        }
        SettingsField {
            id: hideSearch
            visible: page.hiding
            glyph: "\u{f0349}" // nf-md-magnify
            placeholder: "Search apps"
            onTextChanged: page.hideQuery = text
            onEscaped: page.hiding = false
            SettingsButton { label: "Cancel"; onClicked: page.hiding = false }
        }
        Repeater {
            model: page.hiding ? AppIndex.apps.filter(a => !HiddenApps.isHidden(a.name)
                && a.name.toLowerCase().indexOf(page.hideQuery.trim().toLowerCase()) >= 0).slice(0, 8) : []
            delegate: SettingsRow {
                required property var modelData
                x: 24
                width: page.width - 24
                compact: true
                title: modelData.name
                glyph: "\u{f003b}"
                badge: Image {
                    visible: status === Image.Ready
                    anchors.centerIn: parent
                    width: 20
                    height: 20
                    sourceSize: Qt.size(40, 40)
                    source: modelData.iconFile ? "file://" + modelData.iconFile : page.iconFor(modelData.icon)
                }
                onClicked: { HiddenApps.hide(modelData.name); page.hiding = false }
            }
        }
        SettingsCaption {
            text: "Hidden apps stay installed and still open files; they just don't show in the launcher (Ctrl+H there hides the selected one)."
        }
    }

    // ── Search & Launcher ──
    FileView {
        id: launcherRecent
        path: Quickshell.env("HOME") + "/.config/quickshell/launcher-recent.json"
        watchChanges: true
        onFileChanged: reload()
        printErrors: false
    }
    readonly property int recentCount: { try { return (JSON.parse(launcherRecent.text() || "{}").recent || []).length } catch (e) { return 0 } }
    Column {
        visible: page.shows("launcher")
        width: parent.width
        spacing: 6
        SectionLabel { text: "Launcher" }
        ShortcutRow { glyph: "\u{f0349}"; title: "Search everything"; keys: "SUPER+Q" }
        ShortcutRow { glyph: "\u{f003b}"; title: "Straight into Apps"; keys: "SUPER+SHIFT+Q" }
        SettingsRow {
            clickable: false
            glyph: "\u{f02da}"
            title: "Recent apps"
            subtitle: page.recentCount === 0 ? "None remembered" : page.recentCount + " remembered; the latest 5 lead Suggested"
            SettingsButton {
                visible: page.recentCount > 0
                label: "Clear"
                onClicked: launcherRecent.setText(JSON.stringify({ recent: [] }))
            }
        }
        SettingsRow {
            glyph: "\u{f0209}"
            title: "Hidden apps"
            subtitle: AppIndex.apps.filter(a => HiddenApps.isHidden(a.name)).length + " hidden"
            chevron: true
            onClicked: SettingsState.show("hidden-apps")
            onMore: SettingsState.show("hidden-apps")
        }
        SettingsRow {
            clickable: false
            active: QuickAnswers.online
            glyph: "\u{f05ca}"
            title: "Online answers"
            subtitle: QuickAnswers.online ? "Currency, \"tr hello to uk\" and \"define word\" look things up online" : "Off: only sums and unit conversions"
            Switch {
                checked: QuickAnswers.online
                onToggled: QuickAnswers.setOnline(!QuickAnswers.online)
            }
        }
        SettingsCaption {
            text: "Typing a sum calculates it and \"5 km in mi\" converts units (Enter copies either), \"rand 1 30\" picks a number, and the last row searches the web with DuckDuckGo. Online answers send only those queries: rates to open.er-api.com (cached, refreshed a few times a day), translations to MyMemory, definitions to dictionaryapi.dev or Wiktionary. Tab moves between categories."
        }
    }

    // ── Clipboard & Emoji ──
    property int clipCount: -1
    Process {
        id: clipCountProc
        command: ["sh", "-c", "cliphist list 2>/dev/null | wc -l"]
        stdout: StdioCollector { onStreamFinished: page.clipCount = parseInt(text) || 0 }
    }
    Process {
        id: clipWipeProc
        command: ["cliphist", "wipe"]
        onExited: clipCountProc.running = true
    }
    FileView {
        id: emojiRecent
        path: Quickshell.env("HOME") + "/.config/quickshell/emoji-recent.json"
        watchChanges: true
        onFileChanged: reload()
        printErrors: false
    }
    readonly property int emojiCount: { try { return (JSON.parse(emojiRecent.text() || "{}").recent || []).length } catch (e) { return 0 } }
    Column {
        visible: page.shows("clipboard")
        width: parent.width
        spacing: 6
        SectionLabel { text: "Clipboard" }
        ShortcutRow { glyph: "\u{f0147}"; title: "Clipboard history"; keys: "SUPER+SHIFT+V" }
        SettingsRow {
            clickable: false
            glyph: "\u{f02da}"
            title: "History"
            subtitle: page.clipCount < 0 ? "…" : page.clipCount === 0 ? "Empty" : page.clipCount + " items, text and images"
            SettingsButton {
                visible: page.clipCount > 0
                label: "Clear"
                onClicked: clipWipeProc.running = true
            }
        }
        SectionLabel { text: "Emoji"; topPadding: 12 }
        ShortcutRow { glyph: "\u{f0785}"; title: "Emoji picker"; keys: "SUPER+." }
        SettingsRow {
            clickable: false
            glyph: "\u{f02da}"
            title: "Recently used"
            subtitle: page.emojiCount === 0 ? "None" : page.emojiCount + " emoji, with the skin tones you picked"
            SettingsButton {
                visible: page.emojiCount > 0
                label: "Clear"
                onClicked: {
                    let d = {}
                    try { d = JSON.parse(emojiRecent.text() || "{}") } catch (e) {}
                    d.recent = []
                    emojiRecent.setText(JSON.stringify(d))
                }
            }
        }
    }

    // ── Screenshots ──
    readonly property string shotDir: (Quickshell.env("XDG_PICTURES_DIR") || Quickshell.env("HOME") + "/Pictures") + "/Screenshots"
    property int shotCount: -1
    Process {
        id: shotCountProc
        command: ["sh", "-c", "ls -1 \"$1\" 2>/dev/null | wc -l", "sh", page.shotDir]
        stdout: StdioCollector { onStreamFinished: page.shotCount = parseInt(text) || 0 }
    }
    Column {
        visible: page.shows("screenshots")
        width: parent.width
        spacing: 6
        SectionLabel { text: "Take a screenshot" }
        ShortcutRow { glyph: "\u{f0100}"; title: "Region or window, then save, copy or edit"; keys: "Print" }
        ShortcutRow { glyph: "\u{f056e}"; title: "Pick a window"; keys: "SHIFT+Print" }
        ShortcutRow { glyph: "\u{f0147}"; title: "Copy only, no file"; keys: "CTRL+Print" }
        ShortcutRow { glyph: "\u{f0284}"; title: "Text grab: copy the text in an area"; keys: "SUPER+SHIFT+T" }
        SectionLabel { text: "Saved to"; topPadding: 12 }
        SettingsRow {
            clickable: false
            glyph: "\u{f024b}"
            title: page.shotDir.replace(Quickshell.env("HOME"), "~")
            subtitle: page.shotCount < 0 ? "…" : page.shotCount + (page.shotCount === 1 ? " screenshot" : " screenshots")
            SettingsButton {
                label: "Open"
                onClicked: Quickshell.execDetached(["sh", "-c", "mkdir -p \"$1\" && exec nautilus --new-window \"$1\"", "sh", page.shotDir])
            }
        }
    }

    // ── Screen Recording ── (each choice saves as it changes: ScreenRecord's
    // JsonAdapter writes screen-recording.json, read by the script at start)
    property int recCount: -1
    // Format, codec, encoder and quality limit each other (ScreenRecord.fixed): one
    // pick can move the others.
    function recOpts() {
        const s = ScreenRecord.settings
        return { format: s.format, codec: s.codec, encoder: s.encoder, quality: s.quality }
    }
    function setRec(key, value) {
        const o = page.recOpts()
        o[key] = value
        const r = ScreenRecord.fixed(o, key)
        for (const k of ["format", "codec", "encoder", "quality"])
            if (ScreenRecord.settings[k] !== r[k]) ScreenRecord.settings[k] = r[k]
    }
    Process {
        id: recCountProc
        command: ["sh", "-c", "ls -1 \"$1\" 2>/dev/null | wc -l", "sh", ScreenRecord.folder]
        stdout: StdioCollector { onStreamFinished: page.recCount = parseInt(text) || 0 }
    }
    Column {
        visible: page.shows("screen-recording")
        width: parent.width
        spacing: 6
        SectionLabel { text: "Record the screen" }
        SettingsRow {
            clickable: false
            active: ScreenRecord.recording
            glyph: "\u{f044a}"
            title: ScreenRecord.recording ? "Recording · " + ScreenRecord.elapsedText
                : "Records the screen under the pointer"
            subtitle: ScreenRecord.recording ? "Also stops from the controls on the recorded screen"
                : "Again to stop. SUPER+SHIFT+R opens the recording bar with these settings and Record"
            Rectangle {
                anchors.verticalCenter: parent ? parent.verticalCenter : undefined
                width: recKey.implicitWidth + 16
                height: 24
                radius: 6
                color: Qt.rgba(1, 1, 1, 0.08)
                Text {
                    id: recKey
                    anchors.centerIn: parent
                    text: "SUPER+R"
                    color: Theme.text
                    font.family: Theme.uiFontFamily
                    font.pixelSize: Theme.fontSize - 2
                    font.bold: true
                }
            }
            SettingsButton {
                label: ScreenRecord.recording ? "Stop" : "Start"
                onClicked: {
                    // The Settings window would be in the picture (and
                    // under slurp's overlay) -- only stopping keeps it.
                    if (!ScreenRecord.recording) SettingsState.close()
                    ScreenRecord.toggle()
                }
            }
        }
        SectionLabel { text: "What to record"; topPadding: 12 }
        SettingsRow {
            clickable: false
            glyph: "\u{f0379}"
            title: "Area"
            // SUPER+R always takes the pointer's screen; this is for the
            // Control Center tile, the launcher and the SUPER+SHIFT+R bar's start.
            subtitle: ScreenRecord.settings.area === "ask" ? "Control Center and launcher: click a monitor or drag a region"
                : "Control Center and launcher: the monitor under the pointer"
            SettingsSegmented {
                options: [{ value: "screen", label: "Pointer's screen" }, { value: "ask", label: "Choose" }]
                current: ScreenRecord.settings.area
                onPicked: v => ScreenRecord.settings.area = v
            }
        }
        SettingsChoiceRow {
            glyph: "\u{f036c}"
            title: "Audio"
            subtitle: "Desktop and mic are mixed into one track"
            options: [{ value: "none", label: "No audio" }, { value: "desktop", label: "Desktop audio" },
                      { value: "mic", label: "Microphone" }, { value: "both", label: "Desktop + mic" }]
            current: ScreenRecord.settings.audio
            onPicked: v => ScreenRecord.settings.audio = v
        }
        SettingsChoiceRow {
            visible: ScreenRecord.settings.audio === "mic" || ScreenRecord.settings.audio === "both"
            glyph: "\u{f036c}"
            title: "Microphone"
            options: [{ value: "", label: "Default", note: "Follows the system's input" }].concat(ScreenRecord.mics)
            current: ScreenRecord.settings.mic
            onPicked: v => ScreenRecord.settings.mic = v
            Component.onCompleted: ScreenRecord.refreshMics()
        }
        SettingsRow {
            clickable: false
            glyph: "\u{f01bf}"
            title: "Show the pointer"
            Switch {
                checked: ScreenRecord.settings.cursor
                onToggled: ScreenRecord.settings.cursor = !ScreenRecord.settings.cursor
            }
        }
        SectionLabel { text: "Video"; topPadding: 12 }
        SettingsChoiceRow {
            glyph: "\u{f0567}"
            title: "Format"
            options: [{ value: "mp4", label: "MP4", note: "Plays anywhere" },
                      { value: "mkv", label: "MKV" }, { value: "webm", label: "WebM", note: "AV1 only" }]
            current: ScreenRecord.settings.format
            onPicked: v => page.setRec("format", v)
        }
        SettingsChoiceRow {
            glyph: "\u{f0169}"
            title: "Codec"
            subtitle: "H.264 plays anywhere; HEVC and AV1 make smaller files"
            options: [{ value: "h264", label: "H.264" }, { value: "hevc", label: "HEVC" }, { value: "av1", label: "AV1" }]
            current: ScreenRecord.fixed(page.recOpts(), "").codec
            onPicked: v => page.setRec("codec", v)
        }
        SettingsRow {
            clickable: false
            glyph: "\u{f035b}"
            title: "Encoder"
            subtitle: ScreenRecord.settings.encoder === "cpu" ? "H.264 only, and works the processor hard" : "The graphics card's video encoder"
            SettingsSegmented {
                options: [{ value: "gpu", label: "GPU" }, { value: "cpu", label: "CPU" }]
                current: ScreenRecord.settings.encoder
                onPicked: v => page.setRec("encoder", v)
            }
        }
        SettingsChoiceRow {
            glyph: "\u{f1542}"
            title: "Quality"
            options: [{ value: "medium", label: "Medium" }, { value: "high", label: "High" },
                      { value: "very_high", label: "Very high", note: "Default" }, { value: "ultra", label: "Ultra" },
                      { value: "custom", label: "Custom bitrate", note: "Constant" }]
            // Presets are constant quality (gsr's QP): their size follows
            // the screen, so only a custom bitrate gets a number.
            subtitle: ScreenRecord.settings.quality === "custom" ? "A fixed bitrate: the size is known in advance"
                : "Constant quality: the size follows what's on screen"
            current: ScreenRecord.settings.quality
            onPicked: v => page.setRec("quality", v)
        }
        SettingsChoiceRow {
            visible: ScreenRecord.settings.quality === "custom"
            glyph: "\u{f04c5}"
            title: "Bitrate"
            subtitle: "About " + Math.round(ScreenRecord.mbPerMin(ScreenRecord.settings.bitrate
                + ScreenRecord.audioKbps(ScreenRecord.settings.audio, ScreenRecord.settings.format))) + " MB a minute"
            options: ScreenRecord.bitrateSteps.map(v => ({ value: v, label: ScreenRecord.rateText(v) }))
            current: ScreenRecord.settings.bitrate
            onPicked: v => ScreenRecord.settings.bitrate = v
        }
        SettingsRow {
            clickable: false
            glyph: "\u{f04c5}"
            title: "Frame rate"
            SettingsSegmented {
                options: [{ value: 30, label: "30 fps" }, { value: 60, label: "60 fps" }]
                current: ScreenRecord.settings.fps
                onPicked: v => ScreenRecord.settings.fps = v
            }
        }
        SectionLabel { text: "Saved to"; topPadding: 12 }
        SettingsField {
            id: recFolder
            glyph: "\u{f024b}"
            placeholder: ScreenRecord.defaultFolder.replace(Quickshell.env("HOME"), "~")
            text: ScreenRecord.settings.folder
            // Saved on Enter or leaving the field, not per keystroke (a
            // half-typed path would be a real folder the next recording makes).
            function save() {
                const t = recFolder.text.trim()
                if (t !== ScreenRecord.settings.folder) ScreenRecord.settings.folder = t
            }
            onAccepted: recFolder.save()
            input.onActiveFocusChanged: if (!recFolder.input.activeFocus) recFolder.save()
            SettingsButton {
                label: "Open"
                onClicked: Quickshell.execDetached(["sh", "-c", "mkdir -p \"$1\" && exec nautilus \"$1\"", "sh", ScreenRecord.folder])
            }
        }
        SettingsCaption {
            text: (page.recCount < 0 ? "" : page.recCount + (page.recCount === 1 ? " recording there. " : " recordings there. "))
                + "Empty = ~/Videos/Recordings. A notification after each one opens it or shows it in its folder. "
                + "While recording, a red frame and the Stop / Pause pill show on the recorded screen but not in the video "
                + "(around a dragged area they sit just outside it); the pill's codec line opens these settings, and "
                + "screenshots from the Print keys leave the pill out. Scratchpads aren't recorded, and switching "
                + "workspaces skips a moment of the video."
        }
    }

    // ── Dictation ── (its own file; the Loader only builds it while shown)
    Loader {
        active: page.shows("dictation")
        visible: active
        width: parent.width
        sourceComponent: SettingsDictation {}
    }

    onSectionChanged: page.loadFor(page.section)
    Component.onCompleted: page.loadFor(page.section)
    function loadFor(s) {
        if (s === "default-apps" || s === "") page.loadDefaults()
        if (s === "startup-apps" || s === "") page.loadXdg()
        if (s === "clipboard" || s === "") clipCountProc.running = true
        if (s === "screenshots" || s === "") shotCountProc.running = true
        if (s === "screen-recording" || s === "") recCountProc.running = true
    }

    component ShortcutRow: SettingsRow {
        id: kr
        property string keys
        clickable: false
        Rectangle {
            anchors.verticalCenter: parent ? parent.verticalCenter : undefined
            width: keyText.implicitWidth + 16
            height: 24
            radius: 6
            color: Qt.rgba(1, 1, 1, 0.08)
            Text {
                id: keyText
                anchors.centerIn: parent
                text: kr.keys
                color: Theme.text
                font.family: Theme.uiFontFamily
                font.pixelSize: Theme.fontSize - 2
                font.bold: true
            }
        }
    }
}
