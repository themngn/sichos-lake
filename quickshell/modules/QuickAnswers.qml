pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

// The launcher's quick answers, shown in Suggested beside the calculator
// row and in the same "calc" row style (Launcher.qml's `filtered`):
//  - unit conversion ("5 km in mi", "2h30m in minutes"): local, always on;
//  - currency ("100 usd to uah", "50€ in zł"): converted locally from the
//    rates scripts/quick-answer.py caches in ~/.cache/sichos/fx-rates.json;
//  - translation ("tr hello to uk", "en>uk hello") and definitions
//    ("define serendipity"): one quick-answer.py call per query, after a
//    typing pause.
// The last three are the "online answers" (Settings > Apps > Search &
// Launcher, ~/.config/quickshell/quick-answers.json). Only a query that
// matches one of their patterns ever starts the script -- a plain search
// can't reach `request`'s timer.
QtObject {
    id: root
    readonly property string script: Quickshell.env("HOME") + "/.config/quickshell/scripts/quick-answer.py"

    // ── setting ──
    property FileView _settings: FileView {
        path: Quickshell.env("HOME") + "/.config/quickshell/quick-answers.json"
        watchChanges: true
        onFileChanged: reload()
        printErrors: false
    }
    readonly property bool online: { try { return JSON.parse(root._settings.text() || "{}").online !== false } catch (e) { return true } }
    function setOnline(on) { root._settings.setText(JSON.stringify({ online: on })) }

    // ── number formatting (Settings' Number Format) ──
    readonly property var numLocale: Qt.locale(LocaleNames.localeBase(LocaleNames.numberLocale) || "C")
    // Up to 6 significant digits (2 decimals at most from 1000 up),
    // trailing zeros dropped, in the locale's separators.
    function fmt(v, money) {
        if (!isFinite(v)) return String(v)
        const a = Math.abs(v)
        // Money: cents from 1 up, 4 significant digits below.
        let s = money && a >= 1 ? v.toFixed(2).replace(/\.?0+$/, "") : money ? String(parseFloat(v.toPrecision(4))) : a >= 1000 ? String(Math.round(v * 100) / 100) : String(parseFloat(v.toPrecision(6)))
        if (/e/.test(s)) return parseFloat(v.toPrecision(6)).toExponential().replace(".", root.numLocale.decimalPoint)
        const dec = s.indexOf(".") < 0 ? 0 : s.length - s.indexOf(".") - 1
        return Number(s).toLocaleString(root.numLocale, "f", dec)
    }
    // What Enter copies: the same number without the thousands separator,
    // so it pastes into a spreadsheet or a calculator as one number.
    function plain(s) { return s.split(root.numLocale.groupSeparator).join("") }
    // "1,5" and "1.5" both read as 1.5; a comma before exactly three digits
    // is a thousands separator only where the locale's point is a dot.
    function parseNum(s) {
        let t = s.replace(/[\s  ']/g, "")
        if (root.numLocale.decimalPoint === "." && /^\d{1,3}(,\d{3})+(\.\d+)?$/.test(t)) t = t.replace(/,/g, "")
        t = t.replace(",", ".")
        return /^[-+]?(\d+\.?\d*|\.\d+)$/.test(t) ? parseFloat(t) : NaN
    }
    readonly property string _num: "[-+]?(?:\\d{1,3}(?:[ \\u00a0\\u202f,]\\d{3})+|\\d+)(?:[.,]\\d+)?|[-+]?[.,]\\d+"

    // ── units ──
    // name: [dimension, factor to the dimension's base, display symbol,
    // aliases]. Plurals are tried by dropping a trailing "s"/"es".
    // Temperature is special-cased (offsets). Lower-case throughout, so
    // "MB" = megabyte; bits are spelled out (mbit, gbit).
    readonly property var _unitDefs: [
        ["length", 1e-9, "nm", ["nm", "nanometer", "nanometre"]],
        ["length", 1e-6, "µm", ["µm", "um", "micron", "micrometer", "micrometre"]],
        ["length", 0.001, "mm", ["mm", "millimeter", "millimetre", "мм"]],
        ["length", 0.01, "cm", ["cm", "centimeter", "centimetre", "см"]],
        ["length", 0.1, "dm", ["dm", "decimeter", "decimetre", "дм"]],
        ["length", 1, "m", ["m", "meter", "metre", "м"]],
        ["length", 1000, "km", ["km", "kilometer", "kilometre", "kms", "км"]],
        ["length", 0.0254, "in", ["in", "inch", "inches", "\"", "″"]],
        ["length", 0.3048, "ft", ["ft", "foot", "feet", "'", "′"]],
        ["length", 0.9144, "yd", ["yd", "yard"]],
        ["length", 1609.344, "mi", ["mi", "mile", "miles"]],
        ["length", 1852, "nmi", ["nmi", "nautical mile", "nautical miles"]],
        ["mass", 1e-6, "mg", ["mg", "milligram", "milligramme", "мг"]],
        ["mass", 0.001, "g", ["g", "gram", "gramme", "gr", "г"]],
        ["mass", 1, "kg", ["kg", "kilo", "kilogram", "kilogramme", "kilos", "кг"]],
        ["mass", 1000, "t", ["t", "tonne", "ton", "metric ton", "т"]],
        ["mass", 0.45359237, "lb", ["lb", "lbs", "pound"]],
        ["mass", 0.028349523125, "oz", ["oz", "ounce"]],
        ["mass", 6.35029318, "st", ["st", "stone"]],
        ["volume", 1e-6, "ml", ["ml", "milliliter", "millilitre", "cm3", "cc", "мл"]],
        ["volume", 1e-5, "cl", ["cl", "centiliter", "centilitre"]],
        ["volume", 1e-4, "dl", ["dl", "deciliter", "decilitre"]],
        ["volume", 0.001, "l", ["l", "liter", "litre", "ltr", "л"]],
        ["volume", 1, "m³", ["m3", "m³", "cubic meter", "cubic metre"]],
        ["volume", 0.003785411784, "gal", ["gal", "gallon", "us gallon"]],
        ["volume", 0.00454609, "UK gal", ["uk gal", "imperial gallon", "ukgal"]],
        ["volume", 0.000946352946, "qt", ["qt", "quart"]],
        ["volume", 0.000473176473, "pt", ["pt", "pint"]],
        ["volume", 0.0002365882365, "cups", ["cup"]],
        ["volume", 0.0000295735295625, "fl oz", ["fl oz", "floz", "fluid ounce"]],
        ["volume", 0.00001478676478125, "tbsp", ["tbsp", "tablespoon"]],
        ["volume", 0.00000492892159375, "tsp", ["tsp", "teaspoon"]],
        ["area", 1e-6, "mm²", ["mm2", "mm²", "sq mm"]],
        ["area", 1e-4, "cm²", ["cm2", "cm²", "sq cm"]],
        ["area", 1, "m²", ["m2", "m²", "sq m", "sqm", "square meter", "square metre"]],
        ["area", 1e4, "ha", ["ha", "hectare"]],
        ["area", 1e6, "km²", ["km2", "km²", "sq km", "square kilometer", "square kilometre"]],
        ["area", 0.00064516, "in²", ["in2", "in²", "sq in", "square inch", "square inches"]],
        ["area", 0.09290304, "ft²", ["ft2", "ft²", "sq ft", "sqft", "square foot", "square feet"]],
        ["area", 0.83612736, "yd²", ["yd2", "yd²", "sq yd", "square yard"]],
        ["area", 4046.8564224, "acres", ["acre", "ac"]],
        ["area", 2589988.110336, "mi²", ["mi2", "mi²", "sq mi", "square mile", "square miles"]],
        ["speed", 1, "m/s", ["m/s", "mps", "meters per second", "metres per second"]],
        ["speed", 1 / 3.6, "km/h", ["km/h", "kmh", "kph", "kmph", "km/hr", "км/год"]],
        ["speed", 0.44704, "mph", ["mph", "mi/h", "miles per hour"]],
        ["speed", 1852 / 3600, "kn", ["kn", "kt", "knot"]],
        ["speed", 0.3048, "ft/s", ["ft/s", "fps"]],
        ["data", 0.125, "bit", ["bit"]],
        ["data", 1, "B", ["b", "byte", "байт"]],
        ["data", 1e3, "KB", ["kb", "kilobyte", "кб"]],
        ["data", 1e6, "MB", ["mb", "megabyte", "мб"]],
        ["data", 1e9, "GB", ["gb", "gigabyte", "гб"]],
        ["data", 1e12, "TB", ["tb", "terabyte", "тб"]],
        ["data", 1e15, "PB", ["pb", "petabyte"]],
        ["data", 1024, "KiB", ["kib", "kibibyte"]],
        ["data", 1048576, "MiB", ["mib", "mebibyte"]],
        ["data", 1073741824, "GiB", ["gib", "gibibyte"]],
        ["data", 1099511627776, "TiB", ["tib", "tebibyte"]],
        ["data", 125, "kbit", ["kbit", "kilobit", "kbits"]],
        ["data", 125000, "Mbit", ["mbit", "megabit", "mbits"]],
        ["data", 125000000, "Gbit", ["gbit", "gigabit", "gbits"]],
        ["time", 0.001, "ms", ["ms", "millisecond", "msec"]],
        ["time", 1, "s", ["s", "sec", "second", "secs", "с", "сек"]],
        ["time", 60, "min", ["min", "minute", "mins", "m", "хв"]],
        ["time", 3600, "h", ["h", "hr", "hour", "hrs", "год"]],
        ["time", 86400, "days", ["d", "day", "дн"]],
        ["time", 604800, "weeks", ["w", "wk", "week"]],
        ["time", 2629746, "months", ["mo", "month"]],
        ["time", 31556952, "years", ["y", "yr", "year"]],
        ["temp", 0, "°C", ["c", "°c", "celsius", "centigrade", "degc", "degrees c", "degrees celsius"]],
        ["temp", 0, "°F", ["f", "°f", "fahrenheit", "degf", "degrees f", "degrees fahrenheit"]],
        ["temp", 0, "K", ["k", "kelvin", "kelvins"]]
    ]
    // alias -> [unit, ...]: "m" is both metres and minutes, decided by the
    // other side's dimension.
    readonly property var _units: {
        const map = {}
        for (const d of root._unitDefs)
            for (const a of d[3]) (map[a] = map[a] || []).push({ dim: d[0], f: d[1], sym: d[2] })
        return map
    }
    function lookupUnit(w) {
        const s = w.trim().toLowerCase().replace(/\.$/, "").replace(/^degrees?\s+/, "").replace(/\s+/g, " ")
        if (!s) return []
        if (root._units[s]) return root._units[s]
        if (/es$/.test(s) && root._units[s.slice(0, -2)]) return root._units[s.slice(0, -2)]
        if (/s$/.test(s) && root._units[s.slice(0, -1)]) return root._units[s.slice(0, -1)]
        return []
    }
    function toBase(u, v) {
        if (u.dim !== "temp") return v * u.f
        return u.sym === "°C" ? v + 273.15 : u.sym === "°F" ? (v - 32) * 5 / 9 + 273.15 : v
    }
    function fromBase(u, v) {
        if (u.dim !== "temp") return v / u.f
        return u.sym === "°C" ? v - 273.15 : u.sym === "°F" ? (v - 273.15) * 9 / 5 + 32 : v
    }
    // "5 km", "2h30m", "5ft 11in", "1h 20 min": parts of one dimension,
    // summed. Returns [{dim, base, text}] (one per dimension that fits all
    // parts), or [].
    function parseQuantity(text) {
        const re = new RegExp("^\\s*(" + root._num + ")\\s*([^\\d\\s+-][^\\d]*?)?\\s*(?=$|\\d|[-+]\\d)")
        let rest = text, parts = []
        while (rest.trim()) {
            const m = re.exec(rest)
            if (!m || !m[2]) return []
            const v = root.parseNum(m[1]), units = root.lookupUnit(m[2])
            if (isNaN(v) || !units.length) return []
            parts.push({ v: v, units: units })
            rest = rest.slice(m[0].length)
        }
        if (!parts.length) return []
        const out = []
        for (const dim of ["length", "mass", "volume", "area", "speed", "data", "time", "temp"]) {
            let base = 0, ok = true
            for (const p of parts) {
                const u = p.units.find(x => x.dim === dim)
                if (!u || (dim === "temp" && parts.length > 1)) { ok = false; break }
                base += root.toBase(u, p.v)
            }
            if (ok) out.push({ dim: dim, base: base })
        }
        return out
    }
    // Every way to cut "<quantity> <in|to|=|as|into|-> > <unit>" in two,
    // the last separator first ("10 in in cm", "5 ft to in").
    function splits(text) {
        // JS's \b is ASCII-only, so the Ukrainian ones need real spaces.
        const re = /\s*(?:\bin\b|\binto\b|\bto\b|\bas\b|=|->|→)\s*|\s+(?:в|у|на)\s+/gi
        const out = []
        let m
        while ((m = re.exec(text)) !== null) {
            if (m[0].length === 0) { re.lastIndex++; continue }
            out.unshift([text.slice(0, m.index), text.slice(m.index + m[0].length)])
        }
        return out
    }
    function convertUnits(text) {
        for (const [l, r] of root.splits(text)) {
            const targets = root.lookupUnit(r)
            if (!targets.length) continue
            for (const q of root.parseQuantity(l)) {
                const u = targets.find(t => t.dim === q.dim)
                if (!u) continue
                const v = root.fromBase(u, q.base)
                const s = root.fmt(v)
                return { type: "calc", kind: "unit", name: "= " + s + " " + u.sym, value: root.plain(s),
                         expression: l.trim() + " → " + u.sym,
                         details: [["Convert", l.trim()], ["Result", s + " " + u.sym]] }
            }
        }
        return null
    }

    // ── currency ──
    property FileView _rates: FileView {
        path: (Quickshell.env("XDG_CACHE_HOME") || Quickshell.env("HOME") + "/.cache") + "/sichos/fx-rates.json"
        watchChanges: true
        onFileChanged: reload()
        printErrors: false
    }
    readonly property var rates: { try { return JSON.parse(root._rates.text() || "null") } catch (e) { return null } }
    readonly property var _currencyAliases: ({
        "$": "USD", "us$": "USD", "dollar": "USD", "dollars": "USD", "bucks": "USD", "долар": "USD", "доларів": "USD", "долари": "USD",
        "€": "EUR", "euro": "EUR", "euros": "EUR", "євро": "EUR",
        "£": "GBP", "pound sterling": "GBP", "quid": "GBP", "фунт": "GBP",
        "₴": "UAH", "грн": "UAH", "гривня": "UAH", "гривень": "UAH", "гривні": "UAH", "hryvnia": "UAH", "hryvnias": "UAH", "uah": "UAH",
        "zł": "PLN", "zl": "PLN", "zloty": "PLN", "zlotys": "PLN", "złoty": "PLN", "злотий": "PLN", "злотих": "PLN",
        "¥": "JPY", "yen": "JPY", "円": "JPY", "yuan": "CNY", "rmb": "CNY", "₩": "KRW", "won": "KRW",
        "₹": "INR", "rupee": "INR", "rupees": "INR", "kč": "CZK", "kc": "CZK", "₺": "TRY", "lira": "TRY",
        "fr": "CHF", "franc": "CHF", "francs": "CHF", "c$": "CAD", "a$": "AUD", "₪": "ILS", "lei": "RON", "ft": "HUF", "forint": "HUF",
        "₿": "BTC"
    })
    // Without a cache yet, these are recognised so the first query can
    // fetch the rates; afterwards every code in the file is.
    readonly property var _commonCodes: ["USD", "EUR", "GBP", "UAH", "PLN", "JPY", "CNY", "CHF", "CAD", "AUD", "CZK", "SEK",
        "NOK", "DKK", "HUF", "RON", "TRY", "INR", "KRW", "ILS", "BGN", "GEL", "MDL", "KZT", "BRL", "MXN"]
    function currencyCode(w) {
        const s = w.trim().toLowerCase()
        if (!s) return ""
        if (root._currencyAliases[s]) return root._currencyAliases[s]
        const c = s.toUpperCase()
        if (!/^[A-Z]{3}$/.test(c)) return ""
        if (root.rates && root.rates.rates) return root.rates.rates[c] !== undefined ? c : ""
        return root._commonCodes.indexOf(c) >= 0 ? c : ""
    }
    // {amount, from, to, l} for "100 usd to uah", "50€ in zł", "$20 = грн".
    function parseCurrency(text) {
        const re = new RegExp("^\\s*([^\\d\\s.,+-]*)\\s*(" + root._num + ")\\s*([^\\d]*?)\\s*$")
        for (const [l, r] of root.splits(text)) {
            const to = root.currencyCode(r)
            if (!to) continue
            const m = re.exec(l)
            if (!m || (m[1] && m[3])) continue
            const from = root.currencyCode(m[1] || m[3] || "")
            const amount = root.parseNum(m[2])
            if (!from || isNaN(amount)) continue
            return { amount: amount, from: from, to: to, l: l.trim() }
        }
        return null
    }
    function rateDate() {
        if (!root.rates || !root.rates.date) return ""
        return new Date(root.rates.date * 1000).toLocaleDateString(Qt.locale(LocaleNames.localeBase(LocaleNames.dateLocale) || "C"), Locale.ShortFormat)
    }
    function currencyRow(c) {
        const base = { type: "calc", kind: "currency", expression: c.l + " → " + c.to }
        const r = root.rates && root.rates.rates
        if (!r || r[c.from] === undefined || r[c.to] === undefined) {
            const err = root.ratesError && !root.ratesBusy
            return Object.assign(base, { pending: true, value: "",
                name: err ? root.ratesError : "Fetching exchange rates…",
                details: [["Convert", c.l + " → " + c.to]] })
        }
        const v = c.amount / r[c.from] * r[c.to]
        const s = root.fmt(v, true)
        const one = root.fmt(r[c.to] / r[c.from])
        const stale = Date.now() / 1000 - (root.rates.fetched || 0) > 86400
        return Object.assign(base, {
            name: "= " + s + " " + c.to, value: root.plain(s),
            expression: c.l + " → " + c.to + "  ·  rates of " + root.rateDate() + (stale ? " (offline)" : ""),
            details: [["Convert", c.l], ["Result", s + " " + c.to], ["Rate", "1 " + c.from + " = " + one + " " + c.to],
                      ["Rates of", root.rateDate()], ["Source", root.rates.source || "open.er-api.com"]] })
    }
    property bool ratesBusy: false
    property string ratesError: ""
    property real _ratesTried: 0
    function ensureRates() {
        const fresh = root.rates && Date.now() / 1000 - (root.rates.fetched || 0) < 8 * 3600
        // One try per 10 minutes, so an offline machine isn't asked again
        // on every key press.
        if (fresh || root.ratesBusy || Date.now() - root._ratesTried < 600000) return
        root._ratesTried = Date.now()
        root.ratesBusy = true
        root._ratesProc.running = true
    }
    property Process _ratesProc: Process {
        command: ["python3", root.script, "rates"]
        stdout: StdioCollector {
            onStreamFinished: {
                try { const d = JSON.parse(text); root.ratesError = d.error || "" } catch (e) { root.ratesError = "Couldn't fetch exchange rates" }
            }
        }
        onExited: { root.ratesBusy = false; root._rates.reload() }
    }

    // ── translate / define ──
    readonly property var _langs: ({
        en: "English", uk: "Ukrainian", pl: "Polish", de: "German", fr: "French", es: "Spanish", it: "Italian",
        pt: "Portuguese", nl: "Dutch", cs: "Czech", sk: "Slovak", ru: "Russian", be: "Belarusian", ro: "Romanian",
        hu: "Hungarian", sv: "Swedish", no: "Norwegian", da: "Danish", fi: "Finnish", el: "Greek", tr: "Turkish",
        ka: "Georgian", ja: "Japanese", zh: "Chinese", ko: "Korean", ar: "Arabic", he: "Hebrew", hi: "Hindi", lt: "Lithuanian",
        lv: "Latvian", et: "Estonian", bg: "Bulgarian", hr: "Croatian", sr: "Serbian"
    })
    function langCode(w) {
        const s = w.trim().toLowerCase()
        if (s === "ua" || s === "українська" || s === "ukr") return "uk"
        if (s === "англійська" || s === "eng") return "en"
        if (root._langs[s]) return s
        for (const c in root._langs) if (root._langs[c].toLowerCase() === s) return c
        return ""
    }
    function langName(c) { return root._langs[c] || c }
    // {kind, key, args, label} for a translate/define query, else null.
    // Pure: no side effects, safe to call from a binding.
    function onlineQuery(text) {
        const t = text.trim()
        let m = /^(?:define|def|dict|meaning(?: of)?)\s+(\S.{0,40})$/i.exec(t)
        if (m) {
            const w = m[1].trim().replace(/[?!.]+$/, "")
            return { kind: "define", key: "define\u0001" + w.toLowerCase(), args: ["define", w], label: w }
        }
        let src = "auto", dst = "", body = ""
        m = /^([a-z]{2}|auto)\s*>\s*([a-z]{2})\s+(\S.*)$/i.exec(t)
        if (m && (m[1].toLowerCase() === "auto" || root.langCode(m[1])) && root.langCode(m[2])) {
            src = m[1].toLowerCase() === "auto" ? "auto" : root.langCode(m[1]); dst = root.langCode(m[2]); body = m[3]
        } else {
            m = /^(?:tr|translate|переклад)\s+(\S.*)$/i.exec(t)
            if (!m) return null
            body = m[1]
            const pair = /^([a-z]{2})\s*>\s*([a-z]{2})\s+(\S.*)$/i.exec(body)
            const tail = /^(.*\S)\s+(?:to|into|in|>|на)\s+(\S+)$/i.exec(body)
            if (pair && root.langCode(pair[1]) && root.langCode(pair[2])) {
                src = root.langCode(pair[1]); dst = root.langCode(pair[2]); body = pair[3]
            } else if (tail && root.langCode(tail[2])) {
                dst = root.langCode(tail[2]); body = tail[1]
            }
        }
        body = body.trim()
        if (!body || body.length > 500) return null
        // MyMemory's autodetect takes short Ukrainian for Russian
        // ("доброго ранку"): Cyrillic without ы э ъ ё is sent as Ukrainian.
        if (src === "auto" && /[\u0400-\u04ff]/.test(body) && !/[ыэъё]/i.test(body)) src = "uk"
        // No target: Cyrillic goes to English, anything else to the
        // system language (English if that's English).
        if (!dst) {
            const sys = (TimeRegion.lang || "en").slice(0, 2)
            dst = /[Ѐ-ӿ]/.test(body) ? (sys === "uk" ? "en" : sys) : (sys === "en" ? "uk" : sys)
            if (dst === "ru") dst = "en"
        }
        return { kind: "translate", key: ["tr", src, dst, body].join("\u0001"), args: ["translate", src, dst, body],
                 label: body, src: src, dst: dst }
    }

    // key -> parsed result ({error} or the script's JSON). Reassigned, not
    // mutated, so the launcher's `filtered` binding updates.
    property var results: ({})
    property string current: ""
    property var _wanted: null
    property var _running: null
    // Called by the launcher on every root-mode query change. Anything
    // that isn't a translate/define/currency query returns here without
    // touching the timer or the network.
    function request(text) {
        root.current = ""
        if (!root.online) return
        if (root.parseCurrency(text) && !root.convertUnits(text)) root.ensureRates()
        const q = root.onlineQuery(text)
        if (!q) { root._debounce.stop(); return }
        root.current = q.key
        if (root.results[q.key] && !root.results[q.key].error) return
        root._wanted = q
        root._debounce.restart()
    }
    property Timer _debounce: Timer {
        interval: 500
        onTriggered: root._startWanted()
    }
    function _startWanted() {
        if (!root._wanted || root._wanted.key !== root.current) return
        // Stopping and restarting a Process in one tick doesn't reliably
        // run it again: wait for the running one to exit.
        if (root._proc.running) return
        root._running = root._wanted
        root._wanted = null
        root._proc.command = ["python3", root.script].concat(root._running.args)
        root._proc.running = true
    }
    property Process _proc: Process {
        stdout: StdioCollector {
            onStreamFinished: {
                if (!root._running) return
                let d
                try { d = JSON.parse(text) } catch (e) { d = { error: "No answer" } }
                const next = Object.assign({}, root.results)
                next[root._running.key] = d
                root.results = next
            }
        }
        onExited: { root._running = null; root._startWanted() }
    }

    // The rows for Suggested (before the app results), each a launcher
    // "calc" row: name, expression (subtitle), value (what Enter copies),
    // details (the detail pane), pending (Enter does nothing yet).
    function rowsFor(text) {
        const t = text.trim()
        if (!t || t.length > 600) return []
        const unit = root.convertUnits(t)
        if (unit) return [unit]
        if (!root.online) return []
        const cur = root.parseCurrency(t)
        if (cur) return [root.currencyRow(cur)]
        const q = root.onlineQuery(t)
        if (!q) return []
        const d = root.results[q.key]
        if (q.kind === "translate") {
            const head = (q.src === "auto" ? (d && d.detected ? root.langName(d.detected) : "Auto") : root.langName(q.src)) + " → " + root.langName(q.dst)
            if (!d) return [{ type: "calc", kind: "translate", pending: true, name: "Translating…", value: "",
                              expression: head + "  ·  MyMemory", details: [["Text", q.label], ["To", root.langName(q.dst)]] }]
            if (d.error) return [{ type: "calc", kind: "translate", pending: true, name: d.error, value: "",
                                   expression: head + "  ·  MyMemory", details: [["Text", q.label]] }]
            return [{ type: "calc", kind: "translate", name: d.text, value: d.text, expression: head + "  ·  MyMemory",
                      details: [["From", q.label, true], ["Into", d.text, true], ["Languages", head], ["Source", "MyMemory"]] }]
        }
        if (!d) return [{ type: "calc", kind: "define", pending: true, name: "Looking up “" + q.label + "”…", value: "",
                          expression: "Definition", details: [["Word", q.label]] }]
        if (d.error) return [{ type: "calc", kind: "define", pending: true, name: d.error, value: "",
                               expression: "Definition", details: [["Word", q.label]] }]
        const first = d.meanings[0]
        const rows = [["Word", d.word + (d.phonetic ? "  " + d.phonetic : "")]]
        for (const m of d.meanings)
            for (let i = 0; i < Math.min(2, m.defs.length); i++) rows.push([i === 0 ? m.pos : "", m.defs[i], true])
        rows.push(["Source", d.lang === "uk" ? "Wiktionary, in English" : d.source])
        return [{ type: "calc", kind: "define", name: first.defs[0], value: first.defs[0], title: d.word,
                  expression: d.word + (d.phonetic ? " " + d.phonetic : "") + "  ·  " + first.pos + "  ·  " + d.source,
                  details: rows }]
    }
}
