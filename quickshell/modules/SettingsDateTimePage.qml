import QtQuick
import Quickshell

// Settings > Date, Time & Language: automatic time, the time zone, 24-hour
// clock (TimeRegion), and Language, Region and the date / number /
// currency formats on their own -- names and samples, never locale codes,
// with the pickers' rows from LocaleNames (the launcher's own folder
// shows the same ones). timedatectl/localectl ask polkit for a password;
// a language pack that isn't installed is installed first (pkexec dnf).
Column {
    id: page
    spacing: Theme.sectionSpacing + 6

    property string section: ""

    Component.onCompleted: {
        TimeRegion.refresh()
        TimeRegion.loadCatalog()
    }

    // The open picker ("" = none) and its search
    property string picking: ""
    property string query: ""
    function openPicker(f) {
        page.picking = page.picking === f ? "" : f
        page.query = ""
    }
    readonly property var rows: {
        if (page.picking === "") return []
        const q = page.query.trim().toLowerCase()
        const all = LocaleNames.pickListItems(page.picking).filter(r => r.type === "action" || r.type === "notice")
        const hit = r => q === "" || (r.name || "").toLowerCase().indexOf(q) >= 0
            || (r.sub || "").toLowerCase().indexOf(q) >= 0
            || (r.aliases || []).some(a => String(a).toLowerCase().indexOf(q) >= 0)
        return all.filter(hit).slice(0, 40)
    }

    property real now: Date.now()
    Timer { interval: 1000; running: true; repeat: true; onTriggered: page.now = Date.now() }
    readonly property var tz: LocaleNames.zoneFor(TimeRegion.timezone)

    Column {
        width: parent.width
        spacing: 6
        SectionLabel { text: "Date & Time" }
        SettingsRow {
            clickable: false
            glyph: "\u{f00f0}"
            active: true
            title: Qt.formatTime(new Date(page.now), TimeRegion.use24Hour ? "HH:mm:ss" : "h:mm:ss AP")
            subtitle: Qt.formatDate(new Date(page.now), "dddd, d MMMM yyyy")
        }
        SettingsRow {
            visible: TimeRegion.canNtp
            clickable: false
            glyph: "\u{f0450}" // nf-md-refresh
            active: TimeRegion.ntp
            title: "Set time automatically"
            subtitle: !TimeRegion.ntp ? "Off" : TimeRegion.ntpSynced ? "In sync with an internet time server" : "Waiting for a time server"
            Switch {
                checked: TimeRegion.ntp
                onToggled: TimeRegion.setNtp(!TimeRegion.ntp)
            }
        }
        PickerRow {
            field: "timezone"
            glyph: "\u{f0ac}"
            title: "Time zone"
            subtitle: LocaleNames.zoneName(TimeRegion.timezone) + (page.tz ? "  ·  " + LocaleNames.zoneOffset(page.tz) : "")
        }
        SettingsRow {
            clickable: false
            glyph: "\u{f0150}"
            active: TimeRegion.use24Hour
            title: "24-hour time"
            subtitle: "The bar's clock: " + Qt.formatTime(new Date(page.now), TimeRegion.use24Hour ? "HH:mm" : "h:mm AP")
            Switch {
                checked: TimeRegion.use24Hour
                onToggled: TimeRegion.setUse24Hour(!TimeRegion.use24Hour)
            }
        }
    }

    Column {
        width: parent.width
        spacing: 6
        SectionLabel { text: "Language & Region" }
        PickerRow {
            field: "lang"
            glyph: "\u{f05ca}" // nf-md-translate
            title: "Language"
            subtitle: TimeRegion.installing ? "Installing " + TimeRegion.installing + "…"
                : TimeRegion.installError || LocaleNames.languageName(TimeRegion.lang)
        }
        PickerRow {
            field: "region"
            glyph: "\u{f0349}"
            title: "Region"
            subtitle: LocaleNames.regionName(LocaleNames.regionLocale) + (LocaleNames.formatsMixed ? "  ·  Custom formats" : "")
        }
        PickerRow {
            field: "date"
            glyph: "\u{f00f0}"
            title: "Date format"
            subtitle: LocaleNames.dateSample(LocaleNames.dateLocale)
        }
        PickerRow {
            field: "number"
            glyph: "\u{f03a0}"
            title: "Number format"
            subtitle: LocaleNames.numberSample(LocaleNames.numberLocale)
        }
        PickerRow {
            field: "currency"
            glyph: "\u{f01c1}" // nf-md-currency_usd
            title: "Currency"
            subtitle: LocaleNames.currencySample(LocaleNames.currencyLocale)
        }
        SettingsCaption {
            text: "Language and formats take effect the next time you log in. A Region sets every format still following the old one; a format picked on its own stays."
        }
    }

    // A setting with a searchable list under it while open
    component PickerRow: Column {
        id: pr
        property string field
        property string glyph
        property string title
        property string subtitle
        readonly property bool open: page.picking === pr.field
        width: page.width
        spacing: 4
        SettingsRow {
            glyph: pr.glyph
            title: pr.title
            subtitle: pr.subtitle
            selected: pr.open
            chevron: true
            onClicked: page.openPicker(pr.field)
            onMore: page.openPicker(pr.field)
        }
        SettingsField {
            id: search
            visible: pr.open
            x: 24
            width: page.width - 24
            glyph: "\u{f0349}" // nf-md-magnify
            placeholder: "Search"
            onVisibleChanged: if (visible) { search.text = page.query; Qt.callLater(() => search.focusField()) }
            onTextChanged: if (pr.open) page.query = text
            onEscaped: page.picking = ""
            onAccepted: {
                const r = page.rows.find(r => r.type === "action")
                if (r) { LocaleNames.pick(pr.field, r.id.slice(5)); page.picking = "" }
            }
        }
        Repeater {
            model: pr.open ? page.rows : []
            delegate: SettingsRow {
                required property var modelData
                x: 24
                width: page.width - 24
                compact: true
                clickable: modelData.type === "action"
                selected: modelData.group === "Current"
                active: modelData.group === "Current"
                glyph: pr.glyph
                title: modelData.name
                subtitle: modelData.sub || ""
                onClicked: { LocaleNames.pick(pr.field, modelData.id.slice(5)); page.picking = "" }
            }
        }
    }
}
