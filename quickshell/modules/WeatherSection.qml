import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Hyprland
import Quickshell.Widgets

// Now / the next hours / the next days, from the bar's Weather pill.
// Pro look: one compact row (now, condition, high/low); a click on it
// opens the details -- feels/wind/humidity, the next eight hours, five
// days -- underneath. The Today column's height doesn't change either
// way: `reserveExtra` is what the closed state frees, handed to the
// agenda above so it lists more instead (the card keeps one size).
Column {
    id: ws
    property var weather: null
    property bool expanded: false
    // The weather glyphs are wide: the Mono Nerd Font squeezes them into
    // one cell (about half size, however big the font); the proportional
    // one draws them full width.
    readonly property string iconFont: "JetBrainsMono Nerd Font"
    readonly property bool ready: !!ws.weather && ws.weather.haveData
    readonly property real expandedHeight: header.height + detailsContent.implicitHeight + 14
    readonly property real reserveExtra: ws.ready ? Math.max(0, ws.expandedHeight - header.height - details.height) : 0

    Text {
        visible: !ws.ready
        text: "Weather unavailable"
        font.family: Theme.uiFontFamily
        font.pixelSize: Theme.fontSize - 1
        color: Theme.textDim
    }

    // Now -- the whole row toggles the details.
    Item {
        id: header
        visible: ws.ready
        width: parent.width
        height: 52
        Rectangle {
            anchors.fill: parent
            radius: Theme.tileRadius
            color: headArea.containsMouse ? Theme.hoverFill : "transparent"
        }
        Text {
            id: nowIcon
            // Centred in the first hourly column, over the first hour
            // and "Today" (the forecast rows' grid, below).
            width: ws.width / 8
            horizontalAlignment: Text.AlignHCenter
            anchors.verticalCenter: parent.verticalCenter
            text: ws.ready ? ws.weather.iconFor(ws.weather.code, ws.weather.isDay) : ""
            font.family: ws.iconFont
            font.pixelSize: Theme.fontSize + 17
            color: Theme.textMuted
        }
        Text {
            id: nowTemp
            anchors.left: nowIcon.right
            anchors.leftMargin: 6
            anchors.verticalCenter: parent.verticalCenter
            text: ws.ready ? Math.round(ws.weather.tempC) + "°" : ""
            font.family: Theme.uiFontFamily
            font.pixelSize: Theme.fontSize + 13
            font.weight: Font.Light
            color: Theme.text
        }
        Column {
            anchors.left: nowTemp.right
            anchors.leftMargin: 12
            anchors.right: chevron.left
            anchors.rightMargin: 8
            anchors.verticalCenter: parent.verticalCenter
            spacing: 2
            Text {
                width: parent.width
                elide: Text.ElideRight
                text: ws.ready ? [ws.weather.textFor(ws.weather.code), ws.weather.city].filter(x => !!x).join(" · ") : ""
                font.family: Theme.uiFontFamily
                font.pixelSize: Theme.fontSize - 1
                font.bold: true
                color: Theme.text
            }
            Text {
                readonly property var t: ws.ready ? ws.weather.today : null
                text: t ? "H " + Math.round(t.tempMax) + "°  L " + Math.round(t.tempMin) + "°" : ""
                font.family: Theme.uiFontFamily
                font.pixelSize: Theme.fontSize - 2
                color: Theme.textMuted
            }
        }
        Text {
            id: chevron
            anchors.right: parent.right
            anchors.rightMargin: 10
            anchors.verticalCenter: parent.verticalCenter
            text: ws.expanded ? "\u{f0143}" : "\u{f0140}" // nf-md-chevron_up / _down
            font.family: Theme.fontFamily
            font.pixelSize: Theme.fontSize + 3
            color: headArea.containsMouse ? Theme.text : Theme.textMuted
        }
        MouseArea {
            id: headArea
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: ws.expanded = !ws.expanded
        }
    }

    // Details: always laid out (so expandedHeight is known while
    // closed), shown by opening the clip.
    Item {
        id: details
        visible: ws.ready
        width: parent.width
        height: ws.expanded ? detailsContent.implicitHeight + 14 : 0
        clip: true
        Behavior on height { NumberAnimation { duration: Theme.morphDuration; easing.type: Easing.OutCubic } }

        Column {
            id: detailsContent
            y: 14
            width: parent.width
            spacing: 14
            opacity: ws.expanded ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: Theme.morphDuration } }

            Text {
                x: 4
                text: {
                    if (!ws.ready) return ""
                    const parts = []
                    if (ws.weather.feelsLikeC !== null) parts.push("Feels " + Math.round(ws.weather.feelsLikeC) + "°")
                    if (ws.weather.windKph !== null) parts.push("Wind " + Math.round(ws.weather.windKph) + " km/h")
                    if (ws.weather.humidity !== null) parts.push("Humidity " + Math.round(ws.weather.humidity) + "%")
                    return parts.join(" · ")
                }
                font.family: Theme.uiFontFamily
                font.pixelSize: Theme.fontSize - 2
                color: Theme.textDim
            }

            // The next eight hours
            Row {
                visible: ws.ready && ws.weather.hourly.length > 0
                width: parent.width
                Repeater {
                    model: ws.ready ? ws.weather.hourly.slice(0, 8) : []
                    delegate: Column {
                        id: hourCell
                        required property var modelData
                        width: ws.width / 8
                        spacing: 4
                        Text {
                            anchors.horizontalCenter: parent.horizontalCenter
                            text: (hourCell.modelData.hour || "").slice(0, 2)
                            font.family: Theme.uiFontFamily
                            font.pixelSize: Theme.fontSize - 3
                            color: Theme.textDim
                        }
                        Text {
                            anchors.horizontalCenter: parent.horizontalCenter
                            text: ws.weather.iconFor(hourCell.modelData.code, hourCell.modelData.isDay)
                            font.family: ws.iconFont
                            font.pixelSize: Theme.fontSize + 10
                            color: Theme.textMuted
                        }
                        Text {
                            anchors.horizontalCenter: parent.horizontalCenter
                            text: Math.round(hourCell.modelData.tempC) + "°"
                            font.family: Theme.uiFontFamily
                            font.pixelSize: Theme.fontSize - 1
                            font.bold: true
                            color: Theme.text
                        }
                        Text {
                            anchors.horizontalCenter: parent.horizontalCenter
                            // Rain chance only once it's worth noticing.
                            text: hourCell.modelData.precipProb >= 20 ? hourCell.modelData.precipProb + "%" : " "
                            font.family: Theme.uiFontFamily
                            font.pixelSize: Theme.fontSize - 4
                            color: Theme.accentHover
                        }
                    }
                }
            }

            // The next five days, range bars on one shared scale (like the
            // Weather popup's week), a dot for now on today's.
            Column {
                id: days
                visible: ws.ready && ws.weather.daily.length > 0
                width: parent.width
                spacing: 2
                readonly property var shown: ws.ready ? ws.weather.daily.slice(0, 5) : []
                // The scale spans just these days (and now, for today's dot) --
                // Weather's weekMin/weekMax cover all seven, so with the week's
                // extremes on a day not listed here no bar reached either end.
                readonly property var _now: ws.ready && ws.weather.tempC !== null ? [ws.weather.tempC] : []
                readonly property real lo: days.shown.length ? Math.min(...days.shown.map(d => d.tempMin), ...days._now) : 0
                readonly property real hi: days.shown.length ? Math.max(...days.shown.map(d => d.tempMax), ...days._now) : 1
                Repeater {
                    model: days.shown
                    delegate: Item {
                        id: dayRow
                        required property var modelData
                        required property int index
                        readonly property real lo: days.lo
                        readonly property real span: Math.max(1, days.hi - days.lo)
                        width: ws.width
                        height: 30
                        Text {
                            id: dayName
                            // The name and icon sit in the first two hourly
                            // columns, centred like the hours and icons above
                            // (and the high in the last one): flush with the
                            // column's edge they were off that grid.
                            width: ws.width / 8
                            anchors.verticalCenter: parent.verticalCenter
                            horizontalAlignment: Text.AlignHCenter
                            text: {
                                if (dayRow.index === 0) return "Today"
                                const p = (dayRow.modelData.date || "").split("-")
                                return Qt.formatDate(new Date(+p[0], +p[1] - 1, +p[2]), "ddd")
                            }
                            font.family: Theme.uiFontFamily
                            font.pixelSize: Theme.fontSize - 1
                            color: Theme.text
                        }
                        Text {
                            id: dayIcon
                            anchors.left: dayName.right
                            width: ws.width / 8
                            anchors.verticalCenter: parent.verticalCenter
                            horizontalAlignment: Text.AlignHCenter
                            text: ws.weather.iconFor(dayRow.modelData.code, true)
                            font.family: ws.iconFont
                            font.pixelSize: Theme.fontSize + 7
                            color: Theme.textMuted
                        }
                        Text {
                            id: dayLo
                            anchors.left: dayIcon.right
                            width: 34
                            anchors.verticalCenter: parent.verticalCenter
                            horizontalAlignment: Text.AlignRight
                            text: Math.round(dayRow.modelData.tempMin) + "°"
                            font.family: Theme.uiFontFamily
                            font.pixelSize: Theme.fontSize - 1
                            color: Theme.textDim
                        }
                        Text {
                            id: dayHi
                            // One hourly column wide and centred like the hourly
                            // temps above it: right-aligned at the column's edge
                            // it stuck out past them and the calendar.
                            anchors.right: parent.right
                            width: ws.width / 8
                            anchors.verticalCenter: parent.verticalCenter
                            horizontalAlignment: Text.AlignHCenter
                            text: Math.round(dayRow.modelData.tempMax) + "°"
                            font.family: Theme.uiFontFamily
                            font.pixelSize: Theme.fontSize - 1
                            color: Theme.text
                        }
                        Rectangle {
                            id: rangeTrack
                            anchors.left: dayLo.right
                            anchors.leftMargin: 10
                            anchors.right: dayHi.left
                            anchors.rightMargin: 2
                            anchors.verticalCenter: parent.verticalCenter
                            height: 5
                            radius: height / 2
                            color: Theme.track
                            Rectangle {
                                x: rangeTrack.width * (dayRow.modelData.tempMin - dayRow.lo) / dayRow.span
                                width: Math.max(height, rangeTrack.width * (dayRow.modelData.tempMax - dayRow.modelData.tempMin) / dayRow.span)
                                height: parent.height
                                radius: height / 2
                                color: Theme.accentHover
                            }
                            Rectangle {
                                visible: dayRow.index === 0 && ws.weather.tempC !== null
                                width: 9
                                height: 9
                                radius: 4.5
                                anchors.verticalCenter: parent.verticalCenter
                                x: rangeTrack.width * Math.max(0, Math.min(1, (ws.weather.tempC - dayRow.lo) / dayRow.span)) - width / 2
                                color: Theme.text
                                border.color: Theme.surface
                                border.width: 2
                            }
                        }
                    }
                }
            }
        }
    }
}
