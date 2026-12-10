import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Hyprland
import Quickshell.Widgets

// The selected day's events (GoogleCalendar.agenda: at least three,
// topped up from the following days, up to a month from today), one section per day -- "Today"
// holds only today's -- with the time on the left, Google agenda style.
// Its height is set by its card (TodayCard: the month grid's, beside it)
// and it lists as many rows as fit, scrolling past them, so a busier day
// never resizes the card; picking a day scrolls back to its top. Click = the event in Google Calendar; without
// a sign-in, one row that starts it (kitty, gcal.py auth).
Item {
    id: ag
    property string day: ""
    // MonthCalendar's, re-read on every open (so "Today" is right after midnight).
    property date today: new Date()
    readonly property string todayKey: GoogleCalendar.dayKey(ag.today)
    readonly property int rowHeight: 46
    readonly property int headerHeight: 24
    // As many rows as fit under two day headings, at least three (events
    // of the following days top it up).
    readonly property int rows: Math.max(3, Math.floor((ag.height - 2 * ag.headerHeight) / ag.rowHeight))
    // An empty selected day keeps its heading, with a "No events" row
    // (event: null), above the following days'.
    readonly property var items: {
        const a = GoogleCalendar.agenda(ag.day, ag.rows)
        return a.length > 0 && a[0].day !== ag.day ? [{ event: null, day: ag.day }].concat(a) : a
    }
    readonly property string timeFmt: TimeRegion.use24Hour ? "HH:mm" : "h:mm AP"
    readonly property int timeWidth: TimeRegion.use24Hour ? 48 : 70
    implicitHeight: 3 * ag.rowHeight + 2 * ag.headerHeight
    onDayChanged: list.positionViewAtBeginning()

    function _date(key) {
        const [y, m, d] = key.split("-").map(Number)
        return new Date(y, m - 1, d)
    }
    function dayName(key) {
        const t = ag._date(ag.todayKey), d = ag._date(key)
        const diff = Math.round((d - t) / 86400000)
        if (diff === 0) return "Today"
        if (diff === 1) return "Tomorrow"
        if (diff === -1) return "Yesterday"
        return Qt.formatDate(d, diff > 1 && diff < 7 ? "dddd" : "ddd d MMM")
    }
    function daysFromToday(key) { return Math.round((ag._date(key) - ag._date(ag.todayKey)) / 86400000) }
    // The day listed before `key` ("" for the first one).
    function prevDay(key) {
        const i = ag.items.findIndex(it => it.day === key)
        return i > 0 ? ag.items[i - 1].day : ""
    }
    // Monday-based week start, as a day count (for "same week?").
    function weekOf(key) {
        const d = ag._date(key)
        return Math.round((d - 86400000 * ((d.getDay() + 6) % 7)) / 86400000)
    }
    // Distance chip beside a heading: none for today/tomorrow (the
    // name says it), then days, weeks past a fortnight.
    function distance(key) {
        const n = ag.daysFromToday(key)
        if (n < 2) return ""
        return n < 14 ? "in " + n + "d" : "in " + Math.round(n / 7) + "w"
    }
    // [first line, second line] of the time column.
    function timeLines(e, key) {
        if (e.allDay) return ["All day", ""]
        const s = new Date(e.start), en = new Date(e.end)
        // Listed on a day after it started (a multi-day event selected mid-way).
        if (GoogleCalendar.dayKey(s) !== key) return ["Until", Qt.formatTime(en, ag.timeFmt)]
        return [Qt.formatTime(s, ag.timeFmt), Qt.formatTime(en, ag.timeFmt)]
    }

    // No events to show: sign-in, loading, error or an empty stretch.
    Column {
        visible: ag.items.length === 0
        width: parent.width
        SectionLabel {
            height: ag.headerHeight
            verticalAlignment: Text.AlignVCenter
            bottomPadding: 0
            text: ag.dayName(ag.day)
        }
        Rectangle {
            id: connectRow
            readonly property bool canConnect: GoogleCalendar.status === "needsAuth"
            width: parent.width
            height: ag.rowHeight
            radius: Theme.controlRadius
            color: canConnect && connectArea.containsMouse ? Theme.hoverFill : "transparent"
            border.color: Theme.controlBorder
            border.width: canConnect ? 1 : 0
            Text {
                anchors.verticalCenter: parent.verticalCenter
                x: connectRow.canConnect ? 12 : 0
                text: connectRow.canConnect ? "Connect Google Calendar"
                    : GoogleCalendar.status === "loading" ? "Loading events…"
                    : GoogleCalendar.status === "error" ? "Calendar unavailable"
                    : "No upcoming events"
                font.family: Theme.uiFontFamily
                font.pixelSize: Theme.fontSize - 1
                font.bold: connectRow.canConnect
                color: connectRow.canConnect ? Theme.text : Theme.textDim
            }
            MouseArea {
                id: connectArea
                anchors.fill: parent
                enabled: connectRow.canConnect
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: {
                    GoogleCalendar.connect()
                    ShellState.activePopup = ""
                }
            }
        }
    }

    ListView {
        id: list
        anchors.fill: parent
        clip: true
        interactive: contentHeight > height
        boundsBehavior: Flickable.StopAtBounds
        model: ag.items
        section.property: "day"
        // Fewer events than rows: say where the list stops (a month out,
        // GoogleCalendar.agenda), so the space under it reads as "nothing
        // else", not as still loading.
        footer: Text {
            readonly property date limit: new Date(ag.today.getFullYear(), ag.today.getMonth() + 1, ag.today.getDate())
            visible: GoogleCalendar.connected && ag.items.length > 0 && ag.items.length < ag.rows
            width: ListView.view ? ListView.view.width : 0
            height: visible ? implicitHeight + 14 : 0
            topPadding: 14
            leftPadding: ag.timeWidth
            text: "Nothing else until " + Qt.formatDate(limit, "d MMM")
            font.family: Theme.uiFontFamily
            font.pixelSize: Theme.fontSize - 2
            color: Theme.textDim
        }
        // Day heading with visual distance cues instead of more words:
        // a gap rule above it when days are skipped (dotted = later the
        // same week, solid = a later week), and a small "in 8d" chip --
        // tinted within the week, just outlined further out.
        section.delegate: Item {
            id: sec
            required property string section
            readonly property string prev: ag.prevDay(sec.section)
            readonly property int skipped: sec.prev === "" ? 0 : ag.daysFromToday(sec.section) - ag.daysFromToday(sec.prev) - 1
            readonly property bool newWeek: sec.prev !== "" && ag.weekOf(sec.prev) !== ag.weekOf(sec.section)
            readonly property int gapHeight: sec.skipped > 0 ? 12 : 0
            readonly property int n: ag.daysFromToday(sec.section)
            width: ListView.view.width
            height: ag.headerHeight + sec.gapHeight

            // Gap rule: solid across a week boundary, dotted inside one.
            Rectangle {
                visible: sec.skipped > 0 && sec.newWeek
                y: sec.gapHeight / 2
                width: parent.width
                height: 1
                color: Theme.separator
            }
            Row {
                visible: sec.skipped > 0 && !sec.newWeek
                y: sec.gapHeight / 2
                spacing: 4
                Repeater {
                    model: Math.floor(sec.width / 6)
                    Rectangle { width: 2; height: 1; color: Theme.controlBorder }
                }
            }

            Row {
                y: sec.gapHeight
                height: ag.headerHeight
                spacing: 8
                SectionLabel {
                    anchors.verticalCenter: parent.verticalCenter
                    bottomPadding: 0
                    text: ag.dayName(sec.section)
                    color: sec.n === 0 ? Theme.accent : Theme.textMuted
                }
                Rectangle {
                    readonly property string label: ag.distance(sec.section)
                    visible: label !== ""
                    anchors.verticalCenter: parent.verticalCenter
                    width: chipText.implicitWidth + 12
                    height: 16
                    radius: 8
                    color: sec.n < 7 ? Theme.selectedFill : "transparent"
                    border.color: Theme.controlBorder
                    border.width: sec.n < 7 ? 0 : 1
                    Text {
                        id: chipText
                        anchors.centerIn: parent
                        text: parent.label
                        font.family: Theme.uiFontFamily
                        font.pixelSize: Theme.fontSize - 3
                        font.weight: Font.DemiBold
                        font.features: { "tnum": 1 }
                        color: sec.n < 7 ? Theme.text : Theme.textDim
                    }
                }
            }
        }
        delegate: Rectangle {
            id: evRow
            required property var modelData
            readonly property var e: modelData.event
            readonly property var when: evRow.e ? ag.timeLines(evRow.e, evRow.modelData.day) : ["", ""]
            width: ListView.view.width
            height: ag.rowHeight
            radius: Theme.controlRadius
            color: evArea.containsMouse && evRow.e ? Theme.hoverFill : "transparent"

            Text {
                visible: !evRow.e
                x: 4
                anchors.verticalCenter: parent.verticalCenter
                text: "No events"
                font.family: Theme.uiFontFamily
                font.pixelSize: Theme.fontSize - 1
                color: Theme.textDim
            }
            Column {
                id: timeCol
                visible: !!evRow.e
                x: 4
                width: ag.timeWidth
                anchors.verticalCenter: parent.verticalCenter
                spacing: 1
                Text {
                    text: evRow.when[0]
                    font.family: Theme.uiFontFamily
                    font.pixelSize: Theme.fontSize - 1
                    font.features: { "tnum": 1 }
                    color: Theme.textMuted
                }
                Text {
                    visible: text !== ""
                    text: evRow.when[1]
                    font.family: Theme.uiFontFamily
                    font.pixelSize: Theme.fontSize - 2
                    font.features: { "tnum": 1 }
                    color: Theme.textDim
                }
            }
            Rectangle {
                id: bar
                anchors.left: timeCol.right
                anchors.leftMargin: 6
                anchors.verticalCenter: parent.verticalCenter
                width: 3
                height: parent.height - 12
                radius: 1.5
                visible: !!evRow.e
                color: evRow.e && evRow.e.color ? evRow.e.color : Theme.accent
            }
            Column {
                visible: !!evRow.e
                anchors.left: bar.right
                anchors.leftMargin: 10
                anchors.right: parent.right
                anchors.rightMargin: 6
                anchors.verticalCenter: parent.verticalCenter
                spacing: 1
                Text {
                    width: parent.width
                    text: evRow.e ? evRow.e.title : ""
                    elide: Text.ElideRight
                    font.family: Theme.uiFontFamily
                    font.pixelSize: Theme.fontSize
                    font.weight: Font.DemiBold
                    color: Theme.text
                }
                Text {
                    visible: text !== ""
                    width: parent.width
                    text: evRow.e ? evRow.e.location : ""
                    elide: Text.ElideRight
                    font.family: Theme.uiFontFamily
                    font.pixelSize: Theme.fontSize - 2
                    color: Theme.textDim
                }
            }
            MouseArea {
                id: evArea
                anchors.fill: parent
                enabled: !!evRow.e
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: {
                    GoogleCalendar.open(evRow.e)
                    ShellState.activePopup = ""
                }
            }
        }
    }

    // Over the first heading's right end, staying put while the list
    // scrolls: "offline" when showing cached events, and fetch now (the
    // singleton also polls every 5 min, and on open if the last answer
    // is over 2 min old), spinning while gcal.py runs. Hidden before a
    // sign-in -- the Connect row is the action then.
    Row {
        anchors.right: parent.right
        height: ag.headerHeight
        spacing: 6
        visible: GoogleCalendar.status !== "needsAuth"
        Text {
            visible: GoogleCalendar.stale
            anchors.verticalCenter: parent.verticalCenter
            text: "offline"
            font.family: Theme.uiFontFamily
            font.pixelSize: Theme.fontSize - 3
            color: Theme.textDim
        }
        Rectangle {
            anchors.verticalCenter: parent.verticalCenter
            width: 24
            height: 24
            radius: Theme.controlRadius
            color: refreshArea.containsMouse ? Theme.hoverFill : "transparent"
            Text {
                anchors.centerIn: parent
                text: "\u{f0450}" // md-refresh
                font.family: Theme.fontFamily
                font.pixelSize: Theme.fontSize + 1
                color: refreshArea.containsMouse ? Theme.text : Theme.textDim
                RotationAnimation on rotation {
                    running: GoogleCalendar.busy
                    loops: Animation.Infinite
                    from: 0
                    to: 360
                    duration: 900
                    // Finish the turn instead of freezing mid-way.
                    alwaysRunToEnd: true
                }
            }
            MouseArea {
                id: refreshArea
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: GoogleCalendar.refresh()
            }
        }
    }
}
