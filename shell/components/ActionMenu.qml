// What can be done with the thing you are on, from its button or its key
// (Raycast's ⌘K). Drawn on the card every menu shares (ui/MenuCard), grown
// from the button. Type to narrow it; ↑↓ ↵ to run; Esc closes. Items can
// carry their own shortcut, or `chosen` for the one in force.
//
//   ActionMenu {
//       anchorItem: actionsButton                 // what it grows out of
//       items: [{ id: "copy", label: "Copy", glyph: "…", keys: ["⇧", "↵"], danger: false, section: "Entry" }]
//       onPicked: id => …
//   }
//   menu.toggle()   menu.key(event) → handled?
import QtQuick
import qs.config
import qs.components.ui
import "ui/contextMenu.mjs" as Menu

Item {
    id: menu

    property Item anchorItem
    property var items: []
    property string title: "Actions"
    property bool open: false
    property real menuW: 300
    property real maxH: 420
    property bool below: false          // open downward (from a control at the top)
    signal picked(string id)

    anchors.fill: parent
    visible: frame.k > 0 || open
    z: 30

    function toggle() { open = !open; }
    onOpenChanged: {
        query = "";
        byKeys = false;
        mouse.from = null;
        Qt.callLater(light);
        if (open) from = anchorItem ? anchorItem.mapToItem(menu, 0, 0, anchorItem.width, anchorItem.height) : Qt.rect(width - Theme.s5, height - Theme.s5, Theme.s5, Theme.s5);
    }

    property string query: ""
    readonly property var rows: {
        const q = query.toLowerCase().trim(), out = [];
        let section = "";
        for (const i of items) {
            if (q && !i.label.toLowerCase().includes(q) && !(i.section || "").toLowerCase().includes(q)) continue;
            if (!q && i.section && i.section !== section) out.push({ kind: "label", text: section = i.section });
            out.push(Object.assign({ kind: "item" }, i, { text: i.label }));
        }
        return out.length ? out : [{ kind: "label", text: "Nothing matches" }];
    }
    readonly property bool lead: rows.some(r => !!r.glyph)
    property int sel: 0
    property bool byKeys: false
    property string at: ""
    property Item lit: null
    function put(i) { sel = i; at = (rows[Math.max(0, i)] || {}).text || ""; Qt.callLater(light); }
    function light() { list.forceLayout(); lit = sel >= 0 ? list.itemAtIndex(sel) : null; }
    onRowsChanged: { put(Menu.first(rows)); list.positionViewAtBeginning(); }

    // Keys from whoever owns the keyboard. Returns true if handled.
    function key(event) {
        if (!open) return false;
        const k = event.key;
        if (k === Qt.Key_Escape) { open = false; }
        else if (k === Qt.Key_Return || k === Qt.Key_Enter) run(sel);
        else if (k === Qt.Key_Down) go(Menu.step(rows, sel, 1));
        else if (k === Qt.Key_Up) go(Menu.step(rows, sel, -1));
        else if (k === Qt.Key_Home) go(Menu.first(rows));
        else if (k === Qt.Key_End) go(Menu.last(rows));
        else if (k === Qt.Key_PageUp || k === Qt.Key_PageDown) {
            const dir = k === Qt.Key_PageUp ? -1 : 1, end = dir < 0 ? Menu.first(rows) : Menu.last(rows);
            let i = sel;
            for (let n = 0; n < 5 && i !== end; n++) i = Menu.step(rows, i, dir);
            go(i);
        }
        else if (k === Qt.Key_Backspace) query = query.slice(0, -1);
        else if (event.text && event.text.length === 1 && event.text >= " " && !(event.modifiers & Qt.ControlModifier)) query += event.text;
        else if (event.modifiers & Qt.ControlModifier) { open = false; return k === Qt.Key_K; }
        return true;
    }
    function go(i) {
        byKeys = true;
        mouse.from = null;
        put(i);
        if (i === Menu.first(rows)) list.positionViewAtBeginning();
        else list.positionViewAtIndex(i, ListView.Contain);
    }
    function run(i) {
        const it = rows[i];
        if (!Menu.actionable(it)) return;
        open = false;
        picked(it.id);
    }

    property rect from: Qt.rect(0, 0, 0, 0)
    readonly property real roomW: width - Theme.s2 * 2
    readonly property real roomH: below ? height - from.y - from.height - Theme.s1 - Theme.s2 : from.y - Theme.s1 - Theme.s2
    // Opens upward from the button (or downward, `below`), right edges aligned.
    readonly property real cardW: Math.min(Theme.sp(menuW), roomW)
    readonly property real cardH: Math.min(Theme.sp(maxH), head.height + list.contentHeight + frame.pad * 2, Math.max(roomH, Math.min(Theme.sp(160), height - Theme.s2 * 2)))
    readonly property real toX: Math.max(Theme.s2, Math.min(width - cardW - Theme.s2, from.x + from.width - cardW))
    readonly property real toY: below ? Math.min(height - cardH - Theme.s2, from.y + from.height + Theme.s1) : Math.max(Theme.s2, from.y - cardH - Theme.s1)

    // A click outside closes it.
    MouseArea {
        anchors.fill: parent
        enabled: menu.open
        onClicked: menu.open = false
        Accessible.ignored: true
    }

    MenuCard {
        id: frame
        shown: menu.open
        title: menu.title
        x: menu.toX
        y: menu.toY
        width: menu.cardW
        height: menu.cardH
        originX: Math.max(0, Math.min(width, menu.from.x + menu.from.width / 2 - x))
        originY: menu.below ? 0 : height

        HoverHandler {
            id: mouse
            property var from: null
            onPointChanged: {
                const p = point.position;
                if (!hovered) return;
                if (!from) { from = Qt.point(p.x, p.y); return; }
                if (Math.abs(p.x - from.x) + Math.abs(p.y - from.y) < 2) return;
                const i = list.indexAt(p.x - list.x, p.y - list.y + list.contentY);
                if (p.y < list.y || !Menu.actionable(menu.rows[i])) return;
                menu.byKeys = false;
                menu.put(i);
            }
        }

        Label {
            id: head
            x: frame.pad + Theme.s2
            y: frame.pad
            width: frame.width - x * 2
            height: Theme.sp(30)
            verticalAlignment: Text.AlignVCenter
            elide: Text.ElideRight
            text: menu.query || menu.title
            size: menu.query ? Theme.tBody : Theme.tFootnote
            weight: menu.query ? Theme.wRegular : Theme.wSemibold
            color: menu.query ? Theme.textPrimary : Theme.textTertiary
        }
        ListView {
            id: list
            x: frame.pad
            y: frame.pad + head.height
            width: frame.width - frame.pad * 2
            height: frame.height - y - frame.pad
            clip: true
            interactive: contentHeight > height
            boundsBehavior: Flickable.StopAtBounds
            model: menu.rows
            MenuHighlight {
                parent: list.contentItem
                ring: menu.byKeys
                target: menu.lit
                pressed: !!menu.lit && menu.lit.pressed
            }
            delegate: MenuRow {
                required property var modelData
                required property int index
                width: ListView.view.width
                kind: modelData.kind
                lead: menu.lead
                glyph: modelData.glyph || ""
                text: modelData.text
                keys: modelData.keys || []
                chosen: !!modelData.chosen
                danger: !!modelData.danger
                selected: menu.sel === index
                onActivated: menu.run(index)
            }
        }
        ScrollFade { flickable: list }
        Spoken { live: menu.open && menu.byKeys; text: menu.at }
    }
}
