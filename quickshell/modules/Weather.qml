pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

// Current conditions and forecast, from weather.py (auto-detected location
// via IP geolocation, no config/API key needed). Polls infrequently. Read by
// the bar's WeatherButton and the Weather card (WeatherSection). Once a
// hidden bar pill per screen -- with its own hover popup, which the Weather
// card replaced -- now one poll for every screen.
Singleton {
    id: root

    property var tempC: null
    property var code: null
    property bool isDay: true
    property string city: ""
    property var feelsLikeC: null
    property var humidity: null
    property var windKph: null
    property var hourly: []
    property var daily: []
    readonly property bool haveData: root.tempC !== null

    // WMO weather codes (Open-Meteo's `weather_code`) mapped to Weather
    // Icons glyphs already confirmed present in this build of JetBrainsMono
    // Nerd Font Mono.
    function iconFor(code, isDay) {
        if (code === 0) return isDay ? "" : ""
        if (code === 1 || code === 2) return isDay ? "" : ""
        if (code === 3) return ""
        if (code === 45 || code === 48) return ""
        if ([51, 53, 55, 56, 57, 61, 63, 65, 66, 67, 80, 81, 82].indexOf(code) !== -1) {
            return isDay ? "" : ""
        }
        if ([71, 73, 75, 77, 85, 86].indexOf(code) !== -1) return ""
        if ([95, 96, 99].indexOf(code) !== -1) return ""
        return ""
    }

    function _applyData(data) {
        if (data.tempC === undefined || data.tempC === null) return false
        root.tempC = data.tempC
        root.code = data.code
        root.isDay = data.isDay
        root.city = data.city
        root.feelsLikeC = data.feelsLikeC !== undefined ? data.feelsLikeC : null
        root.humidity = data.humidity !== undefined ? data.humidity : null
        root.windKph = data.windKph !== undefined ? data.windKph : null
        root.hourly = data.hourly || []
        root.daily = data.daily || []
        return true
    }

    // weather.py re-runs from scratch on every quickshell (re)start with no
    // memory of its own, so without this the weather goes blank for however
    // long the two network calls take. weather.py maintains this same file
    // as its own on-disk cache (mirroring exactly what it last emitted), so
    // reading it here shows the last known reading on the very first frame;
    // the Process below then overwrites it with a fresh poll shortly after.
    FileView {
        id: cacheFile
        path: Quickshell.env("HOME") + "/.config/quickshell/weather-cache.json"
        printErrors: false
        onLoaded: {
            try {
                root._applyData(JSON.parse(text()))
            } catch (e) { /* no cache yet -- stays blank until the process finishes */ }
        }
    }

    Process {
        id: weatherProc
        command: ["python3", Quickshell.env("HOME") + "/.config/quickshell/scripts/weather.py"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    if (!root._applyData(JSON.parse(text)))
                        root.tempC = null
                } catch (e) {
                    root.tempC = null
                }
            }
        }
    }

    Timer {
        interval: 900000 // 15 min
        running: true
        repeat: true
        triggeredOnStart: true
        onTriggered: weatherProc.running = true
    }

    // Short description of a WMO code, for the hero line under the
    // temperature (same grouping as iconFor, a bit finer for intensity).
    function textFor(code) {
        if (code === 0) return "Clear"
        if (code === 1) return "Mostly clear"
        if (code === 2) return "Partly cloudy"
        if (code === 3) return "Overcast"
        if (code === 45 || code === 48) return "Fog"
        if ([51, 53, 55].indexOf(code) !== -1) return "Drizzle"
        if ([56, 57, 66, 67].indexOf(code) !== -1) return "Freezing rain"
        if (code === 61 || code === 80) return "Light rain"
        if (code === 63 || code === 81) return "Rain"
        if (code === 65 || code === 82) return "Heavy rain"
        if ([71, 73, 75, 77, 85, 86].indexOf(code) !== -1) return "Snow"
        if ([95, 96, 99].indexOf(code) !== -1) return "Thunderstorm"
        return ""
    }

    // Week-wide temperature span: every day's range bar is laid out on this
    // shared scale, so the bars line up and read against each other.
    readonly property real weekMin: root.daily.length
        ? Math.min.apply(null, root.daily.map(d => d.tempMin)) : 0
    readonly property real weekMax: root.daily.length
        ? Math.max.apply(null, root.daily.map(d => d.tempMax)) : 1
    readonly property var today: root.daily.length ? root.daily[0] : null
}
