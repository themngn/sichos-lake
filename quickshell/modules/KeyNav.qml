import QtQuick

// Keyboard navigation for a bar popup page. A popup surface never gets
// keyboard focus of its own, so while `active` the owner makes this
// ShellState.keySink and the bar forwards every key to handleKey() -- the
// same route a Wi-Fi password field takes. The controls taking part each
// carry a KeyFocus (its ring, name and actions), which registers here.
//
// Arrows move spatially (nearest control in that direction, by centers
// mapped into `space`), Tab / Shift+Tab in reading order; Left/Right adjust
// a control that has `adjust` (a slider) instead of moving off it. Enter /
// Space = the control's click, Shift+Enter or the Menu key = its right-click
// (the page behind it), Esc = backRequested(). Only what's visible counts, so a
// page that isn't showing contributes nothing.
QtObject {
    id: nav
    property Item space: null
    property bool active: false
    property var items: []
    property Item current: null
    signal backRequested()

    // Focus shows on the first control as soon as the keyboard is in, so
    // it's clear the keys go here.
    onActiveChanged: {
        if (nav.active) Qt.callLater(nav.first)
        else nav.current = null
    }

    function register(k) { nav.items = nav.items.concat([k]) }
    function unregister(k) {
        nav.items = nav.items.filter(i => i !== k)
        if (nav.current === k) nav.current = null
    }

    function _usable() {
        return nav.items.filter(k => k.visible && k.width > 0 && k.height > 0 && k.keyEnabled)
    }
    function _center(k) {
        return k.mapToItem(nav.space, k.width / 2, k.height / 2)
    }
    // Reading order: rows (centers within 8px of each other), then left to right.
    function _ordered() {
        return nav._usable().map(k => ({ k: k, p: nav._center(k) }))
            .sort((a, b) => Math.abs(a.p.y - b.p.y) > 8 ? a.p.y - b.p.y : a.p.x - b.p.x)
            .map(e => e.k)
    }
    function first() {
        const o = nav._ordered()
        nav.current = o.length ? o[0] : null
    }
    function step(d) {
        const o = nav._ordered()
        if (o.length === 0) { nav.current = null; return }
        const i = o.indexOf(nav.current)
        nav.current = i < 0 ? o[0] : o[(i + d + o.length) % o.length]
    }
    // Nearest control whose center lies in (dx, dy)'s direction; the
    // off-axis distance counts double, so a move stays in its row/column
    // when there's something there.
    function move(dx, dy) {
        if (!nav.current || !nav.current.visible) { nav.first(); return }
        const c = nav._center(nav.current)
        let best = null, bestScore = Infinity
        for (const k of nav._usable()) {
            if (k === nav.current) continue
            const p = nav._center(k)
            const along = (p.x - c.x) * dx + (p.y - c.y) * dy
            if (along <= 4) continue
            const across = Math.abs((p.x - c.x) * dy) + Math.abs((p.y - c.y) * dx)
            const score = along + 2 * across
            if (score < bestScore) { bestScore = score; best = k }
        }
        if (best) nav.current = best
    }

    function handleKey(event) {
        const k = event.key
        if (k === Qt.Key_Escape) { nav.backRequested(); return }
        // Nothing focused (or it went away, e.g. after a page switch): the
        // key only puts focus on the first control, so it never fires
        // something the user couldn't see was focused.
        if (!nav.current || !nav.current.visible) {
            nav.first()
            return
        }
        const cur = nav.current
        if (!cur) return
        const shift = event.modifiers & Qt.ShiftModifier
        switch (k) {
        case Qt.Key_Tab: nav.step(1); break
        case Qt.Key_Backtab: nav.step(-1); break
        case Qt.Key_Left:
        case Qt.Key_Right: {
            const d = k === Qt.Key_Right ? 1 : -1
            if (cur.adjust) cur.adjust(d)
            else nav.move(d, 0)
            break
        }
        case Qt.Key_Up: nav.move(0, -1); break
        case Qt.Key_Down: nav.move(0, 1); break
        case Qt.Key_Home: nav.first(); break
        case Qt.Key_End: { const o = nav._ordered(); if (o.length) nav.current = o[o.length - 1]; break }
        case Qt.Key_Menu:
            if (cur.openPage) cur.openPage()
            break
        case Qt.Key_Return:
        case Qt.Key_Enter:
        case Qt.Key_Space:
            if (shift && cur.openPage) cur.openPage()
            else if (cur.activate) cur.activate()
            break
        }
    }
}
