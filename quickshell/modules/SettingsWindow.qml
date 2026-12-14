import QtQuick
import Quickshell

// The Settings app: a real window (xdg-toplevel, class org.quickshell,
// title "Settings") with a sidebar of pages and the current page beside it.
// State and the page list are SettingsState; each page is its own
// Settings<Name>Page.qml, picked in pageComponent(). Opened by SUPER+I,
// `quickshell ipc call settings open <page>`, or sichos-settings.desktop.
FloatingWindow {
    id: win
    title: "Settings"
    visible: SettingsState.shown
    implicitWidth: 1040
    implicitHeight: 700
    minimumSize: Qt.size(760, 480)
    // The terminal's background: Theme.background (kitty's black) at the
    // terminal opacity (BarSettings.terminalOpacity, which
    // toggle-transparency.py writes to kitty.conf), the same tint the bar
    // takes over a workspace with windows -- so Settings sits beside kitty
    // and under the bar as one surface. Not blurred, like kitty. Solid under
    // HDR on its monitor (translucency bands there) and while the Opaque
    // switch is on, same as the bar.
    readonly property bool glass: Theme.glassOn(win.screen) && !ShellState.transparencyOpaque
    color: Qt.rgba(Theme.background.r, Theme.background.g, Theme.background.b,
        win.glass ? BarSettings.terminalOpacity : 1)
    // Quickshell picks the surface format once, when the window is first
    // created -- say up front it has alpha, or a later glass color is drawn
    // over black
    surfaceFormat.opaque: false

    // Closed from Hyprland (killactive, the window's close request): the
    // window hides itself, so follow it -- otherwise the next SUPER+I would
    // "close" an already closed window.
    // Opened: back to the sidebar's keys (see navKeys below).
    onVisibleChanged: {
        if (!visible && SettingsState.shown) SettingsState.close()
        if (visible) Qt.callLater(() => navKeys.forceActiveFocus())
    }

    property string query: ""
    readonly property var results: {
        const q = win.query.trim().toLowerCase()
        if (q === "") return []
        return SettingsState.flat.filter(p =>
            p.name.toLowerCase().indexOf(q) >= 0 || p.keywords.indexOf(q) >= 0)
    }

    function pick(id) {
        SettingsState.show(id)
        win.query = ""
        searchInput.text = ""
    }

    Shortcut { sequences: ["Ctrl+W", "Ctrl+Q"]; onActivated: SettingsState.close() }
    Shortcut { sequence: "Ctrl+F"; onActivated: searchInput.forceActiveFocus() }

    // ── Keyboard navigation (the sidebar, like the launcher's rail) ────
    // ↑/↓ move a cursor over the rows on screen; landing on a page opens it,
    // landing on a parent only marks it. →/Enter open a parent (expand +
    // its first subpage), ← closes it (from a subpage: back to its parent).
    // Home/End, Ctrl+1..9 = first page of the nth group, / or just typing =
    // search; in the search field ↓ steps into the results.
    property string cursorId: SettingsState.page
    Connections {
        target: SettingsState
        function onPageChanged() { win.cursorId = SettingsState.page }
    }
    // The rows as they're on screen, top to bottom
    readonly property var navRows: {
        if (win.query.trim() !== "") return win.results.map(p => p.id)
        const rows = []
        for (const g of SettingsState.visibleGroups)
            for (const p of SettingsState.pages.filter(p => p.group === g)) {
                rows.push(p.id)
                if (p.children && SettingsState.expanded[p.id])
                    for (const c of p.children) rows.push(c.id)
            }
        return rows
    }
    function moveCursor(id) {
        win.cursorId = id
        const info = SettingsState.pageInfo(id)
        if (!info.children || info.children.length === 0) SettingsState.show(id)
    }
    function enterCursor() {
        const id = win.cursorId, info = SettingsState.pageInfo(id)
        if (!info) return
        if (info.children && info.children.length > 0) {
            SettingsState.setExpanded(id, true)
            if (SettingsState.topOf(SettingsState.page) !== id) SettingsState.show(id)
            win.cursorId = SettingsState.page
        } else if (win.query.trim() !== "") win.pick(id)
        else SettingsState.show(id)
    }
    function leaveCursor() {
        const info = SettingsState.pageInfo(win.cursorId)
        if (!info) return
        if (info.parent) {
            SettingsState.setExpanded(info.parent, false)
            win.cursorId = info.parent
        } else if (SettingsState.expanded[info.id]) SettingsState.setExpanded(info.id, false)
    }
    Item {
        id: navKeys
        focus: true
        Keys.onPressed: event => {
            const rows = win.navRows
            const i = rows.indexOf(win.cursorId)
            const ctrl = event.modifiers & Qt.ControlModifier
            if (event.key === Qt.Key_Down || event.key === Qt.Key_Up) {
                if (rows.length === 0) return
                const n = i < 0 ? 0 : Math.max(0, Math.min(rows.length - 1, i + (event.key === Qt.Key_Down ? 1 : -1)))
                win.moveCursor(rows[n])
            } else if (event.key === Qt.Key_Home && rows.length > 0) win.moveCursor(rows[0])
            else if (event.key === Qt.Key_End && rows.length > 0) win.moveCursor(rows[rows.length - 1])
            else if (event.key === Qt.Key_Right || event.key === Qt.Key_Return
                     || event.key === Qt.Key_Enter || event.key === Qt.Key_Space) win.enterCursor()
            else if (event.key === Qt.Key_Left) win.leaveCursor()
            else if (ctrl && event.key >= Qt.Key_1 && event.key <= Qt.Key_9) {
                const g = SettingsState.visibleGroups[event.key - Qt.Key_1]
                const first = g ? SettingsState.pages.find(p => p.group === g) : null
                if (!first) return
                SettingsState.show(first.id)
            } else if (event.key === Qt.Key_Escape && win.query !== "") searchInput.text = ""
            else if (event.key === Qt.Key_Slash) searchInput.forceActiveFocus()
            else if (!ctrl && event.text.length === 1 && event.text > " ") {
                searchInput.forceActiveFocus()
                searchInput.insert(searchInput.cursorPosition, event.text)
            } else return
            event.accepted = true
        }
    }

    // ── Sidebar ────────────────────────────────────────────────────────
    Rectangle {
        id: sidebar
        width: 250
        anchors.top: parent.top
        anchors.bottom: parent.bottom
        // A light film over the window's own background, not a second
        // surface: it stays as see-through as the rest
        color: Qt.rgba(1, 1, 1, 0.04)

        Column {
            anchors.fill: parent
            anchors.margins: Theme.surfacePadding
            spacing: Theme.sectionSpacing

            Text {
                leftPadding: 4
                topPadding: 4
                text: "Settings"
                color: Theme.text
                font.family: Theme.uiFontFamily
                font.pixelSize: Theme.fontSize + 7
                font.bold: true
            }

            // Search: a real TextInput -- unlike bar popups, this window gets
            // keyboard focus like any app.
            Rectangle {
                width: parent.width
                height: 34
                radius: Theme.controlRadius
                color: Theme.settingsFill
                border.width: searchInput.activeFocus ? 1 : 0
                border.color: Theme.accent
                Item {
                    id: searchGlyph
                    x: 10
                    width: 20
                    height: parent.height
                    HeaderIcon {
                        anchors.centerIn: parent
                        glyph: "\u{f0349}" // nf-md-magnify
                        inkHeight: 14
                        inkWidth: 16
                        color: Theme.textMuted
                    }
                }
                TextInput {
                    id: searchInput
                    anchors.left: searchGlyph.right
                    anchors.leftMargin: 8
                    anchors.right: parent.right
                    anchors.rightMargin: 10
                    anchors.verticalCenter: parent.verticalCenter
                    color: Theme.text
                    selectionColor: Theme.selectedFill
                    font.family: Theme.uiFontFamily
                    font.pixelSize: Theme.fontSize
                    clip: true
                    onTextChanged: win.query = text
                    Keys.onReturnPressed: if (win.results.length > 0) win.pick(win.results[0].id)
                    Keys.onEscapePressed: { text = ""; navKeys.forceActiveFocus() }
                    Keys.onDownPressed: {
                        if (win.results.length > 0) win.moveCursor(win.results[0].id)
                        navKeys.forceActiveFocus()
                    }
                    Text {
                        visible: !searchInput.text
                        text: "Search settings"
                        color: Theme.textMuted
                        font: searchInput.font
                    }
                }
            }

            Flickable {
                width: parent.width
                height: parent.height - y
                contentHeight: navColumn.implicitHeight
                clip: true
                boundsBehavior: Flickable.StopAtBounds

                Column {
                    id: navColumn
                    width: parent.width
                    spacing: 2

                    // Search results replace the grouped list while typing
                    Repeater {
                        model: win.query.trim() !== "" ? win.results : []
                        delegate: NavItem { required property var modelData; page: modelData; showPath: true }
                    }
                    Text {
                        visible: win.query.trim() !== "" && win.results.length === 0
                        leftPadding: 8
                        topPadding: 6
                        text: "Nothing found"
                        color: Theme.textMuted
                        font.family: Theme.uiFontFamily
                        font.pixelSize: Theme.fontSize - 1
                    }

                    Repeater {
                        model: win.query.trim() === "" ? SettingsState.visibleGroups : []
                        delegate: Column {
                            id: groupCol
                            required property string modelData
                            required property int index
                            width: navColumn.width
                            spacing: 2
                            topPadding: index === 0 ? 0 : 10
                            SectionLabel { leftPadding: 8; text: groupCol.modelData }
                            Repeater {
                                model: SettingsState.pages.filter(p => p.group === groupCol.modelData)
                                delegate: NavEntry {}
                            }
                        }
                    }
                }
            }
        }
    }

    // ── Page ───────────────────────────────────────────────────────────
    Flickable {
        id: pageFlick
        anchors.left: sidebar.right
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.bottom: parent.bottom
        contentHeight: pageColumn.implicitHeight + 64
        clip: true
        boundsBehavior: Flickable.StopAtBounds

        Column {
            id: pageColumn
            // One readable column, centered in a wide window
            width: Math.min(680, pageFlick.width - 64)
            x: (pageFlick.width - width) / 2
            y: 32
            spacing: Theme.sectionSpacing + 6

            Column {
                spacing: 2
                // Breadcrumb: the parent of a subpage, KDE-style
                Text {
                    readonly property var parentInfo: SettingsState.pageInfo(SettingsState.topOf(SettingsState.page))
                    visible: SettingsState.sectionOf(SettingsState.page) !== ""
                    text: (parentInfo?.name ?? "") + "  ›"
                    color: Theme.textMuted
                    font.family: Theme.uiFontFamily
                    font.pixelSize: Theme.fontSize - 1
                    font.bold: true
                }
                Text {
                    text: SettingsState.pageInfo(SettingsState.page)?.name ?? ""
                    color: Theme.text
                    font.family: Theme.uiFontFamily
                    font.pixelSize: Theme.fontSize + 11
                    font.bold: true
                }
            }

            Loader {
                id: pageLoader
                width: parent.width
                // Built only while the window is open: pages poll (update.sh
                // info, system info), which needn't run behind a closed window.
                active: win.visible
                sourceComponent: win.pageComponent(SettingsState.page)
            }
            // A subpage is a part of its parent's page component: switching
            // between siblings only changes `section`, the page isn't rebuilt
            Binding {
                target: pageLoader.item
                property: "section"
                value: SettingsState.sectionOf(SettingsState.page)
                when: !!pageLoader.item
            }
        }
    }
    Connections {
        target: SettingsState
        function onPageChanged() { pageFlick.contentY = 0 }
    }

    function pageComponent(id) {
        if (SettingsState.pageInfo(id)?.pending) return pendingPage
        switch (SettingsState.topOf(id)) {
        case "about": return aboutPage
        case "updates": return updatesPage
        case "network": return networkPage
        case "bluetooth": return bluetoothPage
        case "sound": return soundPage
        case "power": return powerPage
        case "mouse": return mousePage
        case "displays": return displaysPage
        case "tablet": return tabletPage
        case "windows": return windowsPage
        case "keyboard": return keyboardPage
        case "apps": return appsPage
        case "bar": return barPage
        case "datetime": return dateTimePage
        case "wallpaper": return wallpaperPage
        case "privacy": return privacyPage
        case "storage": return storagePage
        case "snapshots": return snapshotsPage
        case "shortcuts": return shortcutsPage
        case "vpn": return vpnPage
        case "foldersync": return folderSyncPage
        case "phone": return phonePage
        case "effects": return effectsPage
        case "accessibility": return accessibilityPage
        case "notifications": return notificationsPage
        default: return pendingPage
        }
    }
    Component { id: aboutPage; SettingsAboutPage {} }
    Component { id: updatesPage; SettingsUpdatesPage {} }
    Component { id: networkPage; SettingsNetworkPage {} }
    Component { id: bluetoothPage; SettingsBluetoothPage {} }
    Component { id: soundPage; SettingsSoundPage {} }
    Component { id: powerPage; SettingsPowerPage {} }
    Component { id: mousePage; SettingsMousePage {} }
    Component { id: displaysPage; SettingsDisplaysPage {} }
    Component { id: tabletPage; SettingsTabletPage {} }
    Component { id: windowsPage; SettingsWindowsPage {} }
    Component { id: keyboardPage; SettingsKeyboardPage {} }
    Component { id: appsPage; SettingsAppsPage {} }
    Component { id: barPage; SettingsBarPage {} }
    Component { id: dateTimePage; SettingsDateTimePage {} }
    Component { id: wallpaperPage; SettingsWallpaperPage {} }
    Component { id: privacyPage; SettingsPrivacyPage {} }
    Component { id: storagePage; SettingsStoragePage {} }
    Component { id: snapshotsPage; SettingsSnapshotsPage {} }
    Component { id: shortcutsPage; SettingsShortcutsPage {} }
    Component { id: vpnPage; SettingsVpnPage {} }
    Component { id: folderSyncPage; SettingsFolderSyncPage {} }
    Component { id: phonePage; SettingsPhonePage {} }
    Component { id: effectsPage; SettingsEffectsPage {} }
    Component { id: accessibilityPage; SettingsAccessibilityPage {} }
    Component { id: notificationsPage; SettingsNotificationsPage {} }
    Component {
        id: pendingPage
        Column {
            property string section: ""
            spacing: 6
            Text {
                text: "This page isn't built yet."
                color: Theme.textMuted
                font.family: Theme.uiFontFamily
                font.pixelSize: Theme.fontSize
            }
            Text {
                text: "Its settings are still in the Control Center (SUPER+N)."
                color: Theme.textDim
                font.family: Theme.uiFontFamily
                font.pixelSize: Theme.fontSize - 1
            }
        }
    }

    // A top-level entry: a NavItem, plus (with children) its subpages in a
    // collapsible list below -- the parent row toggles it, KDE's tree style;
    // expanding one whose subpages aren't open also opens the first.
    component NavEntry: Column {
        id: entry
        required property var modelData
        readonly property var kids: entry.modelData.children || []
        readonly property bool open: !!SettingsState.expanded[entry.modelData.id]
        width: parent ? parent.width : 0
        spacing: 2

        NavItem {
            page: entry.modelData
            expandable: entry.kids.length > 0
            expanded: entry.open
        }
        Item {
            width: parent.width
            height: entry.open ? kidCol.implicitHeight : 0
            visible: height > 0
            clip: true
            Behavior on height { NumberAnimation { duration: Theme.dur(160); easing.type: Easing.OutCubic } }
            Column {
                id: kidCol
                width: parent.width
                spacing: 2
                Repeater {
                    model: entry.kids.map(c => Object.assign({ parent: entry.modelData.id }, c))
                    delegate: NavItem { required property var modelData; page: modelData; child: true }
                }
            }
        }
    }

    component NavItem: Rectangle {
        id: nav
        property var page
        property bool child: false
        property bool expandable: false
        property bool expanded: false
        // Search results: "Parent › Child" for a subpage
        property bool showPath: false
        readonly property bool current: SettingsState.page === nav.page.id
        // A collapsed parent whose subpage is open stands in for it
        readonly property bool holdsCurrent: nav.expandable && !nav.expanded
            && SettingsState.topOf(SettingsState.page) === nav.page.id
        readonly property bool highlighted: nav.current || nav.holdsCurrent
        width: parent ? parent.width : 0
        height: nav.child ? 32 : 36
        radius: Theme.controlRadius
        color: nav.highlighted ? Theme.selectedFill : navArea.containsMouse ? Theme.hoverFill : "transparent"
        // The keyboard cursor, where it isn't on the open page already
        readonly property bool cursor: navKeys.activeFocus && win.cursorId === nav.page.id && !nav.current
        border.width: nav.cursor ? 1 : 0
        border.color: Theme.accent

        // Sized by ink (HeaderIcon), not pixelSize: at one font size the
        // Nerd Font icons came out anywhere from a dot (Wi-Fi) to full
        // height (Bluetooth)
        Item {
            id: navGlyph
            x: nav.child ? 34 : 10
            width: 20
            height: parent.height
            HeaderIcon {
                anchors.centerIn: parent
                glyph: nav.page.glyph
                inkHeight: nav.child ? 12 : 14
                inkWidth: nav.child ? 14 : 16
                color: nav.highlighted ? Theme.text : Theme.textMuted
            }
        }
        Text {
            anchors.left: navGlyph.right
            anchors.leftMargin: 10
            anchors.right: soonTag.visible ? soonTag.left : chevron.visible ? chevron.left : parent.right
            anchors.rightMargin: 8
            anchors.verticalCenter: parent.verticalCenter
            elide: Text.ElideRight
            text: nav.showPath && nav.page.parent
                ? (SettingsState.pageInfo(nav.page.parent)?.name ?? "") + " › " + nav.page.name
                : nav.page.name
            color: nav.page.pending && !nav.current ? Theme.textMuted : Theme.text
            font.family: Theme.uiFontFamily
            font.pixelSize: nav.child ? Theme.fontSize - 1 : Theme.fontSize
            font.bold: nav.highlighted
        }
        Text {
            id: soonTag
            visible: nav.page.pending
            anchors.right: chevron.visible ? chevron.left : parent.right
            anchors.rightMargin: chevron.visible ? 6 : 10
            anchors.verticalCenter: parent.verticalCenter
            text: "Soon"
            color: Theme.textDim
            font.family: Theme.uiFontFamily
            font.pixelSize: Theme.fontSize - 3
        }
        Text {
            id: chevron
            visible: nav.expandable
            anchors.right: parent.right
            anchors.rightMargin: 10
            anchors.verticalCenter: parent.verticalCenter
            text: "\u{f0142}" // nf-md-chevron_right
            color: Theme.textMuted
            font.family: Theme.fontFamily
            font.pixelSize: Theme.fontSize + 2
            rotation: nav.expanded ? 90 : 0
            Behavior on rotation { NumberAnimation { duration: Theme.dur(160); easing.type: Easing.OutCubic } }
        }
        MouseArea {
            id: navArea
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: {
                navKeys.forceActiveFocus()
                win.cursorId = nav.page.id
                if (!nav.expandable) { win.pick(nav.page.id); return }
                const opening = !nav.expanded
                SettingsState.setExpanded(nav.page.id, opening)
                if (opening && SettingsState.topOf(SettingsState.page) !== nav.page.id)
                    win.pick(nav.page.id)
            }
        }
    }
}
