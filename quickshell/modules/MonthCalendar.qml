import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Hyprland
import Quickshell.Widgets

// Month grid, Monday first, always six rows (so its height never
// changes from month to month), each row led by its ISO week number. The month name returns to today. Sized
// for its own card (TodayCard), beside the agenda: it was smaller while
// it shared the hub's Today column.
Column {
    id: cal
    spacing: 6

    property date today: new Date()
    property date viewDate: new Date()
    // The agenda's day (GoogleCalendar.dayKey); clicking a day picks it.
    property string selectedKey: GoogleCalendar.dayKey(new Date())
    // Bound to its card's `shown` (TodayCard): back to the current month (and today) on
    // every open, and fresh events if the last fetch is a while ago.
    property bool open: false
    onOpenChanged: {
        if (!cal.open) return
        cal.today = new Date()
        cal.viewDate = new Date()
        cal.selectedKey = GoogleCalendar.dayKey(cal.today)
        GoogleCalendar.refreshIfStale()
    }
    function shift(delta) {
        cal.viewDate = new Date(cal.viewDate.getFullYear(), cal.viewDate.getMonth() + delta, 1)
    }
    // ISO 8601 week of the given Monday: the week belongs to the year its
    // Thursday falls in. Counted on UTC dates so a DST change can't shave
    // an hour off a 7-day step and floor it into the week before.
    function isoWeek(monday) {
        const thu = Date.UTC(monday.getFullYear(), monday.getMonth(), monday.getDate() + 3)
        const jan1 = Date.UTC(new Date(thu).getUTCFullYear(), 0, 1)
        return 1 + Math.floor((thu - jan1) / 86400000 / 7)
    }
    readonly property real weekColumnWidth: 30
    readonly property bool isCurrentMonth: cal.viewDate.getFullYear() === cal.today.getFullYear()
        && cal.viewDate.getMonth() === cal.today.getMonth()
    // 42 cells: {day, key, inMonth, weekend, isToday, events}
    readonly property var cells: {
        const y = cal.viewDate.getFullYear(), m = cal.viewDate.getMonth()
        const lead = (new Date(y, m, 1).getDay() + 6) % 7
        const out = []
        for (let i = 0; i < 42; i++) {
            const d = new Date(y, m, 1 - lead + i)
            const key = GoogleCalendar.dayKey(d)
            out.push({
                day: d.getDate(),
                key: key,
                events: GoogleCalendar.eventsOn(key),
                inMonth: d.getMonth() === m,
                weekend: i % 7 >= 5,
                isToday: d.getFullYear() === cal.today.getFullYear() && d.getMonth() === cal.today.getMonth()
                    && d.getDate() === cal.today.getDate()
            })
        }
        return out
    }

    Item {
        width: parent.width
        height: 34
        Row {
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
            spacing: 8
            Text {
                id: monthName
                text: Qt.locale().standaloneMonthName(cal.viewDate.getMonth())
                font.family: Theme.uiFontFamily
                font.pixelSize: Theme.fontSize + 11
                font.weight: Font.DemiBold
                color: monthArea.containsMouse && !cal.isCurrentMonth ? Theme.accentHover : Theme.text
                MouseArea {
                    id: monthArea
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: cal.isCurrentMonth ? Qt.ArrowCursor : Qt.PointingHandCursor
                    onClicked: {
                        cal.today = new Date()
                        cal.viewDate = new Date()
                        cal.selectedKey = GoogleCalendar.dayKey(cal.today)
                    }
                }
            }
            Text {
                anchors.baseline: monthName.baseline
                text: cal.viewDate.getFullYear()
                font.family: Theme.uiFontFamily
                font.pixelSize: Theme.fontSize - 1
                color: Theme.textDim
            }
        }
        Row {
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            spacing: 2
            Repeater {
                model: [{ glyph: "\u{f0141}", delta: -1 }, { glyph: "\u{f0142}", delta: 1 }] // chevron_left / _right
                delegate: Rectangle {
                    id: navButton
                    required property var modelData
                    width: 30
                    height: 30
                    radius: Theme.controlRadius
                    color: navArea.containsMouse ? Theme.hoverFill : "transparent"
                    Accessible.role: Accessible.Button
                    Accessible.name: navButton.modelData.delta < 0 ? "Previous month" : "Next month"
                    Accessible.onPressAction: cal.shift(navButton.modelData.delta)
                    Text {
                        anchors.centerIn: parent
                        text: navButton.modelData.glyph
                        font.family: Theme.fontFamily
                        font.pixelSize: Theme.fontSize + 3
                        color: Theme.textMuted
                    }
                    MouseArea {
                        id: navArea
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: cal.shift(navButton.modelData.delta)
                    }
                }
            }
        }
    }

    Row {
        // Week numbers, one per grid row, on the same row heights as the grid.
        Column {
            width: cal.weekColumnWidth
            spacing: 2
            Item { width: 1; height: 24 }
            Repeater {
                model: 6
                delegate: Text {
                    required property int index
                    readonly property var monday: {
                        const c = cal.cells[index * 7]
                        const p = c.key.split("-")
                        return new Date(+p[0], +p[1] - 1, +p[2])
                    }
                    width: parent.width
                    height: 44
                    horizontalAlignment: Text.AlignLeft
                    verticalAlignment: Text.AlignVCenter
                    text: cal.isoWeek(monday)
                    font.family: Theme.uiFontFamily
                    font.pixelSize: Theme.fontSize - 3
                    color: Theme.textDim
                }
            }
        }
        Grid {
            columns: 7
            rowSpacing: 2
            readonly property real cellWidth: Math.floor((cal.width - cal.weekColumnWidth) / 7)

            Repeater {
                model: ["Mo", "Tu", "We", "Th", "Fr", "Sa", "Su"]
                delegate: Text {
                    required property string modelData
                    width: parent.cellWidth
                    height: 24
                    horizontalAlignment: Text.AlignHCenter
                    verticalAlignment: Text.AlignVCenter
                    text: modelData
                    font.family: Theme.uiFontFamily
                    font.pixelSize: Theme.fontSize - 2
                    font.bold: true
                    color: Theme.textDim
                }
            }
            Repeater {
                model: cal.cells
                delegate: Item {
                    id: dayCell
                    required property var modelData
                    width: parent.cellWidth
                    height: 44
                    readonly property bool selected: dayCell.modelData.key === cal.selectedKey
                    Accessible.role: Accessible.Button
                    Accessible.name: dayCell.modelData.key + (dayCell.modelData.isToday ? ", today" : "")
                        + (dayCell.modelData.events.length ? ", " + dayCell.modelData.events.length
                            + (dayCell.modelData.events.length === 1 ? " event" : " events") : "")
                    Accessible.selected: dayCell.selected
                    Accessible.onPressAction: cal.selectedKey = dayCell.modelData.key
                    Rectangle {
                        anchors.centerIn: parent
                        width: 46
                        height: 40
                        radius: Theme.controlRadius
                        color: dayCell.modelData.isToday ? Theme.activeFill
                            : dayCell.selected ? Theme.selectedFill
                            : dayArea.containsMouse ? Theme.hoverFill : "transparent"
                    }
                    // Up to three dots, one per event, in the event's colour
                    // (on today's accent cell, plain text colour).
                    Row {
                        anchors.horizontalCenter: parent.horizontalCenter
                        anchors.bottom: parent.bottom
                        anchors.bottomMargin: 6
                        spacing: 3
                        Repeater {
                            model: dayCell.modelData.events.slice(0, 3)
                            delegate: Rectangle {
                                required property var modelData
                                width: 5
                                height: 5
                                radius: 2.5
                                color: dayCell.modelData.isToday ? Theme.activeText
                                    : (modelData.color || Theme.accent)
                                opacity: dayCell.modelData.inMonth ? 1 : 0.4
                            }
                        }
                    }
                    Text {
                        anchors.centerIn: parent
                        text: dayCell.modelData.day
                        font.family: Theme.uiFontFamily
                        font.pixelSize: Theme.fontSize + 1
                        font.bold: dayCell.modelData.isToday
                        color: dayCell.modelData.isToday ? Theme.activeText
                            : !dayCell.modelData.inMonth ? Qt.rgba(1, 1, 1, 0.22)
                            : dayCell.modelData.weekend ? Theme.textMuted : Theme.text
                    }
                    MouseArea {
                        id: dayArea
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: cal.selectedKey = dayCell.modelData.key
                    }
                }
            }
        }
    }
}
