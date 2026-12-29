import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Hyprland
import Quickshell.Widgets

// At the bottom of the Controls card (ControlsCard.qml): CPU / RAM / GPU /
// network with their recent history (SystemStats, which polls only while
// that card is open), then System Update's state. Five cells in one row
// when there's room for it, else three per row: at the card's 360px five were too narrow for the RAM figure. A stat opens btop (floated like
// SUPER+B); the update cell opens the System Update page in Controls.
// This replaced the Control Center's System and Updates tiles.
Item {
    id: ss
    property var updater: null
    property string screenName: ""
    // Cells as tall as the Controls footer's two pill rows (28 + gap +
    // 28) and padded like it, so the strip and the footer line up.
    readonly property real cellHeight: 28 * 2 + Theme.sectionSpacing
    readonly property int perRow: ss.width >= 600 ? 5 : 3
    readonly property int rowCount: Math.ceil((ss.cells.length + (ss.updater ? 1 : 0)) / ss.perRow)
    height: 1 + Theme.surfacePadding + ss.rowCount * ss.cellHeight + (ss.rowCount - 1) * 6 + Theme.surfacePadding

    function pct(v) { return Math.round(Math.max(0, v) * 100) + "%" }
    function btop() {
        ShellState.activePopup = ""
        Quickshell.execDetached(["kitty", "--class", "btop", "-e", "btop"])
    }
    readonly property var u: ss.updater
    readonly property string updateTitle: !ss.u ? "Updates"
        : ss.u.updating ? "Updating…"
        : ss.u.rebootNeeded ? "Restart needed"
        : ss.u.count === null ? (ss.u.checking ? "Checking…" : "Unknown")
        : ss.u.count === 0 ? "Up to date"
        : ss.u.count + (ss.u.count === 1 ? " update" : " updates")
    readonly property string updateSub: !ss.u ? ""
        : [ss.u.dnfCount ? ss.u.dnfCount + " dnf" : "", ss.u.flatpakCount ? ss.u.flatpakCount + " flatpak" : ""]
            .filter(t => t).join(" · ") || (ss.u.rebootNeeded ? "To finish the update" : "System")
    readonly property var cells: [
        { label: "CPU", value: ss.pct(SystemStats.cpu),
          extra: SystemStats.temp > 0 ? Math.round(SystemStats.temp) + "°C" : "", history: SystemStats.cpuHistory, max: 1 },
        { label: "RAM", value: SystemStats.ramUsedGb.toFixed(1) + " / " + Math.round(SystemStats.ramTotalGb) + " GB",
          extra: SystemStats.diskTotalGb > 0 ? "disk " + Math.round(SystemStats.diskUsedGb / SystemStats.diskTotalGb * 100) + "%" : "",
          history: SystemStats.ramHistory, max: 1 },
        { label: "GPU", value: ss.pct(SystemStats.gpu),
          extra: SystemStats.gpuTemp > 0 ? Math.round(SystemStats.gpuTemp) + "°C" : "", history: SystemStats.gpuHistory, max: 1,
          hide: SystemStats.gpu < 0 },
        { label: "Network", value: "↓" + SystemStats.rateText(SystemStats.netRx),
          extra: "↑" + SystemStats.rateText(SystemStats.netTx), history: SystemStats.netRxHistory, max: 0 }
    ].filter(c => !c.hide)

    Rectangle {
        width: parent.width
        height: 1
        color: Theme.separator
    }

    Flow {
        id: cellRow
        y: 1 + Theme.surfacePadding
        width: parent.width
        spacing: 6
        readonly property real cellWidth: Math.floor((width - spacing * (ss.perRow - 1)) / ss.perRow)

        // Keyed by index, not the array: `cells` is rebuilt on every
        // sample, and as a model that recreated every cell each time --
        // the graphs blinked through a blank canvas.
        Repeater {
            model: ss.cells.length
            delegate: Rectangle {
                id: cell
                required property int index
                readonly property var modelData: ss.cells[cell.index] || ({})
                width: cellRow.cellWidth
                height: ss.cellHeight
                radius: Theme.cardRadius
                color: cellArea.containsMouse ? Theme.hoverFill : "transparent"
                border.color: Theme.controlBorder
                border.width: 1
                Text {
                    id: cellLabel
                    x: 8
                    y: 7
                    text: cell.modelData.label || ""
                    font.family: Theme.uiFontFamily
                    font.pixelSize: Theme.fontSize - 3
                    font.bold: true
                    color: Theme.textDim
                }
                Text {
                    anchors.right: parent.right
                    anchors.rightMargin: 8
                    anchors.baseline: cellLabel.baseline
                    // Never into the label (a long upload rate did)
                    width: Math.min(implicitWidth, parent.width - cellLabel.x - cellLabel.width - 6 - 8)
                    elide: Text.ElideRight
                    text: cell.modelData.extra
                    font.family: Theme.uiFontFamily
                    font.pixelSize: Theme.fontSize - 3
                    color: Theme.textDim
                }
                Text {
                    x: 8
                    y: 21
                    width: parent.width - 16
                    elide: Text.ElideRight
                    text: cell.modelData.value
                    font.family: Theme.uiFontFamily
                    font.pixelSize: Theme.fontSize - 1
                    font.bold: true
                    color: Theme.text
                }
                MiniGraph {
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.bottom: parent.bottom
                    anchors.margins: 1
                    height: 26
                    history: cell.modelData.history
                    maxValue: cell.modelData.max
                    opacity: 0.8
                }
                MouseArea {
                    id: cellArea
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: ss.btop()
                }
            }
        }

        // System Update
        Rectangle {
            visible: !!ss.u
            // The rest of the last row: one cell wide it left a hole beside it
            readonly property int before: ss.cells.length % ss.perRow
            width: cellRow.width - before * (cellRow.cellWidth + cellRow.spacing)
            height: ss.cellHeight
            radius: Theme.cardRadius
            readonly property bool pending: !!ss.u && (ss.u.count > 0 || ss.u.rebootNeeded)
            color: updArea.containsMouse ? Theme.hoverFill : pending ? Theme.selectedFill : "transparent"
            border.color: Theme.controlBorder
            border.width: pending ? 0 : 1
            Text {
                id: updGlyph
                x: 8
                anchors.verticalCenter: parent.verticalCenter
                text: "\u{f06b0}" // nf-md-update
                font.family: Theme.fontFamily
                font.pixelSize: Theme.fontSize + 5
                color: Theme.textMuted
                opacity: ss.u && (ss.u.updating || ss.u.checking) ? 0.5 : 1
            }
            Column {
                anchors.left: updGlyph.right
                anchors.leftMargin: 8
                anchors.right: parent.right
                anchors.rightMargin: 6
                anchors.verticalCenter: parent.verticalCenter
                spacing: 1
                Text {
                    width: parent.width
                    elide: Text.ElideRight
                    text: ss.updateTitle
                    font.family: Theme.uiFontFamily
                    font.pixelSize: Theme.fontSize - 2
                    font.bold: true
                    color: Theme.text
                }
                Text {
                    width: parent.width
                    elide: Text.ElideRight
                    text: ss.updateSub
                    font.family: Theme.uiFontFamily
                    font.pixelSize: Theme.fontSize - 3
                    color: Theme.textDim
                }
            }
            MouseArea {
                id: updArea
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: {
                    ShellState.activePopupScreen = ss.screenName
                    ShellState.activePopup = "qs-update"
                }
            }
        }
    }
}
