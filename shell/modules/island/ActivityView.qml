import QtQuick
import Quickshell
import Quickshell.Widgets
import qs.config
import qs.components
import qs.components.ui as Ui
import qs.services
import "../../services/activity.mjs" as A
import "../../services/tileMarks.mjs" as Marks
import "../../services/procrows.mjs" as ProcRows
import "../../services/keynav.mjs" as Nav
import "../../services/rowFilter.mjs" as F
import "../../services/systemstats.mjs" as Stats

FocusScope {
    id: av
    property real maxHeight: 400
    readonly property bool stacked: width < Theme.sp(560)
    readonly property real rowH: Theme.sp(Theme.rowMin) + (stacked ? Theme.sp(14) : 0)
    readonly property real cpuW: Theme.sp(48)
    readonly property real memW: Theme.sp(72)
    readonly property real caretW: Theme.sp(14)
    readonly property real childH: Theme.sp(30)
    readonly property string openKey: Activity.openKey
    readonly property bool openShown: openKey !== "" && Activity.shown.indexOf(openKey) >= 0
    readonly property real headY: Theme.sp(24) + Theme.s2
    readonly property int placeholders: Math.max(2, Math.min(5, Math.floor((maxHeight - headY) / rowH)))
    readonly property real placeholderH: placeholders * rowH
    readonly property string view: Activity.view
    readonly property bool shaped: view === "list" || view === "loading"
    readonly property real topY: shaped ? headY : 0
    readonly property real listMax: Math.max(2 * rowH, maxHeight - headY)
    property bool keyboard: false
    property string selKey: ""
    property Item hoverRow: null
    readonly property int selIndex: Activity.shown.indexOf(selKey)
    property real sheen: 0
    property bool filterOpen: false
    readonly property bool filterShown: filterOpen || Activity.filter !== ""
    readonly property bool noMatch: view === "list" && Activity.count === 0 && Activity.filter !== ""

    implicitWidth: parent ? parent.width : Theme.panelM
    implicitHeight: view === "list" ? topY + (noMatch ? rowH : list.height) : topY + stage.height
    height: implicitHeight
    focus: true
    activeFocusOnTab: true
    readonly property bool onList: av.Window.activeFocusItem === av
    function keyPlace() { return av.keyboard && list.visible ? list.itemAtIndex(selIndex) : null; }
    property ListKeys rowKeys: ListKeys {
        count: av.onList ? Activity.count : 0
        current: av.selIndex
        lit: av.keyboard
        leaves: true
        activate: false
        recoverOnShrink: false
        page: Math.max(1, Math.floor(list.height / av.rowH) - 1)
        onMoved: i => av.moveTo(i)
    }
    Accessible.role: Accessible.List
    Accessible.name: "Apps by activity"
    FocusRing { cornerRadius: Theme.r2 }

    Component.onCompleted: Activity.watch()
    Component.onDestruction: { Activity.setFilter(""); Activity.unwatch(); }

    Binding { target: Activity; property: "hold"; value: av.hoverRow !== null || av.keyboard || av.openShown }

    NumberAnimation on sheen {
        running: av.view === "loading" && av.visible && !Theme.reduceMotion
        from: 0; to: 1
        duration: Theme.shimmerMs
        loops: Animation.Infinite
    }

    function nameOf(item) { return item ? item.name : ""; }

    function toggleOpen(key, want) {
        const next = want === undefined ? (openKey === key ? "" : key) : (want ? key : "");
        Activity.openKey = next;
        const at = Activity.shown.indexOf(next);
        if (at >= 0) Qt.callLater(() => list.positionViewAtIndex(at, ListView.Contain));
    }
    function openMonitor() { Apps.run(["sh", "-c", Stats.MONITOR_SH]); }

    function openFilter(typed) {
        filterOpen = true;
        filterField.take(typed === "");
        if (typed !== "") filterField.insert(filterField.cursorPosition, typed);
    }
    function leaveFilter() {
        filterOpen = false;
        av.forceActiveFocus(Qt.TabFocusReason);
    }
    function fieldKey(e) {
        Island.noteKey();
        if (Nav.navigates(e.key) && e.key !== Qt.Key_Home && e.key !== Qt.Key_End) {
            if (Activity.count > 0) moveTo(Nav.move(e.key, selIndex, Activity.count, { page: Math.max(1, Math.floor(list.height / av.rowH) - 1) }));
            e.accepted = true;
        } else if ((e.key === Qt.Key_Return || e.key === Qt.Key_Enter) && Activity.count > 0) {
            moveTo(selIndex >= 0 ? selIndex : 0);
            e.accepted = true;
        } else if (e.key === Qt.Key_Escape && filterField.text === "") {
            leaveFilter();
            e.accepted = true;
        }
    }

    function moveTo(at) {
        if (at < 0 || at >= Activity.count) return;
        keyboard = true;
        if (av.Window.activeFocusItem !== av) av.forceActiveFocus(Qt.TabFocusReason);
        selKey = Activity.shown[at];
        list.positionViewAtIndex(at, ListView.Contain);
    }
    function move(by) {
        if (Activity.count === 0) return;
        moveTo(Math.max(0, Math.min(Activity.count - 1, (selIndex < 0 ? (by > 0 ? -1 : Activity.count) : selIndex) + by)));
    }

    property Item heldPill: null
    function act(action) {
        const item = list.itemAtIndex(selIndex);
        if (!item || item.locked) return;
        if (action !== "force") { Activity.press(item.key, action, item.name); return; }
        heldPill = item.forcePill;
        heldPill.begin();
    }
    function letGo() {
        if (heldPill) heldPill.end();
        heldPill = null;
    }
    onActiveFocusChanged: if (!activeFocus) letGo()
    Keys.onReleased: e => {
        if ((e.key === Qt.Key_Delete || e.key === Qt.Key_Backspace) && !e.isAutoRepeat && heldPill) { letGo(); e.accepted = true; }
    }

    Keys.onPressed: e => {
        Island.noteKey();
        const plain = !(e.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier));
        const enter = Nav.activates(e.key);
        if (rowKeys.handle(e)) { e.accepted = true; return; }
        if (plain && !av.onList && (Nav.direction(e.key) || enter)) return;
        if (plain && av.view === "list" && selIndex >= 0 && (e.key === Qt.Key_Right || (enter && openKey !== selKey))) { keyboard = true; toggleOpen(selKey, true); }
        else if (plain && openKey !== "" && (e.key === Qt.Key_Left || enter)) toggleOpen(openKey, false);
        else if ((e.key === Qt.Key_Delete || e.key === Qt.Key_Backspace) && av.view === "list" && selIndex >= 0) { if (!e.isAutoRepeat) act((e.modifiers & Qt.ShiftModifier) ? "force" : "stop"); }
        else if (e.key === Qt.Key_Escape && Activity.armedKey !== "") { letGo(); Activity.letGo(Activity.armedKey); }
        else if (e.key === Qt.Key_Escape && av.openShown) toggleOpen(openKey, false);
        else if (e.key === Qt.Key_Escape && av.filterShown) { filterField.clear(); filterOpen = false; }
        else {
            const start = av.view === "list" ? F.starts({ text: e.text, ctrl: !!(e.modifiers & Qt.ControlModifier), alt: !!(e.modifiers & Qt.AltModifier), meta: !!(e.modifiers & Qt.MetaModifier), f: e.key === Qt.Key_F }) : "";
            if (start === "") return;
            openFilter(start === "type" ? e.text : "");
        }
        e.accepted = true;
    }

    Item {
        id: head
        visible: av.shaped
        width: parent.width
        height: Theme.sp(24)
        Skeleton {
            visible: av.view === "loading"
            x: Theme.rowInset
            anchors.verticalCenter: parent.verticalCenter
            width: Theme.sp(56); height: Theme.sp(10)
            phase: av.sheen
        }
        Label {
            id: countLabel
            visible: av.view === "list" && !av.filterShown
            x: Theme.rowInset
            width: Math.min(implicitWidth, Math.max(0, (cols.visible ? cols.x : parent.width) - x - monitorBtn.width - Theme.s2))
            elide: Text.ElideRight
            anchors.verticalCenter: parent.verticalCenter
            text: Activity.countText + (Activity.sortBy === "name" ? " · " + (Activity.sortDir === "asc" ? "A–Z" : "Z–A") : "")
            size: Theme.tFootnote; weight: Theme.wSemibold; color: Theme.textTertiary

        }
        Ui.Button {
            id: monitorBtn
            visible: countLabel.visible
            anchors { left: countLabel.right; leftMargin: Theme.s1; verticalCenter: parent.verticalCenter }
            height: parent.height; width: height
            kind: "quiet"
            icon: "arrow-square-out"
            size: Theme.tFootnote
            tone: Theme.textTertiary
            label: "Open full monitor"
            onClicked: av.openMonitor()
        }
        Ui.SearchField {
            id: filterField
            visible: av.filterShown
            anchors.verticalCenter: parent.verticalCenter
            width: Math.max(Theme.sp(96), (cols.visible ? cols.x - Theme.s2 : parent.width) - matchCount.width - Theme.s2)
            height: parent.height
            tabbable: false
            placeholder: "Filter apps"
            name: "Filter apps"
            description: Activity.countText
            onTextChanged: Activity.setFilter(text)
            onTypingChanged: if (!typing && text === "") av.filterOpen = false
            onKeyPressed: e => av.fieldKey(e)
        }
        Label {
            id: matchCount
            visible: av.filterShown
            anchors { left: filterField.right; leftMargin: Theme.s2; verticalCenter: parent.verticalCenter }
            text: Activity.filter !== "" ? Activity.countText : ""
            size: Theme.tFootnote; weight: Theme.wSemibold; color: Theme.textTertiary; tabular: true
        }
        Row {
            id: cols
            visible: av.view === "list" && (!av.filterShown || parent.width - implicitWidth > Theme.sp(220))
            anchors { right: parent.right; rightMargin: Theme.rowInset; verticalCenter: parent.verticalCenter }
            spacing: Theme.s2
            Ui.SortHeader {
                width: av.cpuW; height: parent.parent.height
                text: "CPU"
                active: Activity.sortBy === "cpu"
                ascending: Activity.sortDir === "asc"
                said: Activity.sortText
                onPicked: Activity.pickSort("cpu")
                HoverHandler { id: cpuHover }
                Tip { text: "100% is the whole machine busy · " + Activity.cpus + " threads"; shown: cpuHover.hovered; below: true }
            }
            Ui.SortHeader {
                width: av.memW; height: parent.parent.height
                text: "Memory"
                active: Activity.sortBy === "mem"
                ascending: Activity.sortDir === "asc"
                said: Activity.sortText
                onPicked: Activity.pickSort("mem")
            }
            Item { width: av.caretW; height: 1 }
        }
    }

    Column {
        id: stage
        y: av.topY
        width: parent.width
        visible: av.view !== "list"
        height: visible ? implicitHeight : 0

        Column {
            visible: av.view === "loading"
            width: parent.width
            Repeater {
                model: av.placeholders
                Item {
                    width: parent.width
                    height: av.rowH
                    Skeleton { x: Theme.rowInset; anchors.verticalCenter: parent.verticalCenter; width: Theme.rowMark; height: width; radius: Theme.r1; phase: av.sheen }
                    Column {
                        x: Theme.rowInset + Theme.rowMark + Theme.rowGap
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: Theme.s1 + 2
                        Skeleton { width: Theme.sp(150); height: Theme.sp(12); phase: av.sheen }
                        Skeleton { width: Theme.sp(86); height: Theme.sp(10); phase: av.sheen }
                    }
                    Skeleton { anchors { right: parent.right; rightMargin: Theme.rowInset; verticalCenter: parent.verticalCenter } width: av.cpuW + av.memW + Theme.s2; height: Theme.sp(12); phase: av.sheen }
                }
            }
        }

        Ui.EmptyState {
            visible: av.view === "empty"
            width: parent.width
            topPadding: Theme.s5; bottomPadding: Theme.s5
            glyph: "\u{f003b}"
            title: "No apps running"
            body: "Apps you open from the launcher or a terminal show up here, with what each one uses."
        }

        Item {
            visible: av.view === "error"
            width: parent.width
            height: errorNotice.height + Theme.s5
            Ui.Notice {
                id: errorNotice
                y: Theme.s2
                glyph: "\u{f0026}"
                title: "Can't read what's running"
                detail: "Your apps' numbers aren't available right now."
                action: "Read again"
                onActed: Activity.retry()
            }
        }
    }

    Label {
        visible: av.noMatch
        x: Theme.rowInset
        y: av.topY
        width: parent.width - Theme.rowInset * 2
        height: av.rowH
        verticalAlignment: Text.AlignVCenter
        elide: Text.ElideRight
        text: "No apps match \u201c" + Activity.filter + "\u201d"
        size: Theme.tSub; color: Theme.textTertiary
    }

    ScrollFade { flickable: list }
    ScrollHint { flickable: list; inside: true }
    ListView {
        id: list
        y: av.topY
        visible: av.view === "list"
        width: parent.width
        height: visible ? Math.min(contentHeight, av.listMax) : 0
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        model: Activity.rows

        FluidHighlight {
            parent: list.contentItem
            radius: Theme.r2
            target: av.keyboard ? list.itemAtIndex(av.selIndex) : av.hoverRow
            ring: av.keyboard
        }

        delegate: Item {
            id: row
            required property int index
            required property string key
            required property string appId
            required property string label
            required property int procs
            required property real cpu
            required property bool locked
            required property string tone
            required property string heat
            required property string cpuText
            required property string memText
            required property string swapText
            required property string detail
            required property string note
            readonly property var entry: appId !== "" ? DesktopEntries.heuristicLookup(appId) : null
            readonly property string name: entry && entry.name ? entry.name : label
            readonly property string logo: ProcRows.logo(name)
            readonly property string iconPath: logo ? Qt.resolvedUrl("../../assets/" + logo) : entry && entry.icon ? NotifAdapters.iconSource(entry.icon) : ""
            readonly property bool lit: av.hoverRow === row || (av.keyboard && av.selKey === key)
            readonly property bool armed: Activity.armedKey === key && Activity.armedAction === "force"
            readonly property Item forcePill: forceBtn
            readonly property bool stuck: A.noteWarns(note)
            readonly property bool offered: !locked && !Activity.busy && (lit || armed || stuck || stopBtn.activeFocus || forceBtn.activeFocus)
            readonly property bool open: av.openKey === key
            readonly property var kidList: open ? Activity.childrenOf(key) : []
            width: list.width
            height: av.rowH + kids.height
            Accessible.role: Accessible.ListItem
            Accessible.selected: av.keyboard && av.selKey === key
            Accessible.name: name + ", " + heat + ", " + cpuText + " CPU" + (memText !== "" ? ", " + memText : "") + (swapText !== "" ? ", " + swapText : "") + ", " + detail + (locked ? ", your session needs it" : "")
            Accessible.description: open ? "Processes shown" : "Press to show its processes"
            Accessible.onPressAction: av.toggleOpen(row.key)

            MouseArea {
                width: parent.width
                height: av.rowH
                cursorShape: Qt.PointingHandCursor
                Accessible.ignored: true
                onClicked: av.toggleOpen(row.key)
            }

            ListRow {
                width: parent.width
                height: av.rowH
                minHeight: av.rowH
                markSize: Math.max(Theme.rowMark, Theme.sp(20))
                lead: Item {
                    id: iconBox
                    anchors.fill: parent
                    IconImage { anchors.fill: parent; visible: row.iconPath !== ""; source: row.iconPath; asynchronous: true }
                    Ui.MarkTile {
                        readonly property var byName: Marks.letterMark(row.name)
                        visible: row.iconPath === ""
                        anchors.fill: parent
                        size: Math.round(iconBox.width)
                        letter: byName.letter
                        tone: byName.tone
                    }
                }
                title: row.name
                titleWeight: Theme.wMedium
                titleSize: Theme.tBody
                sub: row.note !== "" ? row.note : row.locked ? "Your session needs it" : row.detail
                subColor: row.stuck ? Theme.orange : Theme.textTertiary
                forceStacked: false
                trail: Item {
                    width: av.stacked ? Math.max(nums.width, acts.width) : nums.width + (row.offered ? acts.width + Theme.s3 : 0)
                    height: av.stacked ? nums.height + Theme.s1 + acts.height : Math.max(nums.height, acts.height)
                    Row {
                        id: nums
                        anchors.right: parent.right
                        y: av.stacked && row.offered ? 0 : (parent.height - height) / 2
                        spacing: Theme.s2
                        Label {
                            visible: row.tone !== "" && !av.stacked
                            anchors.verticalCenter: parent.verticalCenter
                            text: row.heat
                            size: Theme.tCaption; weight: Theme.wMedium
                            color: row.tone === "red" ? Theme.red : Theme.orange
                        }
                        Label {
                            width: av.cpuW; horizontalAlignment: Text.AlignRight
                            text: row.cpuText
                            size: Theme.tSub; weight: Theme.wMedium; tabular: true
                            color: row.tone === "red" ? Theme.red : row.tone === "orange" ? Theme.orange : Theme.textPrimary
                        }
                        Label {
                            width: av.memW; horizontalAlignment: Text.AlignRight
                            text: row.memText !== "" ? row.memText : "–"
                            size: Theme.tSub; tabular: true; color: Theme.textSecondary
                            HoverHandler { id: memHover }
                            Tip { text: row.swapText; shown: memHover.hovered && row.swapText !== ""; below: true }
                        }
                        Icon {
                            width: av.caretW
                            anchors.verticalCenter: parent.verticalCenter
                            name: row.open ? "caret-down" : "caret-right"
                            size: Theme.sp(Theme.tCaption)
                            color: Theme.textTertiary
                        }
                    }
                    Row {
                        id: acts
                        anchors.right: parent.right
                        anchors.rightMargin: av.stacked ? 0 : nums.width + Theme.s3
                        y: av.stacked ? nums.height + Theme.s1 : (parent.height - height) / 2
                        spacing: Theme.s1
                        visible: row.offered
                        Ui.Button {
                            id: stopBtn
                            height: Theme.sp(28); size: Theme.tFootnote
                            kind: "secondary"
                            text: "Stop"
                            label: "Stop " + row.name
                            onClicked: Activity.press(row.key, "stop", row.name)
                        }
                        Ui.HoldPill {
                            id: forceBtn
                            implicitHeight: Theme.sp(28); size: Theme.tFootnote
                            text: "Hold to quit"
                            Accessible.name: "Hold to force quit " + row.name
                            onHoldingChanged: if (holding) Activity.holdRow(row.key, "force"); else if (!fired) Activity.letGo(row.key)
                            onConfirmed: { Activity.confirmRow(row.key, "force", row.name); if (av.heldPill === forceBtn) av.heldPill = null; }
                            HoverHandler { id: forceHover }
                            Tip { text: "Ends it at once; unsaved work is lost"; shown: forceHover.hovered && !forceBtn.holding; below: true }
                        }
                    }
                }
            }

            Column {
                id: kids
                y: av.rowH
                width: parent.width
                visible: row.open
                height: visible ? implicitHeight : 0
                Repeater {
                    model: ScriptModel { values: row.kidList; objectProp: "pid" }
                    Item {
                        id: kid
                        required property var modelData
                        readonly property var info: row.kidList.find(c => c.pid === modelData.pid) || modelData
                        readonly property var line: A.childLine(info, Activity.cpus)
                        readonly property string note: Activity.childNotes[info.pid] || ""
                        readonly property bool retry: A.noteWarns(note)
                        readonly property bool stoppable: !Activity.busy && A.canStopChild(row.locked, info, note)
                        readonly property bool offered: stoppable && (retry || kidHover.hovered || kidStop.activeFocus || (av.keyboard && av.selKey === row.key))
                        width: kids.width
                        height: av.childH
                        Accessible.role: Accessible.ListItem
                        Accessible.name: line.title + ", " + line.cpu + " CPU, " + line.mem + (note !== "" ? ", " + note : info.protected ? ", your session needs it" : "")
                        HoverHandler { id: kidHover }
                        Label {
                            x: Theme.rowInset + Theme.rowMark + Theme.rowGap
                            anchors.verticalCenter: parent.verticalCenter
                            width: Math.max(0, (kid.offered ? kidStop.x : kidNums.x) - x - Theme.s2)
                            elide: Text.ElideRight
                            text: kid.line.title + (kid.note ? " · " + kid.note : "")
                            size: Theme.tFootnote; color: kid.retry ? Theme.orange : Theme.textSecondary; tabular: true
                            Tip { text: parent.text; shown: kidHover.hovered && parent.truncated; below: true }
                        }
                        Row {
                            id: kidNums
                            anchors { right: parent.right; rightMargin: Theme.rowInset; verticalCenter: parent.verticalCenter }
                            spacing: Theme.s2
                            Label {
                                width: av.cpuW; horizontalAlignment: Text.AlignRight
                                text: kid.line.cpu
                                size: Theme.tFootnote; tabular: true; color: Theme.textSecondary
                            }
                            Label {
                                width: av.memW; horizontalAlignment: Text.AlignRight
                                text: kid.line.mem
                                size: Theme.tFootnote; tabular: true; color: Theme.textTertiary
                            }
                            Item { width: av.caretW; height: 1 }
                        }
                        Ui.Button {
                            id: kidStop
                            visible: kid.offered
                            anchors { right: kidNums.left; rightMargin: Theme.s2; verticalCenter: parent.verticalCenter }
                            height: Theme.sp(24); size: Theme.tCaption
                            kind: "secondary"
                            text: kid.retry ? "Stop again" : "Stop"
                            label: (kid.retry ? "Stop again: " : "Stop ") + kid.line.title
                            onClicked: Activity.endChild(row.key, kid.info.pid, kid.info.comm)
                        }
                    }
                }
            }

            HoverHandler {
                onHoveredChanged: {
                    if (hovered) { av.keyboard = false; av.selKey = row.key; av.hoverRow = row; }
                    else if (av.hoverRow === row) av.hoverRow = null;
                }
            }
        }
    }
}
