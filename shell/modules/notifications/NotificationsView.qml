// The center's Notifications tab: filter chips, then every notification
// grouped by app (folded into stacks), what needs you first and the ambient
// (newsletters, bots, updates) last, with one highlight gliding under the
// pointer or the keyboard selection.
//
// Keyboard (sent here by Center): ↑↓ select, ↵ open, ⌦ dismiss, ⇧⌦ clear the
// group, A archive, R reply, →← expand or fold, ⇥ to the filters, ⌃Z undo.
import QtQuick
import Quickshell
import qs.config
import qs.components
import qs.components.ui as Ui
import qs.services
import "../../services/notifGroups.mjs" as Groups
import "../../services/announce.mjs" as Said

Item {
    id: view

    required property var center                    // the Center scope (query, reveal)
    property bool hosting: true                     // the hosting monitor's copy (Center)

    // Rows and groups talk to the view through these.
    readonly property var terms: center.terms
    readonly property bool instant: center.instant
    function highlight(text) { return center.highlight(text); }

    // ── Filters ──────────────────────────────────────────────────────────
    property string filter: "all"                   // all | unread | important
    readonly property var filters: ["all", "unread", "important"]
    readonly property bool narrowed: terms.length > 0 || filter !== "all"
    onFilterChanged: center.snap()

    function passesFilter(i) {
        if (filter === "unread") return !Notifs.isRead(i);
        if (filter === "important") return i.severity === "critical" || i.severity === "warning";
        return true;
    }
    function matches(i) {
        if (!passesFilter(i)) return false;
        return center.matchesText(i.app + " " + i.title + " " + (Notifs.bodyHidden(i, true) ? "" : i.body.replace(/<[^>]*>/g, "")) + " " + i.status);
    }
    readonly property int importantCount: Notifs.items.filter(i => i.severity === "critical" || i.severity === "warning").length

    property var ghost: null
    readonly property var groups: Groups.grouped(Notifs.items, i => view.matches(i), i => NotifAdapters.iconForApp(i.app) || NotifAdapters.resolveIcon(i), ghost)
    readonly property int resultCount: groups.reduce((n, g) => n + g.items.length, 0)
    function groupKeyOf(i) { return Groups.groupKeyOf(i); }

    property var expandedGroups: ({})
    function isExpanded(key) {
        if (terms.length) return true;
        if (expandedGroups[key] !== undefined) return !!expandedGroups[key];
        if (!narrowed) return false;
        const g = groups.find(x => x.key === key);
        return !g || g.bucket !== "ambient";
    }
    function setExpanded(key, on) {
        const next = Object.assign({}, expandedGroups);
        next[key] = on;
        expandedGroups = next;
    }

    // ── Selection and hover ──────────────────────────────────────────────
    readonly property var visibleItems: {
        const out = [];
        for (const g of groups) {
            if (!g.items.length) continue;
            if (isExpanded(g.key)) out.push(...g.items);
            else out.push(g.items[0]);
        }
        return out;
    }
    property var selected: null
    property Item searchField: null                 // where the keyboard goes back to (a row's buttons, a reply)
    property Item selectedRow: null
    property Item hoverRow: null
    property bool keyboard: false
    readonly property alias list: list                   // the last move came from keys
    readonly property int selectedIndex: visibleItems.indexOf(selected)
    property var leaving: null
    readonly property string spoken: !selected ? (leaving && visibleItems.indexOf(leaving) >= 0 ? "" : visibleItems.length ? Said.results(resultCount, "notification") : emptyTitle.text + ". " + emptyBody.text)
        : [selected.app || "Notification", Notifs.titleForDisplay(selected), Notifs.readable(Notifs.bodyForDisplay(selected, false)), Notifs.isRead(selected) ? "" : "new", (selectedIndex + 1) + " of " + visibleItems.length, buttonsOf(selected)].filter(Boolean).join(", ")
    function buttonsOf(item) {
        const key = groupKeyOf(item), g = groups.find(x => x.key === key);
        if (g && g.items.length > 1 && !isExpanded(key)) return g.items.length + " in this group, Right to open it";
        const own = item.notification ? (item.actions || []).slice(0, 3).filter(a => a.id !== "inline-reply").map(a => a.text) : [];
        if (Notifs.canReply(item)) own.push("Reply");
        if (!own.length) return "";
        return "Right for " + [Notifs.jumpable(item) ? "Open" : "", item.full || item.body ? "Read" : "", ...own].filter(Boolean).join(", ");
    }
    property var shownBefore: []
    onVisibleItemsChanged: {
        if (selected && visibleItems.indexOf(selected) < 0)
            selected = Groups.reselect(shownBefore, visibleItems, selected, Notifs.items.indexOf(selected) >= 0 && !selected.discard);
        shownBefore = visibleItems;
    }

    function setHover(row, on) {
        if (on) { hoverRow = row; keyboard = false; }
        else if (hoverRow === row) hoverRow = null;
    }

    // Esc: first back to All, then (false) the center closes.
    function back() {
        if (filter === "all") return false;
        filter = "all";
        return true;
    }
    function reset() {
        filter = "all";
        selected = null;
        selectedRow = null;
        hoverRow = null;
        keyboard = false;
        expandedGroups = {};
        list.contentY = 0;
    }
    function selectFirst() { selected = visibleItems[0] || null; }

    // Island peek Reply → center: runs after Center.reset() on open.
    function applyHandoff() {
        const h = Notifs.takeCenterFocus();
        if (!h) return;
        setExpanded(groupKeyOf(h.item), true);
        selected = h.item;
        if (!h.reply) return;
        function focusReply(tries) {
            if (view.selectedRow) {
                view.selectedRow.beginReply();
                return;
            }
            if (tries > 0) Qt.callLater(() => focusReply(tries - 1));
        }
        Qt.callLater(() => focusReply(8));
    }

    function move(step) {
        if (!visibleItems.length) return;
        keyboard = true;
        const at = selectedIndex < 0 ? (step > 0 ? -1 : 0) : selectedIndex;
        selected = visibleItems[Math.max(0, Math.min(visibleItems.length - 1, at + step))];
        const g = groups.findIndex(x => x.items.includes(selected));
        if (g >= 0) list.positionViewAtIndex(g, ListView.Contain);
        // A tall group can still leave the row itself half out of view.
        Qt.callLater(() => {
            const r = view.selectedRow;
            if (!r || !r.visible) return;
            const y = r.mapToItem(list.contentItem, 0, 0).y;
            if (y + r.height > list.contentY + list.height - 6) list.contentY = y + r.height - list.height + 6;
            else if (y < list.contentY + 6) list.contentY = Math.max(0, y - 6);
        });
    }

    function jump(to) {
        if (!visibleItems.length) return;
        keyboard = true;
        selected = visibleItems[Math.max(0, Math.min(visibleItems.length - 1, to))];
        const g = groups.findIndex(x => x.items.includes(selected));
        if (g >= 0) list.positionViewAtIndex(g, ListView.Contain);
    }
    function key(event, queryEmpty) {
        const k = event.key, row = selected ? selectedRow : null;
        const ctrl = (event.modifiers & (Qt.ControlModifier | Qt.ShiftModifier | Qt.AltModifier | Qt.MetaModifier)) === Qt.ControlModifier;
        if (row && row.menu.handleKey(event)) return true;
        if (k === Qt.Key_T && queryEmpty && todayRow.visible && ctrl) todayRow.open();
        else if (k === Qt.Key_Down) move(1);
        else if (k === Qt.Key_Up) move(-1);
        else if (k === Qt.Key_Return || k === Qt.Key_Enter || (k === Qt.Key_Space && queryEmpty && selected)) {
            if (row && row.replying) return false;
            if (selected && !event.isAutoRepeat) Notifs.openOrPreview(selected, !!(event.modifiers & Qt.ShiftModifier));
        }
        else if (k === Qt.Key_C && queryEmpty && ctrl && selected) Notifs.copyItem(selected);
        else if (k === Qt.Key_R && queryEmpty && ctrl && row && row.canReply && !row.replying) row.beginReply(false);
        else if (k === Qt.Key_R && queryEmpty && (event.modifiers & Qt.ControlModifier) && (event.modifiers & Qt.ShiftModifier) && row && row.everyone && !row.replying) row.beginReply(true);
        else if (k === Qt.Key_S && queryEmpty && ctrl && row) { keyboard = true; row.toggleSnooze(); }
        else if (k === Qt.Key_Z && ctrl && Notifs.undoSurface === "center") Notifs.undoClear();
        else if (k === Qt.Key_Delete && (event.modifiers & Qt.ShiftModifier)) clearSelectedGroup();
        else if (k === Qt.Key_Delete || (k === Qt.Key_Backspace && queryEmpty)) removeSelected();
        else if (k === Qt.Key_Right && queryEmpty && selected) stepIn();
        else if (k === Qt.Key_Left && queryEmpty && selected) setExpanded(groupKeyOf(selected), false);
        else if (k === Qt.Key_PageDown) move(5);
        else if (k === Qt.Key_PageUp) move(-5);
        else if (k === Qt.Key_Home && queryEmpty) jump(0);
        else if (k === Qt.Key_End && queryEmpty) jump(visibleItems.length - 1);
        else return false;
        return true;
    }

    // →: a folded group opens; then the row's own buttons.
    function stepIn() {
        const key = groupKeyOf(selected), g = groups.find(x => x.key === key);
        keyboard = true;
        if (g && g.items.length > 1 && !isExpanded(key)) setExpanded(key, true);
        else if (selectedRow) selectedRow.enterChips();
    }

    function removeSelected() {
        if (!selected) return;
        const gone = selected, r = selectedRow;
        selected = visibleItems[selectedIndex + 1] || visibleItems[selectedIndex - 1] || null;
        leaving = gone;
        // Its row slides out and closes up, like a swipe; without one, at once.
        if (r && r.item === gone) r.remove();
        else Notifs.discard(gone, "center");
    }

    function stepOff(gone) {
        if (!selected || !gone.includes(selected)) return;
        const rest = visibleItems.filter(i => !gone.includes(i));
        const after = visibleItems.slice(selectedIndex + 1).find(i => !gone.includes(i));
        selected = after || rest[rest.length - 1] || null;
    }
    function clearGroup(key) {
        const g = groups.find(x => x.key === key && !x.ghost);
        if (!g) return;
        const gone = g.items.slice();
        stepOff(gone);
        const next = Groups.ghostOf(g, groups, 0, Date.now());
        Notifs.clear(gone, "center");
        const held = Notifs.undoSurface === "center" && Notifs.undo ? Notifs.undo.held.filter(i => gone.includes(i)).length : 0;
        next.count = held;
        ghost = held ? next : null;
    }
    function clearSelectedGroup() {
        if (!selected) return;
        const key = groupKeyOf(selected);
        const r = list.itemAtIndex(groups.findIndex(g => g.key === key));
        if (r && !instant) r.clearAll();
        else clearGroup(key);
    }

    function clearAll() { Notifs.clearAll("center"); }

    // For Center's diagnostics.
    readonly property Item filterRowItem: filterRow
    readonly property int groupCount: groups.length
    readonly property int listCount: list.count
    readonly property real listContentHeight: list.contentHeight
    // How tall it wants to be (the card fits it): the filters, then the
    // list, or the empty state's room.
    // (A list builds rows only for the room it has, so contentHeight reads
    // short right after opening: more than a few groups simply wants the
    // full card, and a few want at least their rows' typical height.)
    readonly property real naturalHeight: (shareNote.visible ? shareNote.height + Theme.s3 : 0) + (todayRow.visible ? todayRow.height + Theme.s3 : 0) + filterBar.height + Theme.s3 + (list.count === 0 ? 220
        : list.count > 3 ? 100000 : Math.max(list.contentHeight, list.count * 96) + 8)

    Ui.Notice {
        id: shareNote
        visible: Notifs.shareKnown && Notifs.dndMute
        width: parent.width
        tone: Theme.purple
        glyph: "broadcast"
        title: "Sharing your screen"
        detail: "Notifications and previews are held while you share."
        action: Theme.textScale >= 1.5 ? "I'm not sharing" : "Stop hiding (I'm not sharing)"
        onActed: Notifs.clearSharing()
    }

    TodayRow {
        id: todayRow
        y: shareNote.visible ? shareNote.height + Theme.s3 : 0
        visible: !!view.center.inIsland && !view.center.terms.length && (Theme.textScale < 1.5 || !!todayRow.next || !view.groups.length)
        width: parent.width
    }

    readonly property int unreadCount: Notifs.items.filter(i => !i.discard && !Notifs.isRead(i)).length
    Item {
        id: filterBar
        y: filterRow.y
        width: parent.width
        height: filterRow.height
    }
    Row {
        id: filterRow
        y: todayRow.visible ? todayRow.y + todayRow.height + Theme.s3 : (shareNote.visible ? shareNote.height + Theme.s3 : 0)
        spacing: Theme.s1
        activeFocusOnTab: true
        Accessible.role: Accessible.PageTabList
        Accessible.name: "Filter: " + ((view.filters.find(f => f.id === view.filter) || {}).label || "All")
        property ListKeys keys: ListKeys {
            axis: "horizontal"
            activate: false
            count: view.filters.length
            current: view.filters.indexOf(view.filter)
            onMoved: i => view.filter = view.filters[i]
        }
        Keys.onPressed: e => {
            const f = view.searchField;
            if (filterRow.keys.handle(e) || e.key === Qt.Key_Return || e.key === Qt.Key_Enter || e.key === Qt.Key_Space) { e.accepted = true; return; }
            if (!f) return;
            if (e.key === Qt.Key_Escape || e.key === Qt.Key_Down || e.key === Qt.Key_Up) {
                f.forceActiveFocus(Qt.TabFocusReason);
                if (e.key !== Qt.Key_Escape) view.move(e.key === Qt.Key_Down ? 1 : -1);
                e.accepted = true;
            } else if (e.text.length === 1 && e.text > " " && !(e.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier))) {
                f.forceActiveFocus(Qt.TabFocusReason);
                f.insert(f.cursorPosition, e.text);
                e.accepted = true;
            }
        }

        Repeater {
            model: [
                { id: "all", label: "All", n: 0 },
                { id: "unread", label: "Unread", n: view.unreadCount },
                { id: "important", label: "Important", n: view.importantCount }
            ]
            delegate: Rectangle {
                id: chip
                required property var modelData
                readonly property bool on: view.filter === modelData.id
                height: Theme.sp(28); radius: height / 2
                width: chipRow.implicitWidth + 2 * Theme.s3
                scale: chipArea.pressed ? Theme.pressScale : 1
                Behavior on scale { NumberAnimation { duration: chipArea.pressed ? Theme.pressMs : Theme.pressReleaseMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
                color: on ? Theme.tint(Theme.accent, 0.22) : chipArea.containsMouse ? Theme.wash(2) : "transparent"
                border.width: 1
                border.color: on ? Qt.alpha(Theme.accent, 0.42) : chipArea.containsMouse ? Theme.edge(1) : "transparent"
                Behavior on color { ColorAnimation { duration: Theme.hoverMs } }
                Behavior on border.color { ColorAnimation { duration: Theme.hoverMs } }
                Row {
                    id: chipRow
                    anchors.centerIn: parent
                    spacing: 5
                    Label {
                        text: chip.modelData.label
                        size: Theme.tFootnote
                        weight: chip.on ? Theme.wSemibold : Theme.wMedium
                        color: chip.on ? Theme.textPrimary : Theme.textSecondary
                    }
                    Label {
                        visible: chip.modelData.n > 0
                        text: chip.modelData.n
                        size: Theme.tFootnote
                        tabular: true
                        color: chip.on ? Theme.accentText : Theme.textTertiary
                    }
                }
                MouseArea {
                    id: chipArea
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: view.filter = chip.modelData.id
                }
                FocusRing { focusOf: filterRow; visible: shown && chip.on; cornerRadius: chip.radius }
                Accessible.role: Accessible.PageTab
                Accessible.name: chip.modelData.label + (chip.modelData.n > 0 ? ", " + chip.modelData.n : "")
                Accessible.description: "Left and right arrows change the filter"
                Accessible.selected: chip.on
                Accessible.onPressAction: view.filter = chip.modelData.id
            }
        }
    }
    readonly property bool undoing: Notifs.undoSurface === "center"
    Label {
        visible: view.narrowed && view.resultCount > 0 && filterRow.width + Theme.s3 + implicitWidth <= view.width
        anchors { right: parent.right; verticalCenter: filterRow.verticalCenter }
        text: view.resultCount === 1 ? "1 result" : view.resultCount + " results"
        size: Theme.tFootnote
        color: Theme.textTertiary
        tabular: true
    }

    ListView {
        id: list
        anchors { left: parent.left; right: parent.right; top: filterBar.bottom; bottom: parent.bottom; topMargin: Theme.s3 }
        bottomMargin: Theme.s2
        clip: true
        spacing: 18
        boundsBehavior: Flickable.DragAndOvershootBounds
        model: ScriptModel { values: view.groups; objectProp: "key" }

        delegate: CenterGroup {
            center: view
            expanded: view.isExpanded(modelData.key)
            canFold: view.terms.length === 0
            onToggled: view.setExpanded(modelData.key, !view.isExpanded(modelData.key))
        }

        remove: Transition {
            enabled: !view.instant
            NumberAnimation { property: "opacity"; to: 0; duration: Theme.springModerate.exitMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut }
        }
        displaced: Transition {
            enabled: !view.instant
            NumberAnimation { properties: "y"; duration: Theme.reflowMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut }
        }

        FluidHighlight {
            parent: list.contentItem
            radius: Theme.r3
            target: view.selectedRow || view.hoverRow || null
            ring: view.keyboard && view.selectedRow !== null
        }
    }

    // More that way: rows fade where the list goes on (the old inline mask faded only the foot).
    ScrollFade { flickable: list }
    ScrollHint {
        flickable: list
        anchors { right: parent.right; rightMargin: -10; top: list.top; bottom: list.bottom }
    }

    Connections {
        target: Notifs
        function onUndoChanged() {
            if (!Notifs.undo || Notifs.undoSurface !== "center") view.ghost = null;
            else if (view.ghost) view.ghost = Object.assign({}, view.ghost, { at: Date.now() });
        }
        function onCenterFocusItemChanged() {
            if (Notifs.centerOpen && Notifs.centerFocusItem)
                Qt.callLater(() => view.applyHandoff());
        }
    }

    // Empty: nothing at all, or nothing matching.
    Column {
        id: empty
        readonly property bool wanted: view.groups.length === 0
        visible: wanted
        opacity: wanted ? 1 : 0
        Behavior on opacity {
            enabled: !view.instant && !Theme.reduceMotion
            SequentialAnimation {
                PauseAnimation { duration: Theme.springFast.exitMs }
                NumberAnimation { duration: Theme.enterMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut }
            }
        }
        anchors.centerIn: list
        spacing: 8
        Ui.EmptyArt {
            anchors.horizontalCenter: parent.horizontalCenter
            name: view.center.query === "" && view.filter === "unread" ? "all-caught-up" : "no-notifications"
            visible: (!view.narrowed || name === "all-caught-up") && list.height >= emptyTitle.implicitHeight + emptyBody.implicitHeight + height + 2 * parent.spacing
        }
        Rectangle {
            visible: view.narrowed && !(view.center.query === "" && view.filter === "unread") && list.height >= emptyTitle.implicitHeight + emptyBody.implicitHeight + height + 2 * parent.spacing
            anchors.horizontalCenter: parent.horizontalCenter
            width: Theme.sp(56); height: width; radius: height / 2
            color: Theme.platterDim
            border.width: 1
            border.color: Theme.edge(1)
            Icon {
                anchors.centerIn: parent
                color: Theme.textTertiary
                name: "magnifying-glass"
                size: Theme.glyphXL
            }
        }
        Label {
            id: emptyTitle
            anchors.horizontalCenter: parent.horizontalCenter
            text: view.narrowed ? "No results" : "No notifications"
            size: Theme.tHeadline
            weight: Theme.wSemibold
            color: Theme.textSecondary
        }
        Label {
            id: emptyBody
            anchors.horizontalCenter: parent.horizontalCenter
            width: Math.min(implicitWidth, list.width - 40)
            horizontalAlignment: Text.AlignHCenter
            elide: Text.ElideRight
            text: view.center.query !== "" ? `Nothing matches “${view.center.query}”.`
                : view.filter === "unread" ? "You've seen everything."
                : view.filter === "important" ? "No warnings or alerts."
                : "You're all caught up."
            size: Theme.tBody
            color: Theme.textTertiary
        }
    }
}
