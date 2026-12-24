import QtQuick
import qs.config
import qs.components
import qs.components.ui as Ui
import qs.services
import "../../services/running.mjs" as R
import "../../services/keynav.mjs" as Nav
import "../../services/rowFilter.mjs" as F

FocusScope {
    id: view
    property string mode: "apps"
    property real maxHeight: 400
    property bool embedded: false
    property Item home: seat
    readonly property bool ports: mode === "ports"
    readonly property bool stacked: width < Theme.sp(440)
    readonly property bool tight: !stacked && width < Theme.sp(560)
    readonly property real lineH: Theme.sp(stacked ? 40 : Theme.rowMin)
    readonly property real rowH: lineH + (stacked ? Theme.sp(28) + Theme.s1 : 0)
    readonly property real markW: Math.round(Theme.rowMark * Math.min(1.5, Theme.textScale))
    readonly property real cpuW: Theme.sp(44)
    readonly property real memW: Theme.sp(64)
    readonly property real portW: Theme.sp(58)
    readonly property real caretW: Theme.sp(14)
    readonly property string face: Running.face
    readonly property bool noMatch: face === "list" && Running.count === 0 && Running.filter !== ""
    readonly property real topY: head.visible ? head.height + Theme.s2 : 0
    property bool keyboard: false
    property string selKey: ""
    property string openKey: ""
    property string sought: ""
    property bool landing: false
    onFaceChanged: if (landing && face === "list") { landing = false; Qt.callLater(goHome); }
    property Item hoverRow: null
    property Item selRow: null
    readonly property Item litRow: keyboard ? selRow : hoverRow
    property bool pointing: false
    property point pointAt: Qt.point(-1, -1)
    onKeyboardChanged: if (keyboard) pointing = false
    HoverHandler {
        onPointChanged: {
            const at = point.scenePosition;
            if (at.x === view.pointAt.x && at.y === view.pointAt.y) return;
            if (view.pointAt.x >= 0) view.pointing = true;
            view.pointAt = Qt.point(at.x, at.y);
        }
    }
    readonly property int selIndex: Running.shown.indexOf(selKey)
    readonly property bool canFold: !ports && Running.filter === ""
    property bool filterOpen: false
    readonly property bool filterShown: !embedded && (filterOpen || Running.filter !== "")
    property int ticket: 0
    readonly property Item place: seat
    readonly property bool onList: view.Window.activeFocusItem === seat
    signal typed(string text)

    implicitHeight: topY + (face === "list" ? (noMatch ? rowH : list.height) : stage.height)
    height: implicitHeight
    focus: true
    Accessible.role: Accessible.Grouping
    Accessible.name: ports ? "Ports" : "What's running"

    Component.onCompleted: ticket = Running.enter(mode)
    Component.onDestruction: Running.leave(ticket)
    Binding { target: Running; property: "hold"; value: view.hoverRow !== null || view.keyboard || view.openKey !== "" }
    Connections {
        target: Running
        function onAsks(key, process) { view.confirm(key, process); }
        function onShownChanged() {
            if (view.openKey !== "" && Running.shown.indexOf(view.openKey) < 0) view.openKey = "";
            if (Running.shown.indexOf(view.selKey) < 0) view.settle();
            if (view.sought !== "") Qt.callLater(view.seek);
        }
    }

    function skip(i) { const k = Running.shown[i]; return k[0] === "#" && !(k === "#system" && canFold); }
    function settle() {
        selKey = "";
        if (embedded && Running.filter !== "") first();
    }
    function first() {
        const at = Running.shown.findIndex((k, i) => !skip(i));
        selKey = at >= 0 ? Running.shown[at] : "";
        keyboard = selKey !== "";
        if (at >= 0) list.positionViewAtBeginning();
    }
    function moveTo(at) {
        if (at < 0 || at >= Running.shown.length) return;
        keyboard = true;
        selKey = Running.shown[at];
        list.positionViewAtIndex(at, ListView.Contain);
        reveal();
    }
    function reveal() {
        if (!selRow || list.moving) return;
        list.forceLayout();
        if (Running.shown.findIndex((k, i) => !skip(i)) === selIndex) { list.positionViewAtBeginning(); return; }
        const clear = Theme.sp(24), top = selRow.y - clear, foot = selRow.y + selRow.height + clear;
        const last = Math.max(list.originY, list.originY + list.contentHeight - list.height);
        const want = foot > list.contentY + list.height ? Math.min(foot - list.height, top) : top < list.contentY ? top : list.contentY;
        list.contentY = Math.max(list.originY, Math.min(last, want));
    }
    function step(key) { rowKeys.handle({ key: key, modifiers: 0, text: "" }); }
    property ListKeys rowKeys: ListKeys {
        count: Running.shown.length
        current: view.selIndex
        lit: view.keyboard
        leaves: !view.embedded
        activate: false
        recoverOnShrink: false
        skip: i => view.skip(i)
        page: Math.max(1, Math.floor(list.height / view.rowH) - 1)
        onMoved: i => view.moveTo(i)
    }
    readonly property string stopBy: { const n = openKey !== "" ? R.next(Running.rows[openKey], Running.jobs[openKey]) : null; return !n ? "" : !n.act ? "none" : n.hold ? "hold" : "press"; }
    function toggle(key, want) {
        openKey = want === false || (want === undefined && openKey === key) ? "" : key;
        if (openKey !== "") Qt.callLater(reveal);
    }
    function aim(key, what) {
        if (what === "system") { Running.toggleSystem(); return; }
        if (key === "") { Running.pickSort(what); return; }
        const at = Running.shown.indexOf(key);
        sought = at < 0 && what === "" ? key : "";
        if (sought !== "") { land(); seek(); return; }
        moveTo(at);
        if (!embedded) goHome();
        if (what === "stop") Running.ask(key, "");
        else if (what === "open") enter();
    }
    function land() {
        landing = face !== "list";
        if (!landing) goHome();
    }
    function seek() {
        if (sought === "" || keyboard) return;
        if (Running.shown.indexOf(sought) >= 0) aim(sought, "");
        else if (Running.rows[sought] && !Running.systemOpen) Running.toggleSystem();
    }
    function goHome() { home.forceActiveFocus(Qt.TabFocusReason); }
    function enter() {
        if (selKey === "#system") { Running.toggleSystem(); return; }
        if (selIndex < 0) return;
        keyboard = true;
        const j = Running.jobOf(selKey, "");
        if (!R.jobWarns(j)) toggle(selKey, true);
        Qt.callLater(focusAction);
    }
    function focusAction() {
        list.forceLayout();
        if (selRow) selRow.focusFirst();
    }
    function key(e) {
        const plain = Nav.bare(e.modifiers & ~Qt.KeypadModifier);
        if (!plain || face !== "list") return false;
        const act = keyboard && selIndex >= 0, open = Nav.activates(e.key) && (onList || e.key !== Qt.Key_Space);
        if ((onList || embedded || filterField.typing) && rowKeys.handle(e)) return true;
        if (act && open) { if (!e.isAutoRepeat) enter(); }
        else if (onList && act && e.key === Qt.Key_Right) { if (!e.isAutoRepeat) enter(); }
        else if (onList && e.key === Qt.Key_Left && openKey !== "") toggle(openKey, false);
        else if (onList && act && (e.key === Qt.Key_Delete || e.key === Qt.Key_Backspace)) { if (!e.isAutoRepeat) Qt.callLater(focusAction); }
        else if (e.key === Qt.Key_Escape && openKey !== "") toggle(openKey, false);
        else if (e.key === Qt.Key_Escape && filterShown) { filterField.clear(); filterOpen = false; goHome(); }
        else return false;
        return true;
    }
    readonly property string spoken: {
        return noMatch ? noMatchText : selRow ? selRow.said : face === "list" ? head.countText : "";
    }
    readonly property string noMatchText: /^\s*:?\d+\s*$/.test(Running.filter) ? "Nothing uses " + Running.filter.trim().replace(/^:/, "")
        : "Nothing running matches \u201c" + Running.filter.trim() + "\u201d"
    function keyPlace() { return selRow ? selRow.place : null; }
    function openFilter(typed) {
        if (embedded) { view.typed(typed); return; }
        filterOpen = true;
        filterField.take(typed === "");
        if (typed !== "") filterField.insert(filterField.cursorPosition, typed);
    }
    function starts(e) {
        const start = face === "list" ? F.starts({ text: e.text, ctrl: !!(e.modifiers & Qt.ControlModifier), alt: !!(e.modifiers & Qt.AltModifier), meta: !!(e.modifiers & Qt.MetaModifier), f: e.key === Qt.Key_F }) : "";
        if (start !== "") openFilter(start === "type" ? e.text : "");
        return start !== "";
    }

    property var pending: null
    function confirm(key, process) {
        const r = Running.rows[key];
        if (!r) return;
        pending = { key: key, process: process, question: R.question(r, process) };
        asking.active = true;
    }
    Loader {
        id: asking
        active: false
        sourceComponent: ConfirmationDialog {
            parent: view
            margins: Theme.s2
            returnFocus: view.home
            title: view.pending.question.title
            message: view.pending.question.message
            confirmLabel: view.pending.question.confirm
            Component.onCompleted: open()
            onConfirmed: Running.stop(view.pending.key, view.pending.process, true, false)
            onClosed: Qt.callLater(() => asking.active = false)
        }
    }

    Keys.onPressed: e => { Island.noteKey(); if (view.key(e) || view.starts(e)) e.accepted = true; }

    RunningHead {
        id: head
        visible: view.face === "list" || view.face === "loading"
        width: parent.width
        panel: view
        field: filterField
        Ui.SearchField {
            id: filterField
            visible: view.filterShown
            x: 0
            width: Math.min(head.leftRoom, Theme.sp(260))
            height: parent.height
            tabbable: false
            placeholder: view.ports ? "Name, project or port" : "Name, project, port or number"
            name: view.ports ? "Search ports" : "Search what's running"
            description: head.countText
            onTextChanged: { Running.setFilter(text); if (text !== "") view.first(); }
            onTypingChanged: if (!typing && text === "") view.filterOpen = false
            onKeyPressed: e => {
                Island.noteKey();
                if (e.key === Qt.Key_Home || e.key === Qt.Key_End || e.key === Qt.Key_Left || e.key === Qt.Key_Right || e.key === Qt.Key_Space) return;
                if (view.key(e)) e.accepted = true;
            }
        }
    }

    Column {
        id: stage
        y: view.topY
        width: parent.width
        visible: view.face !== "list"
        height: visible ? implicitHeight : 0
        SkeletonRows {
            visible: view.face === "loading"
            width: parent.width
            count: Math.max(2, Math.min(6, Math.floor((view.maxHeight - view.topY) / view.rowH)))
        }
        Ui.EmptyState {
            visible: view.face === "empty"
            width: parent.width
            topPadding: Theme.s5; bottomPadding: Theme.s5
            icon: view.ports ? "globe-simple" : "app-window"
            title: view.ports ? "Nothing is listening" : "Nothing is running"
            body: view.ports ? "Servers you start show up here with their port and project." : "Apps and servers show up here with what each one uses."
        }
        Item {
            visible: view.face === "error"
            width: parent.width
            height: notice.height + Theme.s5
            Ui.Notice {
                id: notice
                y: Theme.s2
                icon: "warning"
                title: "Can't read what's running"
                detail: "This computer isn't answering. Nothing was stopped."
                action: "Read again"
                onActed: Running.retry()
            }
        }
    }
    Label {
        visible: view.noMatch
        x: Theme.rowInset
        y: view.topY
        width: parent.width - Theme.rowInset * 2
        height: view.rowH
        verticalAlignment: Text.AlignVCenter
        elide: Text.ElideRight
        text: view.noMatchText
        size: Theme.tSub; color: Theme.textTertiary
    }

    ScrollFade { flickable: list }
    ScrollHint { flickable: list; inside: true }
    Item {
        y: view.topY
        width: parent.width
        height: list.height
        visible: view.face === "list"
        property KeyGroup keyGroup: KeyGroup { start: seat }
        Item {
            id: seat
            anchors.fill: parent
            focus: true
            activeFocusOnTab: !view.embedded
            Accessible.role: Accessible.List
            Accessible.name: (view.ports ? "Ports, " : "What's running, ") + head.countText
            function keyPlace() { return view.keyPlace(); }
            function keyArrived() {
                if (view.selIndex < 0) view.first();
                else view.keyboard = true;
                view.reveal();
            }
            ListView {
                id: list
                width: parent.width
                height: visible ? Math.min(contentHeight, Math.max(view.embedded ? 0 : view.rowH, view.maxHeight - view.topY)) : 0
                clip: true
                currentIndex: -1
                boundsBehavior: Flickable.StopAtBounds
                reuseItems: false
                cacheBuffer: 0
                model: Running.list

                FluidHighlight {
                    parent: list.contentItem
                    radius: Theme.r2
                    target: view.litRow ? view.litRow.place : null
                    ring: view.keyboard && !view.embedded && view.onList
                }
                delegate: RunningRow { panel: view }
            }
            FocusRing { cornerRadius: Theme.r2; visible: view.onList && !view.keyboard }
        }
    }
}
