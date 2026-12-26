import QtQuick
import Quickshell
import Quickshell.Io
import qs.config
import qs.components
import qs.components.ui as Ui
import qs.services
import "../../services/jobs.mjs" as Jobs
import "../../services/sizes.mjs" as Sizes
import "../../services/keynav.mjs" as Nav

FocusScope {
    id: cp
    Accessible.role: Accessible.Grouping
    Accessible.name: Island.titleOf("cleanup")
    property bool inStrip: false
    focus: true
    implicitWidth: Theme.panelM
    implicitHeight: view === "projects" ? projects.y + projects.implicitHeight : view === "caches" ? caches.y + caches.implicitHeight + 10 : col.y + col.implicitHeight + 20
    property string view: "leftovers"
    function takeView() { if (Island.cleanupView) { view = Island.cleanupView; Island.cleanupView = ""; } }
    Connections { target: Island; function onCleanupViewChanged() { cp.takeView(); } }

    property int days: 30
    property var report: null              // (not `data`: that is every Item's children list)
    property bool loading: true
    property string error: ""
    property var storage: null
    property var marked: ({})
    readonly property int markedCount: Object.keys(marked).length
    property int sel: 0
    property bool keyboard: false
    property Item hoverRow: null
    readonly property bool recovering: view === "recovery"
    readonly property var batches: report?.recovery || []
    readonly property var downloads: report?.leftovers || []
    readonly property var reviewRows: recovering ? batches : downloads.filter(r => r.safe).concat(downloads.filter(r => !r.safe))
    property bool pendingRefresh: false
    function cached() {
        const saved = PanelCache.get("cleanup-" + days);
        return saved?.version === 2 ? saved : null;
    }
    onViewChanged: { if (ask.visible) ask.reject(); keyboard = false; }
    onReportChanged: {
        if (ask.visible) ask.reject();
        marked = ({});
        sel = 0;
    }
    ConfirmationDialog {
        id: ask
        parent: cp
        property var args: []
        property string what: ""
        confirmLabel: "Move to Trash"
        onConfirmed: if (!cp.acting && args.length) cp.act(args, false, what)
    }
    function askMove(title, detail, args, what) {
        if (acting || ask.visible || !args.length) return;
        ask.title = title;
        ask.message = detail;
        ask.args = args;
        ask.what = what;
        ask.open();
    }
    function reviewMove(item) {
        if (!item.safe || !item.identities || !item.paths.length) return;
        const args = ["trash-path", "--checked", String(days)];
        item.paths.forEach((p, i) => args.push(p, item.identities[i]));
        askMove("Move " + item.label + " to Trash?", item.detail + ". Space stays used until you empty Trash.", args, item.label);
    }
    property string status: ""
    property string undoBatch: ""
    readonly property var rows: report && report.unused ? report.unused : []
    readonly property string phase: error !== "" ? "error" : !report ? "loading" : report.skills === 0 ? "empty" : "content"

    function load(fresh) {
        if (reader.running) { pendingRefresh = true; return; }
        loading = true;
        error = "";
        reader.command = [Paths.bin + "/kuwai-cleanup", "--days", String(days)].concat(fresh ? ["--fresh"] : []);
        reader.running = true;
    }
    Component.onCompleted: { takeView(); if (!report) report = cached(); load(false); watch(); }
    onDaysChanged: { marked = ({}); report = cached(); load(false); }

    Process {
        id: reader
        stdout: StdioCollector {
            onStreamFinished: {
                try { const fresh = JSON.parse(text); if (fresh.days === cp.days && fresh.version === 2) { cp.report = fresh; PanelCache.put("cleanup-" + fresh.days, fresh); } }
                catch (e) { if (!cp.report) cp.error = "Couldn't read the report"; }
                cp.loading = false;
            }
        }
        onExited: code => {
            if (cp.pendingRefresh) { cp.pendingRefresh = false; Qt.callLater(() => cp.load(true)); return; }
            if (code !== 0) { if (!cp.report) cp.error = "Couldn't look through your agents' skills"; cp.loading = false; } }
    }
    property var job: null
    property bool starting: false
    readonly property bool acting: starting || Jobs.running(job)
    function watch() { if (!watcher.running) watcher.running = true; }
    Process {
        id: starter
        stdout: StdioCollector {
            onStreamFinished: {
                let r = {};
                try { r = JSON.parse(text); } catch (e) {}
                cp.starting = false;
                if (r.ok || r.busy) cp.watch();
                else cp.status = "Couldn't start that";
            }
        }
    }
    Process {
        id: watcher
        command: [Paths.bin + "/kuwai-job", "status", "cleanup"]
        stdout: StdioCollector {
            onStreamFinished: {
                cp.job = Jobs.parse(text);
                if (Jobs.running(cp.job)) { cp.status = Jobs.cleanupBusy(cp.job); again.restart(); return; }
                if (!Jobs.unseen(cp.job)) return;
                cp.status = Jobs.cleanupNote(cp.job);
                cp.undoBatch = Jobs.cleanupPutBack(cp.job) ? cp.job.result?.batchId || "" : "";
                cp.marked = ({});
                acker.command = [Paths.bin + "/kuwai-job", "ack", "cleanup", cp.job.id];
                acker.running = true;
                cp.load(true);
            }
        }
    }
    Timer { id: again; interval: 1000; onTriggered: cp.watch() }
    Process { id: acker }
    function act(args, putBack, what) {
        if (acting) return;
        starting = true;
        starter.command = [Paths.bin + "/kuwai-job", "start", "cleanup", ["keep", "unkeep"].includes(args[0]) ? "pin:" + what : Jobs.cleanupLabel(putBack, what), "--", Paths.bin + "/kuwai-cleanup"].concat(args);
        starter.running = true;
    }
    function toggle(name) {
        if (!rows.some(r => r.name === name && !r.kept)) return;
        const m = Object.assign({}, marked);
        if (m[name]) delete m[name]; else m[name] = true;
        marked = m;
    }
    function markAll() {
        const all = markedCount > 0 && markedCount === rows.filter(r => !r.kept).length;
        const m = {};
        if (!all) for (const r of rows) if (!r.kept) m[r.name] = true;
        marked = m;
    }
    function trashMarked() {
        if (!markedCount || acting) return;
        const chosen = rows.filter(r => marked[r.name] && !r.kept && r.identity && r.path);
        if (chosen.length !== markedCount) { status = "Refresh and review the selection again"; return; }
        const what = chosen.length === 1 ? chosen[0].name : chosen.length + " skills";
        const args = ["trash", "--checked", String(days)];
        chosen.forEach(r => args.push(r.path, r.identity));
        askMove("Move " + what + " to Trash?", "The selected skills will no longer be available. Restore them in Recovery.", args, what);
    }
    function onList() {
        const it = cp.Window.activeFocusItem;
        return it === cp || it === list || (!!it && it === list.currentItem);
    }
    property ListKeys rowKeys: ListKeys {
        count: cp.rows.length
        current: cp.sel
        lit: cp.keyboard
        leaves: true
        recoverOnShrink: false
        onMoved: i => cp.sel = i
        onActivated: i => cp.toggle(cp.rows[i].name)
    }
    readonly property var keyMap: ({ home: view === "skills" && list.visible ? list : viewSwitch,
        more: [{ k: ["Ctrl", "Tab"], t: "Next section" }].concat(view === "skills" ? [{ k: ["↵"], t: "Mark, or unmark" }, { k: ["Ctrl", "A"], t: "Mark all" }, { k: ["⌫"], t: "Move the marked to Trash" }] : []) })
    function gb(b) { return Sizes.bytes(b); }

    Keys.onPressed: e => {
        Island.noteKey();
        if (ask.visible) return;
        if (e.isAutoRepeat && [Qt.Key_Backspace, Qt.Key_Delete, Qt.Key_Space, Qt.Key_A].includes(e.key)) { e.accepted = true; return; }
        if ((e.key === Qt.Key_Tab || e.key === Qt.Key_Backtab) && (e.modifiers & Qt.ControlModifier)) {
            const ids = viewSwitch.options.map(o => o.id);
            const back = e.key === Qt.Key_Backtab || (e.modifiers & Qt.ShiftModifier);
            view = ids[(ids.indexOf(view) + (back ? ids.length - 1 : 1)) % ids.length];
            e.accepted = true;
            return;
        }
        if (view !== "skills" || !rows.length || !!error) return;
        if (e.key === Qt.Key_A && (e.modifiers & Qt.ControlModifier)) { markAll(); e.accepted = true; return; }
        if (!onList()) return;
        if (rowKeys.handle(e)) keyboard = true;
        else if (e.key === Qt.Key_Delete || e.key === Qt.Key_Backspace) trashMarked();
        else return;
        list.positionViewAtIndex(sel, ListView.Contain);
        e.accepted = true;
    }

    Item {
        id: head
        visible: !cp.inStrip
        x: Theme.s4; y: Theme.s4
        width: cp.width - Theme.s4 * 2
        height: visible ? Theme.sp(26) : 0
        Label { anchors.verticalCenter: parent.verticalCenter; text: "Cleanup"; size: Theme.tTitle3; weight: Theme.wSemibold }
    }
    Segmented {
        id: viewSwitch
        focus: true
        x: Theme.s4; y: cp.inStrip ? Theme.s2 : head.y + head.height + Theme.s3
        width: Math.min(implicitWidth, cp.width - Theme.s4 * 2)
        label: "Cleanup section"
        options: [{ id: "leftovers", label: "Review" }, { id: "projects", label: "Projects" },
                  { id: "caches", label: "Caches" }, { id: "skills", label: "Skills" }, { id: "recovery", label: "Recovery" }]
        current: cp.view
        onPicked: id => cp.view = id
    }
    Segmented {
        id: daysSwitch
        readonly property bool below: viewSwitch.width + width + 56 > cp.width
        visible: cp.view === "skills"
        x: below ? Theme.s4 : cp.width - Theme.s4 - width
        y: below ? viewSwitch.y + viewSwitch.height + Theme.s2 : viewSwitch.y
        options: [{ id: "30", label: "30 days" }, { id: "90", label: "90" }, { id: "180", label: "180" }]
        label: "Usage period"
        current: String(cp.days)
        onPicked: id => cp.days = Number(id)
    }
    Loader {
        id: projects
        y: viewSwitch.y + viewSwitch.height
        width: cp.width
        active: cp.view === "projects"
        visible: active
        sourceComponent: SweepPanel { embedded: true; maxH: Island.room(cp.inStrip) - projects.y - Theme.s2 }
    }
    Loader {
        id: caches
        y: viewSwitch.y + viewSwitch.height
        width: cp.width
        active: cp.view === "caches"
        visible: active
        sourceComponent: CachesView { seed: cp.storage; maxHeight: Island.room(cp.inStrip) - caches.y - 10 }
    }
    Column {
        id: col
        x: Theme.s4; y: (daysSwitch.visible && daysSwitch.below ? daysSwitch.y + daysSwitch.height : viewSwitch.y + viewSwitch.height) + 10
        visible: cp.view === "skills" || cp.view === "leftovers" || cp.recovering
        width: cp.width - Theme.s4 * 2
        spacing: 14

        Ui.Notice {
            visible: cp.phase === "error"
            icon: "warning"
            title: cp.error
            action: "Check again"
            onActed: cp.load(true)
        }

        // ── The number ──────────────────────────────────────────────────
        Column {
            id: theNumber
            visible: cp.view === "skills"
            width: parent.width
            spacing: 2
            Skeleton {
                visible: cp.phase === "loading"
                width: Theme.sp(150); height: Theme.tClock * 2 - 8
                radius: Theme.r2
            }
            Label {
                width: parent.width; wrapMode: Text.Wrap
                text: !cp.report ? "Checking skill usage…" : cp.phase === "empty" ? "No installed skills"
                    : cp.rows.length ? cp.rows.length + " with no recorded use in " + cp.days + " days" : "No skills to review"
                size: Theme.tHeadline; weight: Theme.wSemibold
            }
            Label {
                width: parent.width; wrapMode: Text.Wrap
                text: cp.report?.coverage || "Usage estimates depend on available history."
                size: Theme.tSub; color: Theme.textSecondary
            }
        }
        // ── The skills nobody used ──────────────────────────────────────
        // More that way: the rows fade, and a thumb shows while it scrolls.
        Column {
            visible: cp.view === "skills" && cp.phase === "loading"
            width: parent.width
            spacing: 2
            SkeletonRows { width: parent.width; count: 4; rowH: Theme.sp(44); mark: 0; inset: Theme.s2; lines: [Theme.sp(160), Theme.sp(110)]; trail: Theme.sp(64) }
        }
        ScrollFade { flickable: list }
        ScrollHint { flickable: list; inside: true }
        ListView {
            id: list
            visible: cp.view === "skills" && cp.phase === "content" && cp.rows.length > 0
            activeFocusOnTab: true
            keyNavigationEnabled: false
            function keyPlace() { return itemAtIndex(cp.sel); }
            onActiveFocusChanged: cp.keyboard = activeFocus && !FocusVia.pointerish()
            Accessible.role: Accessible.List
            Accessible.name: "Skills"
            width: parent.width
            // Room for the leftovers and the action under it (the island has a ceiling).
            height: Math.min(contentHeight, Math.max(Theme.sp(44) + 2, Island.room(cp.inStrip) - col.y - Theme.s5
                                - theNumber.height - action.height - 2 * col.spacing))
            clip: true
            spacing: 2
            boundsBehavior: Flickable.StopAtBounds
            model: cp.rows
            FluidHighlight {
                parent: list.contentItem
                radius: Theme.r2
                target: cp.keyboard ? list.itemAtIndex(cp.sel) : cp.hoverRow
                ring: cp.keyboard
            }
            delegate: Item {
                id: row
                required property var modelData
                required property int index
                readonly property bool on: !!cp.marked[modelData.name]
                width: list.width
                height: Theme.sp(44)
                Accessible.role: Accessible.CheckBox
                Accessible.name: modelData.name + ", " + modelData.tokens + " estimated tokens" + (on ? ", marked" : "")
                Accessible.checked: on
                Accessible.checkable: true
                Accessible.selected: cp.sel === row.index
                // The mark: a box, filled when marked.
                Rectangle {
                    id: box
                    x: 10; anchors.verticalCenter: parent.verticalCenter
                    width: Theme.sp(18); height: width; radius: Theme.r1 / 2
                    color: row.on ? Theme.accentFill : "transparent"
                    border.width: row.on ? 0 : 1.5
                    border.color: Theme.edge(4)
                    Behavior on color { ColorAnimation { duration: Theme.microMs } }
                    Icon {
                        anchors.centerIn: parent
                        visible: row.on
                        name: "check"; style: "bold"; size: Theme.sp(Theme.tCaption)
                        color: Theme.contrastInk(Theme.accentFill)
                    }
                }
                Column {
                    anchors { left: box.right; leftMargin: 12; right: cost.left; rightMargin: 12; verticalCenter: parent.verticalCenter }
                    spacing: 1
                    Label { width: parent.width; elide: Text.ElideRight; text: row.modelData.name; size: Theme.tBody; weight: Theme.wMedium }
                    Row {
                        width: parent.width
                        spacing: Theme.s1
                        Repeater {
                            model: Array.from(new Set(row.modelData.agents.map(a => a.replace(/\s*\(.*$/, ""))))
                            delegate: AgentMark {
                                required property string modelData
                                anchors.verticalCenter: parent.verticalCenter
                                width: Theme.sp(Theme.s4); height: width
                                agent: modelData
                                name: modelData
                            }
                        }
                        Label {
                            anchors.verticalCenter: parent.verticalCenter
                            width: parent.width - x; elide: Text.ElideRight
                            text: (row.modelData.agents.length ? row.modelData.agents.join(", ") : "Every agent that reads ~/.agents")
                                + (row.modelData.copies > 1 ? " · " + row.modelData.copies + " copies" : "")
                            size: Theme.tFootnote; color: Theme.textTertiary
                        }
                    }
                }
                Label {
                    id: cost
                    anchors { right: parent.right; rightMargin: 12; verticalCenter: parent.verticalCenter }
                    text: "≈ " + row.modelData.tokens + " tokens"
                    size: Theme.tSub; color: Theme.textSecondary
                    tabular: true
                }
                HoverHandler {
                    cursorShape: Qt.PointingHandCursor
                    onHoveredChanged: {
                        if (hovered) { cp.keyboard = false; cp.sel = row.index; cp.hoverRow = row; }
                        else if (cp.hoverRow === row) cp.hoverRow = null;
                    }
                }
                TapHandler { onTapped: cp.toggle(row.modelData.name) }
                Accessible.onPressAction: cp.toggle(row.modelData.name)
                Accessible.onToggleAction: cp.toggle(row.modelData.name)
            }
        }

        ScrollFade { flickable: review }
        CleanupReview {
            id: review
            owner: cp
            visible: cp.view !== "skills" && cp.phase !== "error"
            width: parent.width
            available: Math.max(Theme.sp(80), Island.room(cp.inStrip) - col.y - Theme.s5 - (action.visible ? action.height + col.spacing : 0))
        }
        Row {
            id: action
            visible: cp.view === "skills" || cp.status !== "" || cp.acting
            width: parent.width
            spacing: Theme.s2
            Ui.Button {
                visible: cp.view === "skills" && cp.markedCount > 0
                enabled: !cp.acting
                text: "Review " + cp.markedCount
                onClicked: cp.trashMarked()
            }
            Label {
                visible: !(cp.view === "skills" && cp.markedCount > 0)
                width: Math.max(0, action.width - (markButton.visible ? markButton.width + action.spacing : 0)
                    - (recover.visible ? recover.width + action.spacing : 0))
                height: Math.max(Theme.controlMin, Theme.sp(34))
                verticalAlignment: Text.AlignVCenter
                wrapMode: Text.Wrap; maximumLineCount: 2; elide: Text.ElideRight
                text: cp.status || (cp.acting ? "Checking…" : cp.rows.length && cp.view === "skills" ? "Space to select" : "")
                size: Theme.tFootnote; color: Theme.textSecondary
            }
            Ui.Button {
                id: markButton
                visible: cp.view === "skills" && cp.rows.length > 1
                kind: "quiet"
                text: cp.markedCount ? "Clear selection" : "Select all"
                onClicked: if (cp.markedCount) cp.marked = ({}); else cp.markAll()
            }
            Ui.Button {
                id: recover
                visible: !cp.recovering && cp.undoBatch !== "" && !cp.markedCount
                text: "Undo"
                enabled: !cp.acting
                onClicked: cp.act(["restore", cp.undoBatch], true, "")
            }
        }
    }
}
