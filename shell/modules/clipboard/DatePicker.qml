// When was it copied? A calendar that grows out of its button (the same
// morph as the action menu): quick ranges on the left (Today, Yesterday,
// Last 7 days, This month, Any time), a month on the right whose days carry
// a dot sized by how much was copied that day. Click a day for that day;
// ⇧-click another for the range between. ←→ change month, Esc closes.
//
// Days come from copy times kuwai recorded (and when pins were made):
// cliphist doesn't keep times, so history from before then has no day.
import QtQuick
import qs.config
import qs.components
import qs.services

Item {
    id: dp

    property Item anchorItem
    // Shown while its owner says so (the clipboard panel: mode "date"); it
    // never closes itself, it asks: `dismissed` on Esc, a click outside or a
    // quick range picked.
    property bool open: false
    signal dismissed()
    Accessible.role: Accessible.Dialog
    Accessible.name: "When it was copied"
    property var counts: ({})                 // "YYYY-MM-DD" → entries copied that day
    property real from: 0                     // ms, inclusive; 0 = no lower bound
    property real to: 0                       // ms, exclusive; 0 = no upper bound
    signal picked(real from, real to, string label)

    anchors.fill: parent
    visible: t.value > 0.002 || open
    z: 30

    onOpenChanged: {
        if (open) {
            src = anchorItem ? anchorItem.mapToItem(dp, 0, 0, anchorItem.width, anchorItem.height) : Qt.rect(width - 40, 20, 40, 30);
            const base = from ? new Date(from) : new Date();
            month = new Date(base.getFullYear(), base.getMonth(), 1);
            focusedDay = base;
        }
        t.target = open ? 1 : 0;
        if (Theme.reduceMotion) t.settle();
    }
    property date focusedDay: new Date()
    function key(event) {
        if (!open) return false;
        const k = event.key;
        if (k === Qt.Key_Escape) dismissed();
        else if ((k === Qt.Key_Tab || k === Qt.Key_Backtab) && quickCol.firstRow()) quickCol.firstRow().forceActiveFocus(Qt.TabFocusReason);
        else if (k === Qt.Key_PageUp || k === Qt.Key_PageDown) shift(k === Qt.Key_PageUp ? -1 : 1);
        else if (k === Qt.Key_Return || k === Qt.Key_Enter || k === Qt.Key_Space) pickDay(focusedDay, event.modifiers & Qt.ShiftModifier);
        else {
            let offset;
            if (k === Qt.Key_Left) offset = -1;
            else if (k === Qt.Key_Right) offset = 1;
            else if (k === Qt.Key_Up) offset = -7;
            else if (k === Qt.Key_Down) offset = 7;
            else if (k === Qt.Key_Home) offset = -Dates.lead(focusedDay);
            else if (k === Qt.Key_End) offset = 6 - Dates.lead(focusedDay);
            else return false;
            focusedDay = new Date(focusedDay.getFullYear(), focusedDay.getMonth(), focusedDay.getDate() + offset);
            month = new Date(focusedDay.getFullYear(), focusedDay.getMonth(), 1);
        }
        return true;
    }

    // ── Dates ────────────────────────────────────────────────────────────
    function dayKey(d) { return d.getFullYear() + "-" + String(d.getMonth() + 1).padStart(2, "0") + "-" + String(d.getDate()).padStart(2, "0"); }
    function startOf(d) { return new Date(d.getFullYear(), d.getMonth(), d.getDate()).getTime(); }
    readonly property real day: 86400000
    property date month: new Date()
    function shift(n) {
        month = new Date(month.getFullYear(), month.getMonth() + n, 1);
        const last = new Date(month.getFullYear(), month.getMonth() + 1, 0).getDate();
        focusedDay = new Date(month.getFullYear(), month.getMonth(), Math.min(focusedDay.getDate(), last));
    }
    readonly property var cells: {
        const first = new Date(month.getFullYear(), month.getMonth(), 1);
        const lead = Dates.lead(first);                         // the locale's first day of the week
        const out = [];
        for (let i = 0; i < 42; i++) {
            const d = new Date(first.getFullYear(), first.getMonth(), 1 - lead + i);
            out.push({ d: d, key: dayKey(d), inMonth: d.getMonth() === first.getMonth() });
        }
        return out;
    }
    readonly property int maxCount: Math.max(1, ...Object.values(counts))
    property real anchorDay: 0
    function pickDay(d, extend) {
        focusedDay = d;
        const s = startOf(d);
        if (extend && anchorDay) {
            const a = Math.min(anchorDay, s), end = new Date(Math.max(anchorDay, s));
            const b = new Date(end.getFullYear(), end.getMonth(), end.getDate() + 1).getTime();
            picked(a, b, fmt(a) + " – " + fmt(end.getTime()));
        } else {
            anchorDay = s;
            picked(s, new Date(d.getFullYear(), d.getMonth(), d.getDate() + 1).getTime(), fmt(s));
        }
    }
    function fmt(ms) { return Dates.dayMonth(ms); }
    function quick(id) {
        const now = new Date(), today = startOf(now);
        const at = n => new Date(now.getFullYear(), now.getMonth(), now.getDate() + n).getTime();
        if (id === "today") picked(today, at(1), "Today");
        else if (id === "yesterday") picked(at(-1), today, "Yesterday");
        else if (id.startsWith("ago:")) {
            const n = Number(id.slice(4)), s = at(-n);
            picked(s, at(1 - n), Dates.shortDate(s));
        }
        else if (id === "week") picked(at(-6), at(1), "Last 7 days");
        else if (id === "month") picked(new Date(now.getFullYear(), now.getMonth(), 1).getTime(), at(1), "This month");
        else picked(0, 0, "");
        dismissed();
    }

    // ── Geometry: grows out of its button, downward ──────────────────────
    property rect src: Qt.rect(0, 0, 40, 30)
    readonly property real toW: 420
    readonly property real toH: 316
    readonly property real toX: Math.max(8, Math.min(width - toW - 8, src.x + src.width - toW))
    readonly property real toY: Math.min(height - toH - 8, src.y + src.height + 6)
    Spring { id: t; tier: Theme.springModerate; epsilon: 0.001 }
    function lerp(a, b, k) { return a + (b - a) * k; }

    MouseArea { anchors.fill: parent; enabled: dp.open; onClicked: dp.dismissed() }

    Rectangle {
        id: frame
        x: dp.lerp(dp.src.x, dp.toX, t.value)
        y: dp.lerp(dp.src.y, dp.toY, t.value)
        width: Math.max(1, dp.lerp(dp.src.width, dp.toW, t.value))
        height: Math.max(1, dp.lerp(dp.src.height, dp.toH, t.value))
        radius: dp.lerp(dp.src.height / 2, 16, Math.min(1, t.value))
        color: Theme.sheet(Qt.rgba(0.09, 0.09, 0.105, 0.98))
        border.width: 1
        border.color: Theme.edge(1)
        opacity: Math.min(1, t.value * 4)
        clip: true
        MouseArea { anchors.fill: parent }

        Item {
            width: dp.toW
            height: dp.toH
            x: (frame.width - width) * (1 - Math.min(1, t.value))
            opacity: Math.max(0, Math.min(1, (t.value - 0.45) / 0.4))

            // Quick ranges
            Column {
                id: quickCol
                function firstRow() {
                    for (const c of children) if (c.activeFocusOnTab && c.visible) return c;
                    return null;
                }
                x: 10; y: 12
                width: 118
                spacing: 2
                Repeater {
                    // Today, Yesterday, then the days before by name (Mon 27…),
                    // each with how much was copied that day.
                    model: {
                        const day = 86400000, now = new Date(), today = new Date(now.getFullYear(), now.getMonth(), now.getDate()).getTime();
                        const out = [{ id: "today", t: "Today", ms: today }, { id: "yesterday", t: "Yesterday", ms: today - day }];
                        for (let n = 2; n <= 5; n++) out.push({ id: "ago:" + n, t: Dates.shortDate(today - n * day), ms: today - n * day });
                        out.push({ id: "week", t: "Last 7 days" }, { id: "month", t: "This month" }, { id: "any", t: "Any time" });
                        return out;
                    }
                    Rectangle {
                        id: q
                        required property var modelData
                        width: quickCol.width
                        height: 28
                        radius: Theme.r1
                        activeFocusOnTab: dp.open
                        Accessible.role: Accessible.Button
                        Accessible.name: modelData.t
                        Accessible.onPressAction: dp.quick(modelData.id)
                        Keys.onReturnPressed: dp.quick(modelData.id)
                        Keys.onEnterPressed: dp.quick(modelData.id)
                        Keys.onEscapePressed: dp.dismissed()
                        Keys.onSpacePressed: dp.quick(modelData.id)
                        FocusRing { cornerRadius: Theme.r1 }
                        color: qa.containsMouse || activeFocus ? Theme.accentFill : "transparent"
                        Label { x: 10; anchors.verticalCenter: parent.verticalCenter; text: q.modelData.t; size: Theme.tBody; color: qa.containsMouse || activeFocus ? Theme.accentInk : Theme.textPrimary }
                        Label {
                            readonly property int n: q.modelData.ms ? (dp.counts[dp.dayKey(new Date(q.modelData.ms))] || 0) : 0
                            visible: n > 0
                            anchors { right: parent.right; rightMargin: 10; verticalCenter: parent.verticalCenter }
                            text: n
                            size: Theme.tFootnote
                            rounded: true
                            color: qa.containsMouse || activeFocus ? Theme.accentInk : Theme.textTertiary
                        }
                        MouseArea { id: qa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: dp.quick(q.modelData.id) }
                    }
                }
            }
            Rectangle { x: quickCol.x + quickCol.width + 8; y: 12; width: 1; height: dp.toH - 24; color: Theme.wash(2) }

            // Month
            Item {
                id: cal
                x: quickCol.x + quickCol.width + 18
                y: 10
                width: dp.toW - x - 12
                height: dp.toH - 20
                readonly property real cellW: width / 7

                Label {
                    id: monthLabel
                    x: 4
                    height: 28
                    verticalAlignment: Text.AlignVCenter
                    text: Dates.monthYear(dp.month)
                    size: Theme.tCallout
                    weight: Theme.wSemibold
                }
                Row {
                    anchors { right: parent.right; verticalCenter: monthLabel.verticalCenter }
                    spacing: 2
                    Repeater {
                        model: [{ g: "caret-left", n: -1 }, { g: "caret-right", n: 1 }]
                        Rectangle {
                            id: nav
                            required property var modelData
                            width: 26; height: 26; radius: Theme.r1
                            activeFocusOnTab: dp.open
                            Accessible.role: Accessible.Button
                            Accessible.name: modelData.n < 0 ? "Previous month" : "Next month"
                            Accessible.onPressAction: dp.shift(modelData.n)
                            Keys.onReturnPressed: dp.shift(modelData.n)
                            Keys.onSpacePressed: dp.shift(modelData.n)
                            FocusRing { cornerRadius: Theme.r1 }
                            color: na.containsMouse || activeFocus ? Theme.pillHover : "transparent"
                            Icon { anchors.centerIn: parent; name: nav.modelData.g; size: Theme.sp(Theme.tCallout); color: Theme.textSecondary }
                            MouseArea { id: na; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: dp.shift(nav.modelData.n) }
                        }
                    }
                }
                Row {
                    id: weekdays
                    y: 32
                    Repeater {
                        model: Dates.weekdayNames(true)
                        Label { required property string modelData; width: cal.cellW; horizontalAlignment: Text.AlignHCenter; text: modelData; size: Theme.tFootnote; color: Theme.textTertiary }
                    }
                }
                Grid {
                    id: dayGrid
                    activeFocusOnTab: dp.open
                    Accessible.role: Accessible.Table
                    Accessible.name: "Calendar. Arrow keys move days; Enter selects; Shift extends the range."
                    Keys.onPressed: e => { if (dp.key(e)) e.accepted = true; }
                    y: 52
                    columns: 7
                    Repeater {
                        model: dp.cells
                        Item {
                            id: cell
                            required property var modelData
                            readonly property real ms: dp.startOf(modelData.d)
                            readonly property int n: dp.counts[modelData.key] || 0
                            readonly property bool inRange: dp.from > 0 && ms >= dp.from && ms < (dp.to || Infinity)
                            readonly property bool today: modelData.key === dp.dayKey(new Date())
                            width: cal.cellW
                            height: 34
                            Rectangle {
                                anchors.centerIn: parent
                                width: 30; height: 30; radius: 15
                                color: cell.inRange ? Theme.accentFill : ca.containsMouse ? Theme.pillHover : "transparent"
                                border.width: cell.today ? 1 : 0
                                border.color: Theme.accent
                                FocusRing { focusOf: dayGrid; cursor: dp.open && dp.dayKey(dp.focusedDay) === cell.modelData.key }
                            }
                            Label {
                                anchors.centerIn: parent
                                anchors.verticalCenterOffset: -2
                                text: cell.modelData.d.getDate()
                                size: Theme.tSub
                                rounded: true
                                weight: cell.n > 0 ? Theme.wSemibold : Theme.wRegular
                                color: cell.inRange ? Theme.accentInk : !cell.modelData.inMonth ? Theme.textTertiary : cell.n > 0 ? Theme.textPrimary : Theme.textSecondary
                                opacity: cell.modelData.inMonth ? 1 : 0.5
                            }
                            // How much was copied that day.
                            Rectangle {
                                visible: cell.n > 0
                                anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.bottom; bottomMargin: 5 }
                                width: 3 + Math.round(5 * cell.n / dp.maxCount); height: 3; radius: 1.5
                                color: cell.inRange ? Theme.accentInk : Theme.accent
                            }
                            MouseArea {
                                id: ca
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: mouse => dp.pickDay(cell.modelData.d, mouse.modifiers & Qt.ShiftModifier)
                            }
                            Accessible.role: Accessible.Cell
                            Accessible.name: Dates.longDate(cell.modelData.d) + (cell.today ? ", today" : "")
                            Accessible.description: cell.n === 0 ? "Nothing copied" : cell.n === 1 ? "1 copied" : cell.n + " copied"
                            Accessible.selected: cell.inRange
                            Accessible.onPressAction: dp.pickDay(cell.modelData.d, false)
                        }
                    }
                }
            }
        }
    }
}
