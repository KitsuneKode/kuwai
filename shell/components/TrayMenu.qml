// A tray icon's menu, drawn by kuwai instead of Qt's native QMenu (which
// ignored the theme: grey Fusion rows, square corners). The entries come from
// the app over D-Bus (QsMenuOpener); this only draws and triggers them.
//
// One glass card below the icon: rows with the app's icons, check and radio
// marks, hairline separators. A submenu opens *in place* (the rows slide over,
// "‹ Back" returns), Apple's drill-down rather than cascading popups that
// fall off the island. It grows from the icon (scale 0.96 → 1 from the top,
// 160 ms ease-out) and leaves quicker; a click outside closes it.
//
//   TrayMenu { id: m; anchorItem: icon; handle: trayItem.menu; window: islandWindow }
//   m.open = true
//
// Or a menu of your own, same look and behaviour:
//   TrayMenu { anchorItem: chip; items: [{ text: "Check again", glyph: "…", triggered: () => … },
//                                         { isSeparator: true }, { text: "…", keepOpen: true, … }] }
import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Widgets
import qs.config
import qs.components.ui
import "../services/keynav.mjs" as Nav

Item {
    id: tm
    property Item anchorItem
    property var handle                 // the root menu (SystemTrayItem.menu)
    property var items: null            // or plain actions: { text, glyph, enabled, isSeparator, keepOpen, danger, triggered }
    property var window                 // the island window (focus grab, menu count)
    property bool open: false
    property bool preview: false
    property bool sticky: false
    readonly property bool pinned: sticky && open && !preview
    function showPreview() {
        if (open || !anchorHovered) return;
        preview = true;
        open = true;
    }
    function togglePinned(keys) {
        if (open && !preview) { close(); return; }
        preview = false;
        if (keys) openByKeys();
        else open = true;
    }
    property bool counted: false
    function count(on) {
        if (!window || window.menus === undefined) return;
        if (on && !counted) { counted = true; window.menus++; }
        else if (!on && counted) { counted = false; window.menus = Math.max(0, window.menus - 1); }
    }
    Component.onDestruction: count(false)
    property bool anchorHovered: false   // the pointer is on the icon that opened it
    property var stack: []              // submenus drilled into: [{ entry, title }]
    readonly property var current: stack.length ? stack[stack.length - 1].entry : handle
    signal closed()
    property bool byKeys: false
    function openByKeys() { byKeys = true; open = true; Qt.callLater(() => { if (!tm.open || !tm.byKeys) return; card.forceActiveFocus(Qt.TabFocusReason); tm.lightFirst(); }); }
    function rowAt(i) { return list.itemAtIndex(i); }
    function lightFirst() { const i = keys.move(Qt.Key_Home); list.hoverRow = i >= 0 ? rowAt(i) : null; }

    width: 0; height: 0
    onOpenChanged: {
        count(open);
        if (open) { stack = []; list.hoverRow = null; aim(); k.target = 1; }
        else { k.target = 0; byKeys = false; preview = false; closed(); }
    }
    function close() { open = false; }
    property real originX: (pop.implicitWidth - 24) / 2
    function originFor(centre, menuW, roomW) {
        const half = (menuW - 24) / 2;
        if (!(roomW > 0) || !Number.isFinite(centre)) return half;
        const left = Math.max(0, Math.min(roomW - menuW, centre - menuW / 2));
        return Math.max(0, Math.min(menuW - 24, centre - left - 12));
    }
    function aim() {
        const a = anchorItem;
        originX = a ? originFor(a.mapToItem(null, a.width / 2, 0).x, pop.implicitWidth, a.Window.width) : (pop.implicitWidth - 24) / 2;
    }
    function slideIn() { if (!Theme.reduceMotion) slide.restart(); }
    function trigger(entry) {
        if (!entry || !entry.enabled || entry.isSeparator) return;
        if (entry.hasChildren) { stack = [...stack, { entry: entry, title: entry.text }]; slideIn(); if (byKeys) Qt.callLater(lightFirst); return; }
        entry.triggered();
        if (!entry.keepOpen) close();
        else if (byKeys && open) Qt.callLater(() => { if (tm.open && tm.byKeys) tm.lightFirst(); });
    }
    function back() { if (stack.length) { stack = stack.slice(0, -1); slideIn(); if (byKeys) Qt.callLater(lightFirst); } }

    // 0 hidden → 1 shown: 160 ms ease-out in, 110 ms out.
    QtObject {
        id: k
        property real target: 0
        property real value: 0
        Behavior on value { NumberAnimation { duration: Theme.reduceMotion ? 0 : k.target > 0 ? Theme.menuInMs : Theme.menuOutMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
        onTargetChanged: value = target
    }

    QsMenuOpener { id: opener; menu: tm.items && !tm.stack.length ? null : (tm.current || null) }

    PopupWindow {
        id: pop
        visible: tm.anchorItem !== null && (tm.open || k.value > 0.01)
        color: "transparent"
        anchor.item: tm.anchorItem
        anchor.edges: Edges.Bottom
        anchor.gravity: Edges.Bottom
        anchor.margins.top: 10
        implicitWidth: Theme.sp(260)
        implicitHeight: Math.min(560, card.implicitHeight) + 24

        readonly property bool pointed: cardHover.hovered || backArea.containsMouse || !!list.hoverRow?.underPointer || tm.anchorHovered
        Timer {
            interval: 650
            running: tm.open && !tm.pinned && !tm.byKeys && !pop.pointed
            onTriggered: if (!pop.pointed && !tm.pinned && !tm.byKeys) tm.close()
        }
        HyprlandFocusGrab {
            windows: [pop, ...(tm.window ? [tm.window] : [])]
            active: tm.open && !tm.preview && pop.visible
            onCleared: if (tm.open && !tm.preview) tm.close()
        }

        Item {
            id: card
            x: 12; y: 4
            width: pop.implicitWidth - 24
            implicitHeight: list.contentHeight + (tm.stack.length ? header.height + 4 : 0) + 12
            height: Math.min(560, implicitHeight)
            opacity: k.value
            readonly property real grow: Theme.reduceMotion ? 1 : 0.96 + 0.04 * k.value
            transform: Scale { origin.x: tm.originX; origin.y: 0; xScale: card.grow; yScale: card.grow }
            HoverHandler { id: cardHover }
            Accessible.role: Accessible.PopupMenu
            Accessible.name: tm.stack.length ? (tm.stack[tm.stack.length - 1].title || "Menu").replace(/_/g, "") : "Menu"
            ListKeys {
                id: keys
                count: list.count
                current: list.hoverRow ? list.indexOf(list.hoverRow) : -1
                page: 6
                skip: i => { const r = tm.rowAt(i); return !r || !r.can || r.sep || r.heading; }
                labels: i => { const r = tm.rowAt(i); return r ? r.text : ""; }
                onMoved: i => { list.hoverRow = tm.rowAt(i); list.positionViewAtIndex(i, ListView.Contain); }
                onActivated: i => { const r = tm.rowAt(i); if (r) tm.trigger(r.e); }
                function move(key) { return Nav.move(key, keys.current, keys.count, keys.options()); }
            }
            Keys.onPressed: e => {
                if (e.key === Qt.Key_Escape) tm.close();
                else if ((e.key === Qt.Key_Left || e.key === Qt.Key_Backspace) && tm.stack.length) tm.back();
                else if (e.key === Qt.Key_Right && list.hoverRow && list.hoverRow.submenu) tm.trigger(list.hoverRow.e);
                else if (!keys.handle(e)) return;
                if (tm.open) tm.byKeys = true;
                e.accepted = true;
            }

            MenuSurface { anchors.fill: parent }

            // Submenu header.
            Item {
                id: header
                visible: tm.stack.length > 0
                x: 6; y: 6
                width: card.width - 12; height: visible ? Theme.sp(30) : 0
                Rectangle { anchors.fill: parent; radius: Theme.r1; color: backArea.containsMouse ? Theme.pill : "transparent"; Behavior on color { ColorAnimation { duration: Theme.hoverMs } } }
                Row {
                    anchors { left: parent.left; leftMargin: 8; verticalCenter: parent.verticalCenter }
                    spacing: 6
                    Icon { anchors.verticalCenter: parent.verticalCenter; color: Theme.accent; name: "caret-left"; size: Theme.sp(Theme.glyphS) }
                    Label { anchors.verticalCenter: parent.verticalCenter; text: tm.stack.length ? (tm.stack[tm.stack.length - 1].title || "Back").replace(/_/g, "") : ""; size: Theme.tBody; weight: Theme.wSemibold }
                }
                MouseArea { id: backArea; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: tm.back() }
                activeFocusOnTab: tm.byKeys && visible
                Keys.onPressed: e => { if (e.key === Qt.Key_Space || e.key === Qt.Key_Return || e.key === Qt.Key_Enter) { tm.back(); card.forceActiveFocus(Qt.TabFocusReason); e.accepted = true; } }
                FocusRing { cornerRadius: Theme.r1 }
                Accessible.role: Accessible.Button
                Accessible.name: "Back"
                Accessible.description: tm.stack.length ? (tm.stack[tm.stack.length - 1].title || "").replace(/_/g, "") : ""
                Accessible.onPressAction: tm.back()
            }

            ListView {
                id: list
                x: 6
                y: header.visible ? header.y + header.height + 2 : 6
                width: card.width - 12
                height: card.height - y - 6
                clip: true
                interactive: contentHeight > height
                boundsBehavior: Flickable.StopAtBounds
                model: tm.items && !tm.stack.length ? tm.items.map(i => Object.assign({ enabled: true, isSeparator: false, hasChildren: false, buttonType: QsMenuButtonType.None, icon: "" }, i)) : opener.children
                transform: Translate { id: drift; x: 0 }
                SequentialAnimation {
                    id: slide
                    NumberAnimation { target: drift; property: "x"; from: Theme.s2; to: 0; duration: Theme.enterMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut }
                }

                // One highlight for the menu (fluid hover): it glides from row to
                // row under the pointer, neutral like ActionMenu's (no accent
                // flood on every row passed over); disabled rows don't light.
                property Item hoverRow: null
                function indexOf(row) { for (let i = 0; i < count; i++) if (itemAtIndex(i) === row) return i; return -1; }
                FluidHighlight {
                    parent: list.contentItem
                    radius: Theme.r1
                    target: list.hoverRow
                    ring: tm.byKeys
                    instant: true
                    fill: list.hoverRow?.pressed ? Theme.wash(3) : Theme.wash(2)
                    edge: Theme.menuEdge
                }

                delegate: MenuRow {
                    id: row
                    required property var modelData
                    // (null for a moment while the list is replaced: a Wi-Fi scan, a device connecting)
                    readonly property var e: modelData || ({ isSeparator: true, enabled: false, text: "", hasChildren: false })
                    width: list.width
                    kind: e.isSeparator ? "separator"
                        : e.buttonType === QsMenuButtonType.RadioButton ? "radio"
                        : e.buttonType === QsMenuButtonType.CheckBox ? "check" : "item"
                    checked: e.checkState === Qt.Checked
                    glyph: e.glyph || ""
                    icon: e.icon || ""
                    symbol: tm.items && !tm.stack.length ? e.symbol || "" : ""
                    // Mnemonic underscores ("_Quit") are for keyboard menus.
                    text: (e.text || "").replace(/_(?!_)/g, "")
                    submenu: !!e.hasChildren
                    danger: !!e.danger
                    can: !!e.enabled
                    selected: list.hoverRow === row
                    onPointed: on => {
                        if (on && row.can) { tm.byKeys = false; list.hoverRow = row; }
                        else if (list.hoverRow === row) list.hoverRow = null;
                    }
                    onActivated: tm.trigger(row.e)
                }
            }
        }
    }
}
