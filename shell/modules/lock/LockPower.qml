import QtQuick
import qs.config
import qs.components
import qs.components.ui as Ui
import qs.services
import "../../services/powerActions.mjs" as Actions
import "lockKeys.mjs" as LockKeys

Item {
    id: power
    property Item host: parent
    property bool awake: true
    property bool away: false
    property bool near: zone.hovered
    property bool open: false
    property bool shown: false
    property var pending: null
    readonly property bool wanted: !away && (open || stop.activeFocus || (near && awake))
    readonly property var ids: PowerActions.offered.split(" ")
    readonly property Item rows: menu.item ? menu.item.rows : null
    signal typed(var event)

    width: Theme.sp(220); height: Theme.sp(180)
    onWantedChanged: {
        if (wanted) { linger.stop(); shown = true; PowerActions.refresh(); }
        else if (away) { linger.stop(); shown = false; }
        else linger.restart();
    }
    onAwayChanged: if (away) close(false)
    onAwakeChanged: if (!awake && !pending) close(false)
    Timer { id: linger; interval: Theme.hoverLeaveMs; onTriggered: power.shown = false }

    function covers(from, p) {
        return stop.contains(stop.mapFromItem(from, p)) || (open && !!menu.item && menu.item.contains(menu.item.mapFromItem(from, p)));
    }
    function boxes() {
        const box = i => { const p = i.mapToItem(host, 0, 0); return [p.x, p.y, i.width, i.height]; };
        const out = { stop: box(stop) };
        if (rows) ids.forEach((id, i) => { const r = rows.row(i); if (r) out[id] = box(r); });
        return out;
    }
    function focusStop() { stop.forceActiveFocus(Qt.TabFocusReason); }
    function toggle() {
        if (open) close(true);
        else if (stop.activeFocus) enter(0);
        else show();
    }
    function show() {
        if (away || open) return;
        PowerActions.notice = "";
        PowerActions.refresh();
        open = true;
    }
    function enter(at) {
        show();
        const row = rows ? rows.row(at < 0 ? ids.length - 1 : at) : null;
        if (row) row.forceActiveFocus(Qt.TabFocusReason);
    }
    function close(back) {
        if (pending) { pending = null; sheet.active = false; }
        if (!open) return;
        const inside = !!rows && rows.keyed;
        open = false;
        PowerActions.forget();
        if (inside && back) focusStop();
    }
    function leave(forward) {
        close(true);
        const to = stop.nextItemInFocusChain(forward);
        if (to) to.forceActiveFocus(forward ? Qt.TabFocusReason : Qt.BacktabFocusReason);
    }
    function rowKey(at, e) {
        const to = LockKeys.inMenu(e, at, ids.length);
        if (to === null) return;
        e.accepted = true;
        if (to === "close") close(true);
        else if (to === "next" || to === "previous") leave(to === "next");
        else enter(to);
    }
    function choose(id) { PowerActions.request(id, power); }
    function confirmPower(verdict) {
        if (away || !open) return;
        pending = verdict;
        sheet.active = true;
        sheet.item.returnFocus = rows ? rows.focused : null;
        sheet.item.open();
    }

    Connections {
        target: Goodbye
        function onKindChanged() { if (Goodbye.kind === "" && PowerActions.notice === "") power.close(false); }
    }
    Connections {
        target: PowerActions
        function onNoticeChanged() { if (power.open && PowerActions.notice !== "") Announce.say(PowerActions.notice, { key: "power", lock: true }); }
    }
    Accessible.role: Accessible.Grouping
    Accessible.name: "Power"

    HoverHandler { id: zone }

    Pressable {
        id: stop
        anchors { right: parent.right; bottom: parent.bottom; rightMargin: 26; bottomMargin: Theme.s5 }
        width: Theme.sp(40); height: width
        cornerRadius: height / 2
        label: "Power"
        Accessible.role: Accessible.ButtonMenu
        Accessible.description: power.open ? "Menu open" : ""
        onActivated: power.toggle()
        onKeyPressed: e => {
            if (e.key !== Qt.Key_Up && e.key !== Qt.Key_Down) return;
            power.enter(e.key === Qt.Key_Down ? 0 : -1);
            e.accepted = true;
        }
        Loader {
            id: face
            anchors.fill: parent
            opacity: power.shown ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: power.shown ? Theme.enterMs : Theme.exitMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
            active: power.shown || opacity > 0
            sourceComponent: Rectangle {
                radius: height / 2
                color: Theme.glassIsland
                border { width: 1; color: Theme.menuEdge }
                Rectangle { anchors.fill: parent; radius: height / 2; color: stop.hovered || power.open ? Theme.wash(3) : "transparent"; Behavior on color { ColorAnimation { duration: Theme.hoverMs } } }
                Icon { anchors.centerIn: parent; name: "power"; size: Theme.sp(Theme.glyphM); color: Theme.textPrimary }
            }
        }
    }

    Loader {
        id: menu
        anchors { right: stop.right; bottom: stop.top; bottomMargin: Theme.s2 }
        opacity: power.open ? 1 : 0
        scale: power.open || Theme.reduceMotion ? 1 : 0.96
        transformOrigin: Item.BottomRight
        Behavior on opacity { NumberAnimation { duration: power.open ? Theme.enterMs : Theme.exitMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
        Behavior on scale { NumberAnimation { duration: power.open ? Theme.enterMs : Theme.exitMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
        active: power.open || opacity > 0
        enabled: power.open
        sourceComponent: Ui.MenuSurface {
            readonly property alias rows: list
            radius: Theme.r3
            width: list.width + 2 * Theme.s1
            height: list.height + 2 * Theme.s1
            Accessible.role: Accessible.PopupMenu
            Accessible.name: "Power"
            Column {
                id: list
                x: Theme.s1; y: Theme.s1
                width: Theme.sp(216)
                readonly property Item focused: { for (let i = 0; i < each.count; i++) { const r = row(i); if (r && r.activeFocus) return r; } return null; }
                readonly property bool keyed: focused !== null
                function row(i) { const slot = each.itemAt(i); return slot ? slot.row : null; }
                Item {
                    width: parent.width
                    height: said.text === "" ? 0 : said.implicitHeight + Theme.s4
                    visible: height > 0
                    Label {
                        id: said
                        x: Theme.s2; y: Theme.s2
                        width: parent.width - 2 * x
                        text: PowerActions.notice
                        wrapMode: Text.Wrap
                        size: Theme.tSub
                        color: Theme.textSecondary
                    }
                }
                Repeater {
                    id: each
                    model: power.ids
                    Column {
                        id: slot
                        required property int index
                        required property string modelData
                        readonly property alias row: choice
                        readonly property var act: Actions.action(modelData) || Actions.ACTIONS.screens
                        width: list.width
                        Item {
                            visible: slot.act.ends && slot.index > 0 && !Actions.action(power.ids[slot.index - 1])?.ends
                            width: parent.width; height: Theme.s2 + 1
                            Rectangle { anchors.verticalCenter: parent.verticalCenter; x: Theme.s2; width: parent.width - 2 * x; height: 1; color: Theme.menuEdge }
                        }
                        LockPowerRow {
                            id: choice
                            width: parent.width
                            glyph: slot.act.glyph
                            label: Actions.sentence(slot.act.label)
                            onActivated: power.choose(slot.modelData)
                            onKeyPressed: e => power.rowKey(slot.index, e)
                        }
                    }
                }
            }
        }
    }

    Loader {
        id: sheet
        active: false
        sourceComponent: ConfirmationDialog {
            parent: power.host
            title: power.pending ? power.pending.title : ""
            message: power.pending ? power.pending.message : ""
            confirmLabel: power.pending ? power.pending.confirm : ""
            destructive: !!power.pending && power.pending.ends
            onConfirmed: { const v = power.pending; power.pending = null; if (v && !power.away) PowerActions.act(v.id, v.ticket); }
            onRejected: power.pending = null
            onKeyPressed: e => power.typed(e)
        }
    }
}
