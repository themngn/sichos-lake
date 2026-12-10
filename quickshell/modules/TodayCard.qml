import QtQuick

// The split hub's Today card, dropping from the clock: the month calendar
// with Google Calendar dots and, beside it, the selected day's agenda
// (GoogleCalendar, scripts/gcal.py -- see AgendaSection), as tall as the
// grid. Side by side and larger than when both were stacked in the hub's
// Today column, which was what kept them small.
MorphContent {
    id: root

    property string screenName: ""
    readonly property int calendarWidth: 420
    readonly property int agendaWidth: 340
    readonly property int gap: 20
    readonly property int contentWidth: root.calendarWidth + 2 * root.gap + 1 + root.agendaWidth

    shown: ShellState.activePopup === "hub-today" && ShellState.activePopupScreen === root.screenName

    implicitWidth: root.contentWidth + 2 * Theme.surfacePadding
    implicitHeight: row.implicitHeight + 2 * Theme.surfacePadding

    // Swallows clicks on the card's empty areas.
    MouseArea { anchors.fill: parent }

    Row {
        id: row
        x: Theme.surfacePadding
        y: Theme.surfacePadding
        spacing: root.gap

        MonthCalendar { id: monthCal; width: root.calendarWidth; open: root.shown }
        Rectangle {
            width: 1
            height: monthCal.height
            color: Theme.separator
        }
        AgendaSection {
            width: root.agendaWidth
            height: monthCal.height
            day: monthCal.selectedKey
            today: monthCal.today
        }
    }
}
