import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Hyprland
import Quickshell.Widgets

// The paired phone (sichlink), in the Controls card above its system strip: a
// small phone with its own wallpaper, its name, lock / battery state and
// what's running (mirror, drive, display), and the actions -- Mirror,
// Files, then Unlock while locked or Display. The card (or its chevron)
// opens the Phone page in that card. Not paired / no daemon: its state
// and a way to the page.
Rectangle {
    id: pc
    property string screenName: ""
    // Connected, else the paired one we last knew (name, wallpaper).
    readonly property var d: Sichlink.phone || (Sichlink.devices || []).find(x => x.trusted) || null
    readonly property bool online: !!(pc.d && pc.d.connected)
    readonly property bool mirroring: PhoneMirrorState.open && !PhoneMirrorState.collapsed
    readonly property string wallpaper: Sichlink.wallpaperUrl(pc.d)
    readonly property real ratio: pc.d && pc.d.screen_width > 0 ? pc.d.screen_height / pc.d.screen_width : 2.1
    function openPage() {
        ShellState.activePopupScreen = pc.screenName
        ShellState.activePopup = "qs-phone"
    }
    readonly property string statusLine: !pc.d ? Sichlink.stateText
        : !pc.online ? "Offline"
        : [Sichlink.lockText(pc.d), Sichlink.batteryText(pc.d)].filter(t => t !== "").join(" · ")
    readonly property string activityLine: !pc.online ? (pc.d ? "Last seen paired" : "")
        : [PhoneMirrorState.loading ? "Mirror connecting…" : PhoneMirrorState.open ? (PhoneMirrorState.collapsed ? "Mirror hidden" : "Mirroring") : "",
           Sichlink.driveMounted ? "Files at ~/Phone" : "",
           Sichlink.displayOn ? "Extra display" : ""].filter(t => t !== "").join(" · ")
    readonly property var actions: !pc.d ? [{ label: "Set up", action: () => pc.openPage() }]
        : [{ label: PhoneMirrorState.toggleLabel, selected: pc.mirroring, available: PhoneMirrorState.open || pc.online,
             action: () => PhoneMirrorState.toggle(pc.screenName) },
           { label: Sichlink.driveBusy ? "Mounting…" : "Files", selected: Sichlink.driveMounted,
             available: !Sichlink.driveBusy && (Sichlink.driveMounted || pc.online),
             action: () => {
                 if (!Sichlink.driveMounted) { Sichlink.setDrive(true); return }
                 ShellState.activePopup = ""
                 Sichlink.openDrive()
             } },
           pc.online && pc.d.locked ? { label: "Unlock", action: () => Sichlink.wake(pc.d.id) }
             : { label: Sichlink.displayStarting ? "Starting…" : "Display", selected: Sichlink.displayOn, available: pc.online,
                 action: () => Sichlink.setDisplay(!Sichlink.displayOn) }]

    height: 104
    radius: Theme.cardRadius
    color: pcArea.containsMouse ? Theme.hoverFill : Theme.cardFill
    border.color: pc.mirroring ? Theme.accent : Theme.controlBorder
    border.width: 1

    MouseArea {
        id: pcArea
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: pc.openPage()
    }

    // A small phone: the image at the phone's own screen ratio, the
    // border standing in for the bezel (like the Phone page's card).
    ClippingRectangle {
        id: pcPhone
        x: 12
        anchors.verticalCenter: parent.verticalCenter
        width: Math.round((parent.height - 20) / pc.ratio)
        height: parent.height - 20
        radius: 8
        color: Theme.surfaceRaised
        border.width: 2
        border.color: Theme.surfaceRaised
        Image {
            id: pcWall
            anchors.fill: parent
            visible: pc.wallpaper !== ""
            source: pc.wallpaper
            fillMode: Image.PreserveAspectCrop
            asynchronous: true
            cache: false
            sourceSize.height: 168
            opacity: pc.online ? 1 : 0.45
        }
        Text {
            visible: pc.wallpaper === ""
            anchors.centerIn: parent
            text: "\u{f011c}" // nf-md-cellphone
            font.family: Theme.fontFamily
            font.pixelSize: Theme.fontSize + 5
            color: pc.online ? Theme.text : Theme.textMuted
        }
    }
    // Online dot (outside the clipped phone).
    Rectangle {
        visible: pc.online
        x: pcPhone.x + pcPhone.width - 7
        y: pcPhone.y - 3
        width: 10
        height: 10
        radius: 5
        color: Theme.success
        border.color: Theme.surface
        border.width: 2
    }

    Column {
        anchors.left: pcPhone.right
        anchors.leftMargin: 12
        anchors.right: parent.right
        anchors.rightMargin: 10
        anchors.top: parent.top
        anchors.topMargin: 10
        spacing: 2
        Item {
            width: parent.width
            height: pcName.implicitHeight
            Text {
                id: pcName
                width: parent.width - 20
                elide: Text.ElideRight
                text: pc.d ? pc.d.name : "Phone"
                font.family: Theme.uiFontFamily
                font.pixelSize: Theme.fontSize
                font.bold: true
                color: Theme.text
            }
            Text {
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                text: "\u{f0142}" // nf-md-chevron_right
                font.family: Theme.fontFamily
                font.pixelSize: Theme.fontSize + 1
                color: pcArea.containsMouse ? Theme.text : Theme.textMuted
            }
        }
        Text {
            width: parent.width
            elide: Text.ElideRight
            text: pc.statusLine
            font.family: Theme.uiFontFamily
            font.pixelSize: Theme.fontSize - 2
            color: Theme.textMuted
        }
        Text {
            width: parent.width
            visible: text !== ""
            elide: Text.ElideRight
            text: pc.activityLine
            font.family: Theme.uiFontFamily
            font.pixelSize: Theme.fontSize - 3
            color: pc.mirroring ? Theme.accentHover : Theme.textDim
        }
    }
    Row {
        anchors.left: pcPhone.right
        anchors.leftMargin: 12
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 10
        spacing: 4
        Repeater {
            model: pc.actions
            delegate: SmallButton {
                required property var modelData
                label: modelData.label
                selected: !!modelData.selected
                available: modelData.available !== false
                onClicked: modelData.action()
            }
        }
    }
}
