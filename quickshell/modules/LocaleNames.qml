pragma Singleton
import QtQuick
import Quickshell

// Names and samples for Date, Time & Language, shared by the launcher's
// Settings > Date, Time & Language folder and the Settings app's page: time
// zones by city, languages and regions by name, date/number/currency
// formats as samples, and the picker rows for each (launcher item shape:
// {type, id: "pick:<value>", name, sub, group}). The data is TimeRegion's;
// this only names it. Moved out of Launcher.qml so both use one copy.
Singleton {
    id: root

    // Date, Time & Language, in the terms other systems use: a time zone
    // by city and country with its UTC offset, a language by name, and a
    // Region -- one pick for every format (date, numbers, currency, units;
    // TimeRegion.setRegion) shown as a sample of each. The locale codes and
    // zoneinfo ids only show in the detail pane. "Locale" isn't one setting
    // underneath -- see TimeRegion.qml's own comment; an older per-category
    // override (LC_COLLATE, say) is kept as it is. 24-Hour Time is a plain
    // toggle, not a locale pick -- see TimeRegion.qml on why "12h vs 24h"
    // isn't a real, independently-selectable locale fact.
    //
    // locale -a lists one locale several times (en_GB, en_GB.iso885915,
    // en_GB.utf8): each is offered once, as its UTF-8 one -- ".utf8", or
    // the bare name where that's all there is (en_IN: glibc defines those
    // as UTF-8 only). They match by language_COUNTRY, so "en_US.UTF-8"
    // (what localectl reports) is "en_US.utf8" (what locale -a lists).
    // language_COUNTRY[@variant], without the encoding: what a locale is,
    // whichever of its spellings a list uses.
    function localeBase(loc) {
        return (loc || "").replace(/\.[^@]*/, "")
    }
    // The installed ones (the format pickers need a sample of each).
    readonly property var pickableLocales: {
        const byBase = {}
        for (const l of TimeRegion.locales) {
            if (/^(C|POSIX)\b/.test(l) || /@euro$/.test(l)) continue
            const utf8 = /\.utf-?8(@|$)/i.test(l)
            if (!utf8 && l.indexOf(".") !== -1) continue
            const b = root.localeBase(l)
            if (!byBase[b] || utf8) byBase[b] = l
        }
        return Object.keys(byBase).map(b => byBase[b])
    }
    function localeKey(loc) {
        return root.localeBase(loc)
    }
    function localeInfoFor(loc) {
        const b = root.localeBase(loc)
        const l = root.pickableLocales.find(p => root.localeBase(p) === b)
        return TimeRegion.localeInfo[l || loc] || TimeRegion.localeInfo[loc] || {}
    }
    // Every locale there's a language pack for (TimeRegion.catalog), for
    // the Language and Region pickers; until it's loaded, just the
    // installed ones. Names come from it in English ("Ukrainian
    // (Ukraine)"), else from glibc.
    readonly property var catalogByBase: {
        const m = {}
        for (const e of TimeRegion.catalog) m[root.localeBase(e.locale)] = e
        return m
    }
    function catalogFor(loc) {
        return root.catalogByBase[root.localeBase(loc)] || null
    }
    readonly property var allLocales: TimeRegion.catalog.length > 0 ? TimeRegion.catalog.map(e => e.locale) : root.pickableLocales
    function isInstalled(loc) {
        const e = root.catalogFor(loc)
        return e ? e.installed : root.pickableLocales.some(l => root.localeBase(l) === root.localeBase(loc))
    }
    function languageName(loc) {
        const e = root.catalogFor(loc)
        if (e) return e.langName + " (" + [e.variant, e.countryName].filter(t => t).join(", ") + ")"
        const i = root.localeInfoFor(loc)
        if (!i.langName) return loc || "Unknown"
        const lang = i.langName.charAt(0).toUpperCase() + i.langName.slice(1)
        return i.countryName ? lang + " (" + i.countryName + ")" : lang
    }
    // The language in itself ("українська"), from Qt's own locale data,
    // which has it whether or not glibc's pack is installed.
    function nativeLanguage(loc) {
        const b = root.localeBase(loc).split("@")[0]
        const q = Qt.locale(b)
        return q.name.split("_")[0] === b.split("_")[0] ? q.nativeLanguageName : ""
    }
    function countryOf(loc) {
        const e = root.catalogFor(loc)
        return e ? e.countryName : (root.localeInfoFor(loc).countryName || "")
    }
    readonly property var regionCountryCounts: {
        const c = {}
        for (const l of root.allLocales) { const n = root.countryOf(l); c[n] = (c[n] || 0) + 1 }
        return c
    }
    // The country, plus the language where several locales share it
    // (Ukraine: Ukrainian, Russian, Crimean Tatar formats differ).
    function regionName(loc) {
        const country = root.countryOf(loc)
        if (!country) return loc || "Unknown"
        if ((root.regionCountryCounts[country] || 0) < 2) return country
        const e = root.catalogFor(loc)
        const lang = e ? [e.langName, e.variant].filter(t => t).join(", ") : root.localeInfoFor(loc).langName
        return lang ? country + " (" + lang + ")" : country
    }
    function regionSample(loc) {
        if (!root.isInstalled(loc)) return "Downloads its formats when picked"
        const i = root.localeInfoFor(loc)
        return [i.date || "", "1" + (i.thousandsSep || "") + "234" + (i.decimalPoint || ".") + "56", i.currencySymbol || ""]
            .filter(t => t !== "").join("  ·  ")
    }
    readonly property string regionLocale: TimeRegion.region
    // What each format actually follows: its own override, else Language.
    readonly property string dateLocale: TimeRegion.lcTime || TimeRegion.lang
    readonly property string numberLocale: TimeRegion.lcNumeric || TimeRegion.lang
    readonly property string currencyLocale: TimeRegion.lcMonetary || TimeRegion.lang
    readonly property bool formatsMixed: root.localeBase(root.dateLocale) !== root.localeBase(root.numberLocale)
        || root.localeBase(root.dateLocale) !== root.localeBase(root.currencyLocale)
    function dateSample(loc) { return root.localeInfoFor(loc).date || "" }
    function numberSample(loc) {
        const i = root.localeInfoFor(loc)
        return "1" + (i.thousandsSep || "") + "234" + (i.decimalPoint || ".") + "56"
    }
    function currencySample(loc) {
        const i = root.localeInfoFor(loc)
        return i.currencyCode ? i.currencyCode + (i.currencySymbol && i.currencySymbol !== i.currencyCode ? " (" + i.currencySymbol + ")" : "")
            : i.currencySymbol || ""
    }
    // One picker row per distinct format (dozens of locales write dates
    // the same way), named by the format itself, with the countries that
    // use it under it. Picking a row sets the locale that's current if
    // it's in the group, else the group's first.
    function formatRows(sample, curLoc) {
        const groups = []
        const byKey = {}
        const sorted = root.pickableLocales.slice().sort((a, b) => root.regionName(a).localeCompare(root.regionName(b)))
        for (const l of sorted) {
            const key = sample(l)
            if (!key) continue
            if (!byKey[key]) { byKey[key] = { key: key, locs: [] }; groups.push(byKey[key]) }
            byKey[key].locs.push(l)
        }
        const curBase = root.localeBase(curLoc)
        const rows = groups.map(g => {
            const cur = g.locs.find(l => root.localeBase(l) === curBase)
            const names = g.locs.map(l => root.regionName(l))
            return { type: "action", id: "pick:" + (cur || g.locs[0]), name: g.key, isCurrent: !!cur,
                     sub: names.slice(0, 3).join(", ") + (names.length > 3 ? " and " + (names.length - 3) + " more" : ""),
                     aliases: names }
        })
        return rows.filter(r => r.isCurrent).map(r => Object.assign(r, { group: "Current" }))
            .concat(rows.filter(r => !r.isCurrent).map(r => Object.assign(r, { group: "Formats" })))
    }
    function zoneFor(id) {
        return TimeRegion.zoneInfo.find(z => z.id === id) || null
    }
    // "Kyiv, Ukraine"; an id timezones.py doesn't list (a legacy alias
    // like Europe/Kiev) falls back to its own last part.
    function zoneName(id) {
        const z = root.zoneFor(id)
        if (z) return z.id === "UTC" ? "UTC" : z.city + ", " + z.country
        return id ? id.split("/").pop().replace(/_/g, " ") : "Unknown"
    }
    function zoneOffset(z) {
        return z ? "UTC" + (z.offset === "+00:00" ? "" : z.offset) : ""
    }
    // A country's own note ("most of Spain") only where it has several zones.
    readonly property var zoneCountryCounts: {
        const c = {}
        for (const z of TimeRegion.zoneInfo) c[z.country] = (c[z.country] || 0) + 1
        return c
    }
    readonly property var timeRegionItems: {
        const dt = "Date & Time", lr = "Language & Region"
        const tz = root.zoneFor(TimeRegion.timezone)
        const now = new Date()
        const items = []
        if (TimeRegion.canNtp)
            items.push({ type: "toggle", id: "ntp", group: dt, name: "Set Time Automatically", active: TimeRegion.ntp,
                         sub: !TimeRegion.ntp ? "" : TimeRegion.ntpSynced ? "In sync with an internet time server" : "Waiting for a time server",
                         aliases: ["ntp", "sync time", "automatic time", "clock"] })
        items.push(
            { type: "action", id: "edit-timezone", group: dt, name: "Time Zone",
              sub: root.zoneName(TimeRegion.timezone) + (tz ? "  ·  " + root.zoneOffset(tz) : ""), aliases: ["timezone", "tz"] },
            { type: "toggle", id: "use24hour", group: dt, name: "24-Hour Time", active: TimeRegion.use24Hour,
              sub: Qt.formatTime(now, TimeRegion.use24Hour ? "HH:mm" : "h:mm AP"), aliases: ["military time", "clock format", "12-hour"] },
            { type: "action", id: "edit-lang", group: lr, name: "Language",
              sub: TimeRegion.installing ? "Installing " + TimeRegion.installing + "…" : TimeRegion.installError || root.languageName(TimeRegion.lang),
              aliases: ["locale"] },
            { type: "action", id: "edit-region", group: lr, name: "Region",
              sub: root.regionName(root.regionLocale) + (root.formatsMixed ? "  ·  Custom formats" : ""),
              aliases: ["formats", "country", "units"] },
            // Each one on its own; picking a Region resets all three to it.
            { type: "action", id: "edit-date", group: lr, name: "Date Format", sub: root.dateSample(root.dateLocale), aliases: ["date"] },
            { type: "action", id: "edit-number", group: lr, name: "Number Format", sub: root.numberSample(root.numberLocale),
              aliases: ["decimal", "thousands separator"] },
            { type: "action", id: "edit-currency", group: lr, name: "Currency", sub: root.currencySample(root.currencyLocale), aliases: ["money"] }
        )
        return items
    }
    // Human label for a picklist:<field> mode's breadcrumb (see breadcrumb()
    // below) — kept next to pickListItems since both are keyed by the same
    // field name.
    function pickListLabel(field) {
        if (field === "timezone") return "Time Zone"
        if (field === "lang") return "Language"
        if (field === "region") return "Region"
        if (field === "date") return "Date Format"
        if (field === "number") return "Number Format"
        if (field === "currency") return "Currency"
        return "Value"
    }
    // Every time zone / installed language / region, searchable rather than
    // typed from memory -- activate() applies whichever gets picked (id
    // "pick:<value>", the field itself coming from the "picklist:<field>"
    // mode string) via the matching TimeRegion.set* call, which triggers
    // the polkit prompt (hyprpolkitagent) and refreshes the displayed
    // value once it's approved. The current choice comes first, under its
    // own heading. A time zone is also found by its zoneinfo id, country,
    // abbreviation ("EET") or offset ("utc+02"), a language by its code.
    function pickListItems(field) {
        const list = (cur, all, rest) => cur.map(i => Object.assign(i, { group: "Current" }))
            .concat(all.map(i => Object.assign(i, { group: rest })))
        if (field === "timezone") {
            if (TimeRegion.zoneInfo.length === 0)
                return TimeRegion.timezones.map(tz => ({ type: "action", id: "pick:" + tz, name: tz }))
            const row = z => ({
                type: "action", id: "pick:" + z.id, name: z.id === "UTC" ? "UTC" : z.city,
                sub: [z.id === "UTC" ? z.country : z.country + (z.note && root.zoneCountryCounts[z.country] > 1 ? " (" + z.note + ")" : ""),
                      root.zoneOffset(z), z.abbr].filter(t => t).join("  ·  "),
                aliases: [z.id, z.country, z.abbr, "utc" + z.offset, z.note].filter(t => t)
            })
            const zones = TimeRegion.zoneInfo
            return list(zones.filter(z => z.id === TimeRegion.timezone).map(row),
                        zones.filter(z => z.id !== TimeRegion.timezone).map(row), "All Time Zones")
        }
        // A "notice" row while the full list loads (TimeRegion.loadCatalog).
        const loading = TimeRegion.catalogLoading ? [{ type: "notice", name: "Loading every language…", group: "" }] : []
        if (field === "lang") {
            const row = l => {
                const native = root.nativeLanguage(l)
                return { type: "action", id: "pick:" + l, name: root.languageName(l),
                         sub: [native !== root.languageName(l).split(" (")[0] ? native : "",
                               root.isInstalled(l) ? "" : "Downloads when picked"].filter(t => t).join("  ·  "),
                         aliases: [l, native].filter(t => t) }
            }
            const isCur = l => root.localeKey(l) === root.localeKey(TimeRegion.lang)
            const all = root.allLocales.slice().sort((a, b) => root.languageName(a).localeCompare(root.languageName(b)))
            return list(all.filter(isCur).map(row), all.filter(l => !isCur(l)).map(row), "Languages").concat(loading)
        }
        if (field === "region") {
            const row = l => ({ type: "action", id: "pick:" + l, name: root.regionName(l), sub: root.regionSample(l),
                                aliases: [l, root.countryOf(l)] })
            const isCur = l => !!TimeRegion.lcMeasurement && root.localeKey(l) === root.localeKey(TimeRegion.lcMeasurement)
            const all = root.allLocales.slice().sort((a, b) => root.regionName(a).localeCompare(root.regionName(b)))
            const match = { type: "action", id: "pick:", name: "Same as Language", sub: root.regionSample(TimeRegion.lang) }
            return list(TimeRegion.lcMeasurement ? all.filter(isCur).map(row) : [match],
                        (TimeRegion.lcMeasurement ? [match] : []).concat(all.filter(l => !isCur(l)).map(row)), "Regions").concat(loading)
        }
        if (field === "date") return root.formatRows(root.dateSample, root.dateLocale)
        if (field === "number") return root.formatRows(root.numberSample, root.numberLocale)
        if (field === "currency") return root.formatRows(root.currencySample, root.currencyLocale)
        return []
    }

    // Applies a picker row ("pick:<value>") to its field -- a language
    // pack that isn't installed first (one password prompt), then the pick
    function pick(field, value) {
        const apply = () => {
            if (field === "timezone") TimeRegion.setTimezone(value)
            else if (field === "lang") TimeRegion.setLang(value)
            else if (field === "region") TimeRegion.setRegion(value)
            else if (field === "date") TimeRegion.setLcTime(value)
            else if (field === "number") TimeRegion.setLcNumeric(value)
            else if (field === "currency") TimeRegion.setLcMonetary(value)
        }
        const entry = field === "lang" || field === "region" ? root.catalogFor(value) : null
        if (entry && !entry.installed) {
            if (TimeRegion.installing) return
            TimeRegion.install(entry, apply)
        } else {
            apply()
        }
    }
}
