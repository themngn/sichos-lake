import QtQuick

// PageRow for the Settings app: the nearly solid Theme.settingsFill, so rows
// stay readable on the window's see-through terminal-coloured background.
// A row holding a Switch (and nothing to open) toggles it from anywhere on
// the row, like every other desktop's settings -- the switch alone was a
// 36px target on a 680px row.
PageRow {
    id: sr
    solid: true
    Component.onCompleted: {
        if (sr.toggles) return
        for (let i = 0; i < sr.trailing.length; i++)
            if (sr.trailing[i] && sr.trailing[i].isSwitch) { sr.toggles = sr.trailing[i]; break }
        // The row's title names its switch for assistive technology.
        if (sr.toggles && sr.toggles.name === "") sr.toggles.name = Qt.binding(() => sr.title)
    }
}
