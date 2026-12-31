import QtQuick

// Accent glyph in the top-left corner of a popup/menu header. Sized and
// centered by the glyph's ink, not its pixelSize: Nerd Font Mono icons don't
// share an ink-to-em ratio (see Theme.barIconInkHeight) and sit on the text
// baseline, so a plain Text at a matching pixelSize read smaller than the
// bold title beside it and visibly low. Here every icon's ink is fitted into
// a Theme.headerIconSize box and centered in this Item, which the header Row
// centers against the title's line box -- for bold Inter that middle is the
// cap-height middle (within 0.25px), so icon and title read as one line.
Item {
    id: root

    required property string glyph
    property color color: Theme.accent
    property real inkHeight: Theme.headerIconSize
    // Nerd Font Mono stretches nearly every icon to the full cell width, so
    // wide-and-short glyphs (cloud, gamepad) would balloon sideways if only
    // height were matched; cap the width a little above the height.
    property real inkWidth: Theme.headerIconSize * 1.1

    anchors.verticalCenter: parent ? parent.verticalCenter : undefined

    // Real ink bounds at pixelSize 100, [x, top, width, height] relative to
    // the pen origin on the baseline, measured from rendered pixels (grab +
    // trim) of JetBrainsMono Nerd Font Mono. TextMetrics.tightBoundingRect
    // can't be used for this: its top is right but its bottom is clamped to
    // the baseline, so glyphs whose ink ends above the baseline (cloud ends
    // 16px up, gamepad 15px) were measured too tall -- they came out too
    // small and rode high. A glyph not listed falls back to it.
    readonly property var _measured: ({
        0xf0f3: [0, -70, 60, 69],   // bell (notifications)
        0xf116b: [0, -71, 61, 70],  // bell with dot
        0xf293: [0, -77, 60, 82],   // bluetooth
        0xf0176: [-1, -64, 62, 56], // coffee (Idle)
        0xf02b4: [0, -57, 60, 42],  // gamepad (GameFocus)
        0xf036c: [0, -77, 60, 82],  // microphone
        0xf036d: [0, -68, 60, 64],  // microphone off
        0xf0379: [-1, -64, 62, 56], // monitor (HDR, WorkspaceMenu)
        0xf0590: [0, -55, 60, 39],  // cloud (Weather)
        0xf0594: [0, -69, 59, 66],  // moon (Sunset)
        0xf06a9: [-1, -63, 62, 55], // robot (Claude)
        0xf16a3: [-1, -63, 62, 55], // robot (AGY)
        0xf06b0: [0, -66, 61, 60],  // update (SystemUpdate)
        0xf0e17: [-1, -70, 62, 68], // calendar
        0xf0e51: [-1, -64, 62, 56], // monitor (DisplaySettings)
        0xf1542: [-1, -63, 61, 54], // tune-variant (QuickSettings)
        0xf02f5: [0, -53, 60, 34],  // image-filter-hdr, mountains (QuickSettings HDR)
        0xf011c: [0, -83, 60, 94],  // cellphone (QuickSettings, PhonePage)
        // Control Center tiles
        0xf001d: [0, -66, 60, 60],  // airplane
        0xf044a: [0, -66, 60, 60],  // record (Screen Recording)
        0xf01bf: [-1, -81, 61, 90], // cursor (Screen Recording: show the pointer)
        0xf0003: [0, -58, 60, 44],  // access point (Hotspot)
        0xf1511: [0, -66, 60, 60],  // access point off
        0xf1e6: [0, -76, 60, 80],   // plug (power profile: performance)
        0xf032a: [0, -64, 60, 57],  // leaf (power profile: saver)
        0xf24e: [0, -60, 60, 49],   // balance scale (power profile: balanced)
        0xf075f: [-1, -61, 61, 51], // volume mute
        0xf027: [8, -57, 43, 42],   // volume low
        0xefcf: [5, -57, 49, 42],   // volume medium
        0xf028: [-1, -58, 61, 44],  // volume high
        0xf05a9: [0, -61, 60, 50],  // wifi
        0xf05aa: [0, -61, 60, 50],  // wifi off
        0xf0200: [-1, -65, 61, 58], // ethernet
        0xf00af: [1, -83, 59, 94],  // bluetooth (md)
        0xf00b2: [0, -74, 60, 76],  // bluetooth off
        0xf035b: [-1, -67, 62, 62], // memory (system stats)
        0xefc5: [0, -56, 60, 40],   // RAM stick (bar Memory Usage)
        0xf0169: [-1, -67, 62, 62], // code-braces (Screen Recording codec)
        0xf062c: [0, -74, 60, 76],  // source-branch (SichOS version)
        0xf0322: [-1, -57, 62, 42], // laptop (lid close)
        // LocalSend drop shelf
        0xf048a: [-1, -62, 61, 52], // send (LocalSend shelf + tile)
        0xf0b8c: [-1, -67, 62, 62], // dns (DNS)
        0xf042: [0, -66, 60, 60],   // adjust (Transparency)
        0xf009a: [0, -71, 61, 70],  // bell (NotificationMute)
        0xf009b: [0, -66, 60, 61],  // bell-off (NotificationMute)
        // custom/alert-widget (header + history badges)
        0xf0565: [-1, -73, 62, 74], // shield-check
        0xf0026: [0, -62, 60, 52],  // alert
        0xf0434: [0, -66, 60, 60],  // quadcopter
        0xf14de: [0, -66, 60, 60],  // rocket-launch
        0xf0691: [0, -66, 60, 60],  // bomb
        // EmojiPicker category tabs
        0xf0150: [0, -66, 60, 60],  // clock-outline (Recent)
        0xf01f5: [0, -66, 60, 60],  // emoticon-outline
        0xf03e9: [0, -63, 60, 54],  // paw
        0xf025a: [0, -66, 60, 60],  // food
        0xf010b: [0, -63, 60, 54],  // car
        0xf0806: [0, -66, 60, 60],  // basketball
        0xf0336: [0, -79, 60, 86],  // lightbulb-outline
        0xf02d5: [0, -64, 60, 55],  // heart-outline
        0xf023b: [0, -70, 60, 68],  // flag
        // PowerMenu (header + tiles)
        0xf0425: [0, -68, 60, 64],  // power
        0xf033e: [0, -75, 60, 79],  // lock
        // Phone mirror (connecting spinner, unlock cover)
        0xf0453: [0, -62, 59, 52],  // refresh
        0xf033f: [0, -75, 60, 79],  // lock-open
        0xf04b2: [0, -58, 60, 44],  // sleep (zzz)
        0xf0343: [0, -69, 59, 66],  // logout
        0xf0709: [0, -71, 60, 72],  // restart
        // Control Center pages (PageRow badges)
        0xf091f: [0, -60, 60, 48],  // wifi strength 1..4 and _lock variants
        0xf0920: [0, -60, 60, 48],
        0xf0922: [0, -60, 60, 48],
        0xf0923: [0, -60, 60, 48],
        0xf0925: [0, -60, 60, 48],
        0xf0926: [0, -60, 60, 48],
        0xf0928: [0, -60, 60, 48],
        0xf0929: [0, -60, 60, 48],
        0xf04c5: [0, -63, 60, 53],  // speedometer (VRR)
        0xf04c3: [-1, -79, 61, 86], // speaker
        0xf02cb: [-1, -68, 62, 64], // headphones
        0xf0208: [0, -57, 60, 42],  // eye (Bluetooth visible)
        0xf0493: [0, -67, 60, 62],  // cog
        0xf00de: [0, -66, 60, 60],  // brightness-4 (dim)
        0xf00e0: [0, -66, 60, 60],  // brightness-6 (Game Focus: use screen brightness)
        0xf0599: [0, -70, 60, 68],  // weather-sunny (day starts)
        0xf037d: [-1, -77, 62, 82], // mouse
        0xf030c: [-1, -58, 62, 44], // keyboard
        0xf04f7: [-1, -77, 62, 82], // tablet
        0xf03ea: [0, -65, 60, 58],  // pen (TabletPage pressure)
        0xf0a24: [0, -61, 60, 50],  // aspect-ratio (TabletPage area)
        0xf01c0: [0, -81, 60, 89],  // cursor-default (TabletPage hide cursor)
        0xf01fe: [0, -65, 60, 58],  // eraser (TabletPage button action)
        0xf073a: [0, -66, 60, 60],  // cancel (TabletPage button off)
        0xf042a: [-1, -64, 62, 56], // printer
        0xf0100: [-1, -64, 62, 56], // camera
        // Settings app (row badges, sidebar) -- measured in one batch, same method
        0xf0241: [7, -83, 46, 93],
        0xf0297: [0, -53, 60, 34],
        0xf0553: [0, -81, 60, 90],
        0xf0632: [0, -72, 60, 72],
        0xf0a60: [0, -66, 60, 60],
        0xf003b: [0, -66, 60, 60],
        0xf0079: [2, -83, 56, 94],
        0xf0084: [2, -83, 56, 94],
        0xf00b5: [0, -66, 60, 60],
        0xf00df: [0, -66, 60, 60],
        0xf00f0: [0, -69, 60, 66],
        0xf012c: [0, -59, 60, 46],
        0xf0140: [4, -51, 52, 32],
        0xf0142: [15, -62, 32, 52],
        0xf0143: [4, -53, 52, 32],
        0xf0147: [0, -70, 60, 68],
        0xf018d: [0, -63, 60, 54],
        0xf01c1: [4, -83, 52, 94],
        0xf01da: [0, -73, 60, 74],
        0xf01ee: [0, -60, 60, 48],
        0xf0209: [0, -62, 60, 52],
        0xf0214: [0, -74, 60, 76],
        0xf0219: [0, -74, 60, 76],
        0xf0226: [0, -66, 60, 60],
        0xf024b: [0, -60, 60, 48],
        // Folder Sync (FolderSyncPage / SettingsFolderSyncPage)
        0xf0d0b: [0, -63, 59, 53],  // folder sync
        0xf04e6: [1, -75, 58, 79],  // sync
        0xf04e7: [1, -62, 58, 52],  // sync alert
        0xf0257: [0, -60, 60, 48],  // folder plus
        0xf19e8: [0, -64, 60, 56],  // folder arrow down (offered folder)
        0xf0121: [0, -56, 60, 40],  // cellphone link (a device)
        0xf03e4: [0, -70, 60, 68],  // pause
        0xf1a11: [0, -62, 59, 52],  // wall fire (firewall)
        0xf0255: [0, -61, 60, 50],
        0xf0284: [0, -66, 60, 60],
        0xf02a2: [0, -66, 60, 60],
        0xf02ca: [0, -74, 60, 76],
        0xf02d1: [0, -64, 60, 55],
        0xf02da: [0, -62, 60, 52],
        0xf006f: [1, -62, 59, 52],  // backup-restore (Snapshots)
        0xf02e6: [0, -70, 60, 68],
        0xf02e9: [0, -66, 60, 60],
        0xf02fd: [0, -66, 60, 60],
        0xf0306: [0, -53, 60, 34],
        0xf0317: [0, -66, 60, 60],
        0xf0318: [0, -66, 60, 60],
        0xf0339: [0, -66, 60, 60],
        0xf033d: [0, -66, 60, 60],
        0xf0349: [0, -66, 60, 60],
        0xf034e: [0, -79, 60, 86],
        0xf0374: [0, -40, 60, 8],
        0xf03a0: [0, -51, 60, 30],
        0xf03cc: [0, -66, 60, 60],
        0xf03d3: [0, -66, 60, 60],
        0xf03d7: [0, -69, 60, 66],
        0xf03d8: [0, -66, 60, 60],
        0xf03eb: [0, -66, 60, 60],
        0xf0415: [0, -66, 60, 60],
        0xf0431: [0, -66, 60, 60],
        0xf0432: [0, -66, 60, 60],
        0xf0450: [0, -66, 60, 60],
        0xf0467: [0, -71, 60, 71],
        0xf0483: [0, -73, 60, 74],
        0xf048b: [0, -73, 60, 74],
        0xf04ce: [0, -64, 60, 56],
        0xf04d2: [0, -64, 60, 56],
        0xf04e1: [0, -59, 60, 46],
        0xf04e2: [0, -74, 60, 76],
        0xf054: [14, -64, 32, 56],
        0xf0567: [0, -56, 60, 40],
        0xf056e: [0, -66, 60, 60],
        0xf0570: [0, -66, 60, 60],
        0xf057e: [0, -65, 60, 58],
        0xf057f: [4, -82, 52, 92],
        0xf0580: [0, -71, 60, 70],
        0xf0582: [0, -57, 60, 42],
        0xf059f: [0, -66, 60, 60],
        0xf05ca: [0, -63, 60, 54],
        0xf061a: [0, -63, 60, 54],
        0xf0633: [0, -66, 60, 60],
        0xf0718: [4, -83, 52, 94],
        0xf0742: [0, -83, 60, 94],
        0xf0743: [0, -80, 60, 88],
        0xf075a: [0, -65, 60, 58],
        0xf0785: [0, -66, 60, 60],
        0xf08ae: [0, -51, 60, 30],
        0xf0954: [0, -66, 60, 60],
        0xf0a5f: [0, -66, 60, 60],
        0xf0aa2: [0, -66, 60, 60],
        0xf0ac: [0, -66, 60, 60],
        0xf0cfd: [0, -76, 60, 80],
        0xf0e47: [0, -75, 60, 78],
        0xf0e79: [7, -82, 46, 92],
        0xf0ee0: [0, -66, 60, 60],
        0xf1001: [0, -63, 60, 54],
        0xf12a3: [2, -83, 56, 94]
    })
    readonly property real _ref: 100
    readonly property var _ink: {
        const m = root._measured[root.glyph.codePointAt(0)]
        if (m) return { x: m[0], y: m[1], width: m[2], height: m[3] }
        const r = metrics.tightBoundingRect
        return { x: r.x, y: r.y, width: r.width, height: r.height }
    }
    // pixelSize is an int, so position with the scale actually rendered.
    readonly property int _pixelSize: (_ink.height > 0 && _ink.width > 0)
        ? Math.round(_ref * Math.min(root.inkHeight / _ink.height, root.inkWidth / _ink.width)) : Theme.fontSize
    readonly property real _scale: _pixelSize / _ref

    implicitWidth: Math.ceil(_ink.width * _scale)
    implicitHeight: root.inkHeight

    TextMetrics {
        id: metrics
        font.family: Theme.fontFamily
        font.pixelSize: root._ref
        text: root.glyph
    }

    Text {
        text: root.glyph
        color: root.color
        font.family: Theme.fontFamily
        font.pixelSize: root._pixelSize
        // Ink bounds are relative to the pen origin on the baseline (y
        // negative above it); shift so the ink box is centered in root.
        x: (root.width - root._ink.width * root._scale) / 2 - root._ink.x * root._scale
        y: (root.height - root._ink.height * root._scale) / 2 - (baselineOffset + root._ink.y * root._scale)
    }
}
