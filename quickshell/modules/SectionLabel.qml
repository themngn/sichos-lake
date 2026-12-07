import QtQuick

// A section heading inside a card ("Networks", "Output"), shared with the
// launcher's rail and list group headings so the shell's sections read alike
// everywhere. Pro look: sentence case, 12px semibold in textMuted -- small
// caps in textDim got lost over busy wallpapers. Titles stay bold Inter at
// fontSize.
Text {
    color: Theme.textMuted
    font.family: Theme.uiFontFamily
    font.pixelSize: Theme.fontSize - 1
    font.weight: Font.DemiBold
    bottomPadding: 4
}
