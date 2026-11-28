import QtQuick
import Quickshell

// The monitor arrangement map, shared by the Display popup (and so the
// Control Center's Display page) and Settings > Displays: one box per
// output at its real place and size in Hyprland's layout, click to pick
// one, drag to move it -- snapped flush against a neighbour, applied and
// saved by DisplayConfig.applyPosition. It used to live inside
// DisplaySettings.qml.
//
// Miniature top-down map of the real monitor arrangement --
// positions/sizes come straight from Hyprland's layout space
// (modelData.x/y/width/height, same fields hyprctl monitors -j
// reports), scaled down to fit rather than hardcoded,
// so it stays correct across whatever monitors.lua currently
// has configured (count, order, resolution) without this file
// needing to know about any of that. Doubles as the picker for
// the Settings section below -- clicking a box selects it.

Item {
    id: layoutBox
    // The bar's own screen in the popup, labelled "This screen"; "" for none
    property string screenName: ""
    // Which box is highlighted; a click or drag reports it through picked()
    property string selected: ""
    signal picked(string name)
    // name -> bool, from hdr-capable.py (popup) or Displays (Settings)
    property var hdrCapability: ({})
    // Taller arrangements are fitted to this height instead of the width,
    // and centred
    property real maxHeight: Infinity
    // Scaled to fill the full width (fit is a width-only
    // ratio in layout below, not min(width,height) the way
    // it used to be) -- height then just follows whatever
    // that produces for this layout's real aspect ratio,
    // rather than being fixed and letterboxed top/bottom.
    height: layoutBox.layout.height

    readonly property var rects: layoutBox.layout.rects

    readonly property var layout: {
        const mons = DisplayConfig.monitors
        if (mons.length === 0) return { rects: [], height: 90, items: [], fit: 1, ox: 0, minX: 0, minY: 0 }

        // width/height come back in transform-0 (unrotated)
        // pixels regardless of the monitor's actual transform,
        // so a 90/270 rotation needs them swapped to get the
        // real logical footprint -- scale then converts pixels
        // to the layout-space units x/y are already in.
        const items = mons.map(m => {
            const scale = m.scale > 0 ? m.scale : 1
            const rotated = (m.transform === 1 || m.transform === 3
                || m.transform === 5 || m.transform === 7)
            // A disabled output may report no size; its
            // preferred mode stands in.
            const mode = /^(\d+)x(\d+)/.exec((m.availableModes || [])[0] || "")
            const pw = m.width > 0 ? m.width : mode ? +mode[1] : 1920
            const ph = m.height > 0 ? m.height : mode ? +mode[2] : 1080
            return {
                name: m.name,
                isCurrent: m.name === layoutBox.screenName,
                disabled: !!m.disabled,
                // The lid turns the built-in panel off
                // (hypr/keybindings.lua); anything else
                // disabled was done by hand.
                offText: Displays.isLaptopPanel(m.name) ? "Off · lid closed" : "Off",
                brand: Displays.isLaptopPanel(m.name) ? "Built-in Display" : Displays.friendlyMake(m.make),
                model: Displays.isLaptopPanel(m.name) ? "" : m.model,
                vrrCapable: DisplayConfig.vrrCapable(m),
                hdrCapable: layoutBox.hdrCapability[m.name] === true,
                // A disabled or mirrored output has no place
                // of its own in the layout to move.
                movable: !m.disabled && (!m.mirrorOf || m.mirrorOf === "none"),
                x: m.x,
                y: m.y,
                w: (rotated ? ph : pw) / scale,
                h: (rotated ? pw : ph) / scale
            }
        })
        // A disabled output keeps its last spot unless that
        // now overlaps a live one (or there's none); then it
        // sits beside them, top-aligned.
        const live = items.filter(i => !i.disabled)
        for (const i of items) {
            if (!i.disabled || live.length === 0) continue
            if (live.some(o => i.x < o.x + o.w && i.x + i.w > o.x && i.y < o.y + o.h && i.y + i.h > o.y)) {
                i.x = Math.max(...live.map(o => o.x + o.w))
                i.y = Math.min(...live.map(o => o.y))
            }
        }

        const minX = Math.min(...items.map(i => i.x))
        const minY = Math.min(...items.map(i => i.y))
        const maxX = Math.max(...items.map(i => i.x + i.w))
        const maxY = Math.max(...items.map(i => i.y + i.h))
        const spanX = Math.max(1, maxX - minX)
        const spanY = Math.max(1, maxY - minY)
        // Width-only fit -- always fills layoutBox's full
        // width edge-to-edge, height (bound above) then
        // just follows to keep the real layout's aspect
        // ratio, rather than height-constraining and
        // leaving empty space on the sides.
        // ...unless that's taller than maxHeight; then it's fitted to
        // the height and centred (ox) instead
        const fit = Math.min(layoutBox.width / spanX, layoutBox.maxHeight / spanY)
        const ox = (layoutBox.width - spanX * fit) / 2

        const rects = items.map(i => ({
            name: i.name,
            isCurrent: i.isCurrent,
            disabled: i.disabled,
            offText: i.offText,
            brand: i.brand,
            model: i.model,
            vrrCapable: i.vrrCapable,
            hdrCapable: i.hdrCapable,
            movable: i.movable,
            rx: (i.x - minX) * fit + ox,
            ry: (i.y - minY) * fit,
            rw: Math.max(2, i.w * fit),
            rh: Math.max(2, i.h * fit)
        }))
        // items/fit/ox/minX/minY: for turning a drag in box px
        // back into layout px (snap/drop below).
        return { rects: rects, height: spanY * fit, items: items, fit: fit, ox: ox, minX: minX, minY: minY }
    }

    // Where a monitor dragged to (lx, ly) (layout px, its
    // top-left) ends up: flush against a side of another
    // monitor -- Hyprland would take a gap or an overlap, but
    // the cursor can't cross a gap and an overlap shows the
    // same pixels twice -- sliding along that side, with its
    // edges caught by the other monitor's edges within a few
    // box px. The nearest such spot that overlaps no third
    // monitor wins, a caught edge counting as that much
    // nearer (else a slot along the neighbouring monitor,
    // a few px closer, beat lining up with this one); null
    // if there's none.
    function snap(name, lx, ly) {
        const L = layoutBox.layout
        const me = L.items.find(i => i.name === name)
        const others = L.items.filter(i => i.name !== name && i.movable)
        if (!me || others.length === 0) return null
        const w = me.w, h = me.h
        const catchDist = 8 / L.fit
        // Slide along a side from lo to hi, catching on the
        // other monitor's start/end edges.
        const along = (v, start, len, size) => {
            const lo = start - size + 1, hi = start + len - 1
            for (const e of [start, start + len - size]) if (Math.abs(v - e) < catchDist) return [e, true]
            return [Math.max(lo, Math.min(hi, v)), false]
        }
        const cands = []
        for (const o of others) {
            const ay = along(ly, o.y, o.h, h), ax = along(lx, o.x, o.w, w)
            cands.push([o.x + o.w, ...ay], [o.x - w, ...ay], [ax[0], o.y + o.h, ax[1]], [ax[0], o.y - h, ax[1]])
        }
        const overlaps = (x, y) => others.some(o =>
            x < o.x + o.w && x + w > o.x && y < o.y + o.h && y + h > o.y)
        let best = null, bestD = Infinity
        for (const [x, y, caught] of cands) {
            if (overlaps(x, y)) continue
            const d = Math.hypot(x - lx, y - ly) - (caught ? catchDist : 0)
            if (d < bestD) { bestD = d; best = { x: Math.round(x), y: Math.round(y) } }
        }
        return best
    }
    // Box px (the dragged rect's top-left) -> layout px.
    function toLayout(rx, ry) {
        const L = layoutBox.layout
        return { x: (rx - L.ox) / L.fit + L.minX, y: ry / L.fit + L.minY }
    }
    function drop(name, rx, ry) {
        const p = layoutBox.toLayout(rx, ry)
        const s = layoutBox.snap(name, p.x, p.y)
        const me = layoutBox.layout.items.find(i => i.name === name)
        if (!s || !me || (s.x === me.x && s.y === me.y)) return
        DisplayConfig.applyPosition(name, s.x, s.y)
    }

    // The snapped spot while dragging (set by the dragged
    // box), drawn as an outline.
    property var ghost: null
    Rectangle {
        visible: layoutBox.ghost !== null
        x: layoutBox.ghost ? (layoutBox.ghost.x - layoutBox.layout.minX) * layoutBox.layout.fit + layoutBox.layout.ox : 0
        y: layoutBox.ghost ? (layoutBox.ghost.y - layoutBox.layout.minY) * layoutBox.layout.fit : 0
        width: layoutBox.ghost ? layoutBox.ghost.w * layoutBox.layout.fit : 0
        height: layoutBox.ghost ? layoutBox.ghost.h * layoutBox.layout.fit : 0
        radius: Theme.controlRadius
        color: "transparent"
        border.width: 1
        border.color: Theme.accent
        opacity: 0.8
    }

    Repeater {
        model: layoutBox.rects

        delegate: Rectangle {
            id: monRect
            required property var modelData
            // Offset while being dragged (box px).
            property real dragDX: 0
            property real dragDY: 0
            readonly property bool draggable: monRect.modelData.movable
                && layoutBox.rects.filter(r => r.movable).length > 1
            x: modelData.rx + dragDX
            y: modelData.ry + dragDY
            z: dragArea.dragging ? 1 : 0
            opacity: dragArea.dragging ? 0.85 : monRect.modelData.disabled ? 0.55 : 1
            // Fill only, like the Control Center's tiles --
            // so touching monitors keep a hairline gap
            // between them instead of merging into one box.
            width: Math.max(2, modelData.rw - 3)
            height: Math.max(2, modelData.rh - 3)
            radius: Theme.controlRadius
            readonly property bool selected: layoutBox.selected === modelData.name
            color: monRect.selected ? Theme.selectedFill
                : monRect.modelData.disabled ? "transparent"
                : dragArea.containsMouse ? Theme.hoverFill : Theme.controlFill
            border.width: monRect.modelData.disabled ? 1 : 0
            border.color: Theme.surfaceBorder

            // Click selects; past a few px it's a drag instead
            // (and selects too). Positions are taken in
            // layoutBox's coordinates, since this box moves
            // under the pointer while dragged.
            MouseArea {
                id: dragArea
                anchors.fill: parent
                // Nothing to set on an output that's off.
                enabled: !monRect.modelData.disabled
                hoverEnabled: true
                cursorShape: dragArea.dragging ? Qt.ClosedHandCursor : Qt.PointingHandCursor
                property bool dragging: false
                property point start
                onPressed: (mouse) => {
                    dragArea.start = mapToItem(layoutBox, mouse.x, mouse.y)
                    dragArea.dragging = false
                }
                onPositionChanged: (mouse) => {
                    if (!pressed || !monRect.draggable) return
                    const p = mapToItem(layoutBox, mouse.x, mouse.y)
                    const dx = p.x - dragArea.start.x, dy = p.y - dragArea.start.y
                    if (!dragArea.dragging && Math.hypot(dx, dy) < 4) return
                    dragArea.dragging = true
                    layoutBox.picked(monRect.modelData.name)
                    monRect.dragDX = dx
                    monRect.dragDY = dy
                    const l = layoutBox.toLayout(monRect.modelData.rx + dx, monRect.modelData.ry + dy)
                    const s = layoutBox.snap(monRect.modelData.name, l.x, l.y)
                    const me = layoutBox.layout.items.find(i => i.name === monRect.modelData.name)
                    layoutBox.ghost = s && me ? { x: s.x, y: s.y, w: me.w, h: me.h } : null
                }
                onReleased: {
                    if (dragArea.dragging) {
                        layoutBox.drop(monRect.modelData.name,
                            monRect.modelData.rx + monRect.dragDX, monRect.modelData.ry + monRect.dragDY)
                    } else {
                        layoutBox.picked(monRect.modelData.name)
                    }
                    dragArea.dragging = false
                    monRect.dragDX = 0
                    monRect.dragDY = 0
                    layoutBox.ghost = null
                }
                onCanceled: {
                    dragArea.dragging = false
                    monRect.dragDX = 0
                    monRect.dragDY = 0
                    layoutBox.ghost = null
                }
            }

            // Four corners rather than a centered label so a
            // single small box can carry brand, model,
            // output name, and capability badges all at
            // once without any of them competing for the
            // same line -- there's no room in a box this
            // size (as little as ~100x80px with 3+ monitors)
            // for a normal multi-line layout.
            Text {
                anchors.top: parent.top
                anchors.left: parent.left
                anchors.margins: 6
                // Full width rather than sharing with the
                // model corner when there's no model text
                // to share with (the "Built-in Display"
                // label set in place of brand for the
                // laptop panel, which leaves model blank).
                width: (monRect.modelData.model ? parent.width / 2 - 2 : parent.width - 12)
                text: monRect.modelData.brand
                color: Theme.text
                font.family: Theme.uiFontFamily
                font.pixelSize: Theme.fontSize - 3
                font.bold: true
                elide: Text.ElideRight
            }
            Text {
                anchors.top: parent.top
                anchors.right: parent.right
                anchors.margins: 6
                width: parent.width / 2 - 2
                horizontalAlignment: Text.AlignRight
                text: monRect.modelData.model
                color: Theme.textMuted
                font.family: Theme.uiFontFamily
                font.pixelSize: Theme.fontSize - 4
                elide: Text.ElideRight
            }
            Text {
                anchors.bottom: parent.bottom
                anchors.left: parent.left
                anchors.margins: 6
                width: parent.width / 2 - 2
                text: monRect.modelData.name
                color: monRect.selected ? Theme.text : Theme.textMuted
                font.family: Theme.uiFontFamily
                font.pixelSize: Theme.fontSize - 4
                elide: Text.ElideRight
            }
            Row {
                anchors.bottom: parent.bottom
                anchors.right: parent.right
                anchors.margins: 6
                spacing: 2

                Text {
                    visible: monRect.modelData.vrrCapable
                    text: "VRR"
                    color: Theme.accent
                    font.family: Theme.uiFontFamily
                    font.pixelSize: Theme.fontSize - 4
                }
                Text {
                    visible: monRect.modelData.hdrCapable
                    text: "HDR"
                    color: Theme.accent
                    font.family: Theme.uiFontFamily
                    font.pixelSize: Theme.fontSize - 4
                }
            }

            // Marks whichever box is this bar's own screen --
            // distinct from monRect.selected (click-driven,
            // defaults to this same box but can be pointed at
            // any monitor) since the two can diverge once
            // another box is clicked.
            Text {
                visible: monRect.modelData.isCurrent || monRect.modelData.disabled
                anchors.centerIn: parent
                width: parent.width - 8
                horizontalAlignment: Text.AlignHCenter
                elide: Text.ElideRight
                text: monRect.modelData.disabled ? monRect.modelData.offText : "This screen"
                color: Theme.textDim
                font.family: Theme.uiFontFamily
                font.pixelSize: Theme.fontSize - 4
            }
        }
    }

    Text {
        visible: layoutBox.rects.length === 0
        anchors.centerIn: parent
        text: "No monitors detected"
        color: Theme.textDim
        font.family: Theme.uiFontFamily
        font.pixelSize: Theme.fontSize - 1
    }
}
