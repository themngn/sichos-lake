import QtQuick

// The split hub's Today card, dropping from the clock: the month calendar
// with Google Calendar dots and the selected day's agenda (GoogleCalendar,
// scripts/gcal.py -- see AgendaSection). The weather that used to sit under
// it is its own card now (WeatherCard), so the agenda keeps its fixed three
// rows and the card one size.
MorphContent {
    id: root

    property string screenName: ""
    readonly property int contentWidth: 392

    shown: ShellState.activePopup === "hub-today" && ShellState.activePopupScreen === root.screenName

    implicitWidth: root.contentWidth + 2 * Theme.surfacePadding
    implicitHeight: col.implicitHeight + 2 * Theme.surfacePadding

    // Swallows clicks on the card's empty areas.
    MouseArea { anchors.fill: parent }

    Column {
        id: col
        x: Theme.surfacePadding
        y: Theme.surfacePadding
        width: root.contentWidth
        spacing: Theme.sectionSpacing + 4

        MonthCalendar { id: monthCal; width: parent.width; open: root.shown }
        AgendaSection { width: parent.width; day: monthCal.selectedKey; today: monthCal.today }
    }
}
