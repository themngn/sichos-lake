import QtQuick
import Quickshell

// Memory use in percent, only while it is or just was high (over 90% within
// the last 15 seconds, see MemoryPressure.qml). A click opens btop, like the
// Controls card's RAM figure.
Pill {
    id: root
    visible: MemoryPressure.recentlyHigh

    readonly property color tint: MemoryPressure.high ? Theme.critical : Theme.text

    tooltipText: "Memory: " + MemoryPressure.usedGb.toFixed(1) + " / " + Math.round(MemoryPressure.totalGb) + " GB"
    onClicked: Quickshell.execDetached(["kitty", "--class", "btop", "-e", "btop"])

    BarIcon {
        // nf-fa-memory, a RAM stick: nf-md-memory is drawn as a chip and
        // reads as a CPU.
        glyph: "\u{efc5}"
        // Ink is 600 x 400 per 1000px (measured). Scaled to a bit under the
        // shared ink height, as it's solid and 1.5x wider than it is tall.
        pixelSize: Theme.barIconInkHeight * 0.9 * 1000 / 400
        color: root.tint
    }

    Text {
        anchors.verticalCenter: parent.verticalCenter
        text: Math.round(MemoryPressure.used * 100) + "%"
        font.family: Theme.fontFamily
        font.pixelSize: Theme.fontSize
        color: root.tint
    }
}
