import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Widgets
import qs.config
import qs.components
import qs.components.ui as Ui
import qs.components.ui
import qs.services
import "../../services/finished.mjs" as Inbox
import "../../services/agents.mjs" as Ag
import "../../services/approvals.mjs" as Ap

FocusScope {
    id: ap
    Accessible.role: Accessible.List
    Accessible.name: Island.titleOf("agents")
    Spoken { id: choice; live: ap.activeFocus; text: ap.rows[ap.sel] ? [String(ap.rows[ap.sel].title || ""), ap.rows[ap.sel].word || ap.word(ap.rows[ap.sel].state), (ap.sel + 1) + " of " + ap.rows.length].filter(Boolean).join(", ") : "No agents running" }
    focus: true
    implicitWidth: Theme.textScale >= 1.5 ? Theme.panelM : Theme.panelS
    implicitHeight: col.implicitHeight + (ap.inStrip ? Theme.s2 + Theme.s5 : Theme.s4 + Theme.s5)

    property int sel: 0
    property bool grouped: false
    property var expanded: []
    readonly property bool hidden: Agents.privateView
    property string picked: ""
    onHiddenChanged: if (hidden) { picked = ""; hoverRow = null; letGoHold(); }
    function choose(i) { sel = i; picked = rows[i]?.key || ""; }
    function regroup() {
        if (hidden) return;
        grouped = !grouped;
        list.forceActiveFocus();
        Qt.callLater(() => list.positionViewAtIndex(sel, ListView.Contain));
    }
    property bool keyboard: Island.via === "key"
    property Item hoverRow: null          // the row under the pointer (the highlight goes there)

    // ── What runs where, on what ────────────────────────────────────────
    // The model a kitty pane runs is in its agent's own session log
    // (bin/kuwai-agent-models); asked when this opens and every 30 s while
    // it's open, never while it's closed.
    property var models: ({})
    readonly property var modelArgs: Kittymux.running.filter(r => r.where).map(r => r.agent + ":" + r.where)
    Process {
        id: modelsProc
        command: [Paths.bin + "/kuwai-agent-models"].concat(ap.modelArgs)
        stdout: StdioCollector {
            onStreamFinished: { try { ap.models = JSON.parse(text) || {}; } catch (e) {} }
        }
    }
    function askModels() { if (!hidden && modelArgs.length && !modelsProc.running) modelsProc.running = true; }
    Binding { target: Providers; property: "agentsShown"; value: ap.visible }
    property var costs: null
    property int budget: Settings.agentBudget
    readonly property bool budgeted: budget > 0
    readonly property var t3Threads: T3Code.liveItems.map(i => String(i.thread || "")).filter(t => t)
    Process {
        id: costProc
        onExited: code => { if (code !== 0) ap.costs = null; }
        command: [Paths.bin + "/kuwai-agent-cost"].concat(ap.t3Threads)
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const v = JSON.parse(text);
                    ap.costs = v && v.available && !v.stale && v.today && v.threads ? v : null;
                } catch (e) { ap.costs = null; }
            }
        }
    }
    TickListener { every: "minute"; running: ap.visible && ap.budgeted; triggeredOnStart: true; onTriggered: if (!costProc.running) { ap.costs = null; costProc.running = true; } }
    function money(v) { return v >= 100 ? "$" + Math.round(v) : "$" + v.toFixed(2); }
    function costOf(thread) {
        const c = budgeted && costs && thread ? costs.threads[thread] : null;
        return c && c.cost >= 0.01 ? money(c.cost) + (c.priced ? "" : "+") : "";
    }
    readonly property string budgetLine: !budgeted || !costs ? ""
        : "Today ~" + money(costs.today.cost) + (costs.today.unpriced > 0 ? "+" : "") + " of your $" + budget + " budget"
    readonly property bool overBudget: budgeted && !!costs && costs.today.cost > budget
    Component.onCompleted: askModels()
    Timer { interval: 30000; repeat: true; running: ap.visible && !ap.hidden; onTriggered: ap.askModels() }
    property real now: Date.now()
    Timer { interval: 30000; repeat: true; running: ap.visible; triggeredOnStart: true; onTriggered: ap.now = Date.now() }
    readonly property real nextExpiry: Object.values(Kittymux.asks || {}).concat(AgentAnswers.asks).map(a => Number(a.until || 0) * 1000).filter(u => u > ap.now).reduce((m, u) => Math.min(m, u), Infinity)
    Timer {
        running: ap.visible && Number.isFinite(ap.nextExpiry)
        interval: Number.isFinite(ap.nextExpiry) ? Math.max(Theme.durInstant, ap.nextExpiry - Date.now()) : Theme.panelPollMs
        onTriggered: ap.now = Date.now()
    }
    readonly property var t3Answers: T3Code.answers
    function answerT3(r, decision) { if (r && r.request) T3Code.answer(r.thread, r.request.id, decision); }
    property bool inStrip: false
    readonly property string headerMeta: ""
    readonly property color headerMetaTone: Theme.textSecondary

    // "claude-opus-5-5" → "Opus 5.5", "grok-4.7" → "Grok 4.7", "gpt-6.1-sol" → "GPT-6.1 Sol".
    function modelName(m) {
        let s = String(m || "").trim();
        if (!s) return "";
        let c = /^claude-([a-z]+)-(\d+)-(\d+)/i.exec(s);
        if (c) return c[1].charAt(0).toUpperCase() + c[1].slice(1) + " " + c[2] + "." + c[3];
        c = /^gpt-([\d.]+)(?:-(.+))?$/i.exec(s);
        if (c) return "GPT-" + c[1] + (c[2] ? " " + c[2].charAt(0).toUpperCase() + c[2].slice(1) : "");
        return s.split("-").map(p => p.charAt(0).toUpperCase() + p.slice(1)).join(" ");
    }
    function on(model, effort) { const n = modelName(model); return n ? n + (effort ? " " + effort : "") : ""; }
    readonly property string phase: hidden ? "private" : rows.length > 0 ? "content"
        : (Kittymux.available && !Kittymux.loaded) || (T3Code.alive && T3Code.lastGoodAt === 0) ? "loading" : "empty"
    readonly property var rows: Inbox.arrange(every, grouped, expanded)
    readonly property var every: {
        const out = [];
        if (hidden) return [];
        const saved = T3Code.stale ? Inbox.requests(Inbox.unread(Ag.sessions([], T3Code.items, []), Agents.doneKeys), T3Code.items) : [];
        for (const x of Agents.inbox.concat(saved)) {
            const r = x.pane && x.pane.raw ? x.pane.raw : null, i = x.t3, d = x.hook;
            const ev = x.event ? Kittymux.eventById(x.event) : null;
            const m = r ? ap.models[r.agent + ":" + r.where] || {} : {};
            const location = Ag.locationOf(x, Limits.windows, Limits.now);
            const back = x.state === "limited" ? Ag.until(x.reset, ap.now) : "";
            out.push({
                project: Inbox.plain(location.project, 100), session: x, runKey: Inbox.runKey(x),
                word: x.state === "limited" ? "Failed · " + (i?.workspaceCredits ? "Out of credits" : back ? "Retry in " + back : "Limit reached")
                    : i?.status === "stopped" ? "Stopped" : x.stateKey === "blocked" ? (i && i.held ? "Waiting on background work" : x.src === "t3" ? "Waiting on another thread" : "Waiting")
                    : ({ approval: "Approval", question: "Question", request: "Request", woke: "Woke", goal: "Goal" })[x.stateKey] || "",
                stateKey: x.stateKey || x.state,
                key: Inbox.runKey(x) || x.key, src: x.src, agent: x.agent, who: i ? Providers.name(i.provider) : "", title: Inbox.plain(x.title, 180) || (x.src === "t3" ? "Untitled thread" : Kittymux.agentLabel(x.agent)),
                location,
                model: m.model ? ap.on(m.model, m.effort)
                    : i ? (Providers.modelName(i.provider, i.model) ? Providers.modelName(i.provider, i.model) + (i.effort ? " " + i.effort : "") : ap.on(i.model, i.effort))
                    : d ? ap.on(d.model, "") : "",
                modelId: m.model || (i && i.model) || (d && d.model) || "",
                state: x.state, ctx: m.context || (i && i.ctx) || 0, win: m.window || (i && i.win) || 0,
                warm: i && (x.state === "done" || x.state === "idle") ? Ag.warm(i.cacheUntil, ap.now) : "",
                cost: i ? ap.costOf(i.thread) : "",
                room: i && !i.workspaceCredits && x.state === "limited" ? Providers.roomFor(i.provider) : "", reply: Inbox.lastWords(i?.reply), evidence: Inbox.evidence(i),
                question: x.question || (ev && ev.severity === "needs-you" ? Notifs.readable(ev.body || "") : ""),
                request: i && T3Code.current ? i.request || null : null, own: AgentAnswers.askFor(x),
                answerable: x.state === "needs" && (AgentAnswers.askFor(x) ? true : r ? Kittymux.canAnswer(r) : !!(i && T3Code.current && i.request)),
                t: x.t, thread: x.thread, item: i, raw: r || d
            });
        }
        return out;
    }
    onRowsChanged: {
        const same = rows.findIndex(r => r.key === picked);
        sel = same >= 0 ? same : Math.min(sel, Math.max(0, rows.length - 1));
        if (list.followTop && !picked) Qt.callLater(() => list.positionViewAtBeginning());
    }
    readonly property int askN: rows.filter(r => r.answerable).length
    property int askedN: 0
    onAskNChanged: {
        if (askN > askedN && askedN === 0) { list.followTop = true; Qt.callLater(() => list.positionViewAtBeginning()); }
        askedN = askN;
    }
    readonly property bool crowded: askN > 0 && Theme.textScale >= 1.5
    function dismiss(r) {
        if (r?.runKey && !hidden) Agents.remember(r.runKey);
    }
    function clear(group) { if (!hidden) Agents.finish(Inbox.clearable(every, grouped, group)); }
    function go(r) {
        if (!r || hidden) return;
        if (r.fold) {
            picked = r.key;
            expanded = r.open ? expanded.filter(f => f !== r.foldId) : expanded.concat([r.foldId]);
            return;
        }
        if (r.src === "t3" && (!T3Code.env || !r.thread)) {
            Moments.failed({ label: "Couldn’t open this thread", still: "Check T3 Code", icon: "warning-circle" });
            return;
        }
        if (Agents.go(r.session)) Island.close();
    }
    function word(s) {
        return ({ needs: "Needs you", working: "Working", error: "Failed", limited: "Hit a limit", done: "Finished" })[s] || "";
    }
    function tone(s) {
        return s === "needs" ? Theme.orange : s === "limited" ? Theme.activityWarning : s === "error" ? Theme.red : s === "done" ? Theme.green : s === "working" ? Theme.cyan : Theme.textTertiary;
    }
    function letGoHold() { for (let i = 0; i < (rows || []).length; i++) { const it = list.itemAtIndex(i); it?.answerBox?.holdEnd(); } }
    onActiveFocusChanged: if (!activeFocus) letGoHold()
    onSelChanged: letGoHold()
    function askKey(e, release) {
        const ctrl = !!(e.modifiers & Qt.ControlModifier);
        const enter = e.key === Qt.Key_Return || e.key === Qt.Key_Enter;
        const back = e.key === Qt.Key_Backspace || e.key === Qt.Key_Delete;
        if (release && !e.isAutoRepeat && (enter || e.key === Qt.Key_Control)) letGoHold();
        if (!ctrl || !(enter || back)) return false;
        const it = list.itemAtIndex(sel);
        if (ap.hidden || !it?.answerBox?.visible) return false;
        const box = it.answerBox;
        const intent = Ap.keyIntent({ key: enter ? "Enter" : "Backspace", ctrl: true, repeat: e.isAutoRepeat, kind: release ? "release" : "press" }, box.risky);
        if (intent === "allow") box.keyAllow();
        else if (intent === "hold") box.holdBegin();
        else if (intent === "release") box.holdEnd();
        else if (intent === "deny") box.keyDeny();
        keyboard = true;
        return true;
    }
    function onList() {
        const it = ap.Window.activeFocusItem;
        return it === ap || it === list || (!!it && it === list.currentItem);
    }
    property ListKeys rowKeys: ListKeys {
        count: ap.rows.length
        current: ap.sel
        lit: ap.keyboard
        leaves: true
        page: 6
        recoverOnShrink: false
        onMoved: i => ap.choose(i)
        onActivated: i => ap.go(ap.rows[i])
    }
    readonly property var keyMap: ({ home: list, more: [{ k: ["↑", "↓"], t: "Choose" }, { k: ["↵"], t: "Open" }, { k: ["⌫"], t: "Done" },
        { k: ["Ctrl", "Shift", "⌫"], t: "Clear finished" }, { k: ["G"], t: "Group by project" }, { k: ["Ctrl", "Z"], t: "Undo Done" }, { k: ["Ctrl", "↵"], t: "Allow what it asks" }, { k: ["Ctrl", "⌫"], t: "Deny it" }] })
    Keys.onReleased: e => { if (askKey(e, true)) e.accepted = true; }
    Keys.onPressed: e => {
        Island.noteKey();
        if (onList() || e.key === Qt.Key_G || e.key === Qt.Key_Z) key(e);
    }
    function key(e) {
        if (ap.hidden) return;
        if (e.key === Qt.Key_G && !e.modifiers) { if (!e.isAutoRepeat) ap.regroup(); e.accepted = true; return; }
        if (e.key === Qt.Key_Z && e.modifiers === Qt.ControlModifier) { if (!e.isAutoRepeat) Agents.undo(); e.accepted = true; return; }
        if (e.key === Qt.Key_Backspace && e.modifiers === (Qt.ControlModifier | Qt.ShiftModifier)) {
            if (!e.isAutoRepeat && rows[sel]) clear(rows[sel].group);
            e.accepted = true;
            return;
        }
        if (askKey(e, false)) { e.accepted = true; return; }
        // Menu / Shift+F10: the chosen row's menu (what a right-click shows).
        if (e.key === Qt.Key_Menu || (e.key === Qt.Key_F10 && (e.modifiers & Qt.ShiftModifier))) {
            const it = list.itemAtIndex(sel);
            if (it && !it.modelData.fold) { list.positionViewAtIndex(sel, ListView.Contain); it.menu.popup(); }
            e.accepted = true;
            return;
        }
        if (rowKeys.handle(e)) keyboard = true;
        else if ((e.key === Qt.Key_Delete || e.key === Qt.Key_Backspace) && rows[sel]) {
            if (!e.isAutoRepeat) dismiss(rows[sel]);
        }
        else return;
        list.positionViewAtIndex(sel, ListView.Contain);
        list.followTop = sel === 0;
        e.accepted = true;
    }

    Column {
        id: col
        x: Theme.s4; y: ap.inStrip ? Theme.s2 : Theme.s4
        width: ap.width - 2 * Theme.s4
        spacing: Theme.s2
        Item {
            id: head
            visible: !ap.inStrip || ap.phase === "content" || undo.visible
            width: parent.width
            height: Math.max(Theme.sp(Theme.s5), actions.implicitHeight)
            Label {
                visible: !ap.inStrip
                anchors { left: parent.left; right: actions.left; verticalCenter: parent.verticalCenter }
                text: ap.grouped ? "Projects" : "Agents"
                size: Theme.tTitle3; weight: Theme.wSemibold
                elide: Text.ElideRight
            }
            Row {
                id: actions
                anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                spacing: Theme.s1
                Button {
                    id: undo
                    visible: !ap.hidden && Agents.undoKeys.length > 0
                    text: "Undo"
                    label: "Undo Done · Ctrl+Z"
                    kind: "quiet"; size: Theme.tSub
                    onClicked: Agents.undo()
                }
                Button {
                    visible: ap.phase === "content"
                    text: ap.grouped ? "By status" : "By project"
                    label: text + " · G"
                    kind: "quiet"; size: Theme.tSub
                    onClicked: ap.regroup()
                }
            }
        }
        Label {
            visible: !ap.hidden && T3Code.stale
            width: parent.width
            wrapMode: Text.Wrap
            text: "T3 Code last checked " + Qt.formatDateTime(new Date(T3Code.lastGoodAt), "MMM d, HH:mm") + " · Answers paused"
            color: Theme.orange
            size: Theme.tSub
        }
        Label {
            id: saveNote
            visible: Agents.saveFailed
            width: parent.width
            text: "Couldn’t save what you marked done."
            color: Theme.orange; size: Theme.tSub
            wrapMode: Text.Wrap
        }
        Ui.EmptyState {
            visible: ap.hidden
            icon: "lock"
            title: "Agent details hidden"
        }

        SkeletonRows {
            visible: ap.phase === "loading"
            width: parent.width
            count: Theme.textScale >= 1.5 ? 2 : 3
            plates: true
            rowH: Theme.sp(64)
            mark: Theme.sp(Theme.s5)
            markRadius: Theme.r1
            inset: Theme.s3
            trail: Theme.sp(24)
        }
        Label {
            visible: ap.phase === "loading"
            width: parent.width
            text: "Looking for your agents…"
            size: Theme.tFootnote; color: Theme.textTertiary
        }

        Ui.EmptyState {
            visible: ap.phase === "empty"
            topPadding: 8; bottomPadding: 8
            icon: "robot"
            title: "All caught up"
            body: "Nothing waiting. Start an agent in Search."
            actionLabel: "Search"
            onActionTriggered: Island.open("launcher", Island.screen, "pointer")
        }

        ListView {
            id: list
            visible: !ap.hidden && ap.phase === "content"
            focus: true
            activeFocusOnTab: true
            keyNavigationEnabled: false
            function keyPlace() { return itemAtIndex(ap.sel); }
            onActiveFocusChanged: ap.keyboard = activeFocus && !FocusVia.pointerish() && (ap.keyboard || Island.via === "key")
            function keyArrived() { ap.keyboard = true; }
            Accessible.role: Accessible.List
            Accessible.name: "Agents"
            opacity: visible ? 1 : 0
            width: parent.width
            readonly property real others: (saveNote.visible ? saveNote.height + col.spacing : 0) + (head.visible ? head.height + col.spacing : 0) + (footRow.visible ? footRow.height + col.spacing : 0)
                + (keyHints.visible ? keyHints.height + col.spacing : 0) + (health.visible ? health.height + col.spacing : 0)
                + (budgetNote.visible ? budgetNote.height + col.spacing : 0)
            readonly property real room: Theme.panelMaxH - (ap.inStrip ? Theme.sp(34) : 0) - col.y - Theme.s5
            readonly property real maxH: Math.max(Theme.sp(96), room - others)
            height: Math.min(contentHeight + bottomMargin, maxH)
            bottomMargin: Theme.s1
            clip: true
            spacing: Theme.s2
            boundsBehavior: Flickable.StopAtBounds
            property bool followTop: true
            onMovementEnded: followTop = atYBeginning
            model: ScriptModel { values: ap.rows; objectProp: "key" }
            add: Transition {
                enabled: !Theme.reduceMotion
                NumberAnimation { property: "opacity"; from: 0; to: 1; duration: Theme.microMs }
            }
            displaced: Transition {
                NumberAnimation { property: "y"; duration: Theme.reduceMotion ? 0 : Theme.reflowMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeInOut }
            }
            move: Transition {
                NumberAnimation { property: "y"; duration: Theme.reduceMotion ? 0 : Theme.reflowMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeInOut }
            }
            // One highlight for the list (fluid hover): it glides from row to row
            // under the pointer on the fast spring, and is the keyboard's ring.
            FluidHighlight {
                parent: list.contentItem
                radius: Theme.r3
                target: ap.keyboard ? (list.itemAtIndex(ap.sel) ? list.itemAtIndex(ap.sel).plate : null) : ap.hoverRow
                ring: ap.keyboard
                edge: ap.keyboard ? Qt.alpha(Theme.accent, 0.45) : Theme.edge(1)
            }
            delegate: Item {
                id: row
                required property var modelData
                required property int index
                readonly property bool needs: modelData.state === "needs"
                readonly property bool firstOfGroup: index === 0 || (ap.rows[index - 1] || {}).group !== modelData.group
                readonly property bool firstOfSection: firstOfGroup || (ap.rows[index - 1] || {}).section !== modelData.section
                readonly property real headH: firstOfSection ? Theme.sp(Theme.s5) + Theme.s2 : 0
                readonly property alias plate: plate
                width: list.width
                height: headH + lrow.implicitHeight + Theme.s2 * 2
                Button {
                    id: clearAll
                    visible: row.headH > 0 && row.modelData.section === "Finished" && Inbox.clearable(ap.every, ap.grouped, row.modelData.group).length > 1
                    anchors.right: parent.right
                    y: (row.headH - height) / 2
                    text: "Clear all"
                    label: "Clear all finished"
                    kind: "quiet"; size: Theme.tSub
                    onClicked: ap.clear(row.modelData.group)
                }
                Label {
                    visible: row.headH > 0
                    x: Theme.s1
                    width: parent.width - Theme.s2 - (clearAll.visible ? clearAll.width : 0)
                    y: (row.headH - height) / 2
                    text: row.modelData.section + (ap.grouped ? "  ·  " + row.modelData.project : "")
                    elide: Text.ElideRight
                    size: Theme.tSub; weight: Theme.wSemibold
                    color: row.needs ? Theme.orange : Theme.textSecondary
                }
                Rectangle {
                    id: plate
                    y: row.headH
                    width: parent.width
                    height: parent.height - row.headH
                    radius: Theme.r3
                    color: row.tinted ? Theme.tint(Theme.orange, Theme.tintAsk) : Theme.card
                    border.width: 1
                    border.color: row.tinted ? Qt.alpha(Theme.orange, Theme.edgeAsk) : Theme.cardEdge
                    Behavior on color { ColorAnimation { duration: Theme.colorMs } }
                    Behavior on border.color { ColorAnimation { duration: Theme.colorMs } }
                }
                readonly property bool dismissable: !!modelData.runKey
                readonly property var menu: rowMenu
                readonly property var askRaw: modelData.src === "kitty" ? modelData.raw : null
                readonly property var own: modelData.own || null
                property var lastOwn: null
                onOwnChanged: if (own) lastOwn = own
                readonly property var ownAnswer: lastOwn ? AgentAnswers.answers[lastOwn.id] || null : null
                readonly property var ownShown: own || (ownAnswer ? lastOwn : null)
                readonly property bool kittyAsks: !own && !!askRaw && Kittymux.canAnswer(askRaw)
                readonly property var hookAsk: kittyAsks ? Kittymux.askFor(askRaw) : null
                readonly property var t3Req: modelData.src === "t3" && needs && modelData.request ? modelData.request : null
                property string t3ReqId: ""
                onT3ReqChanged: if (t3Req && t3Req.id) t3ReqId = String(t3Req.id)
                Component.onCompleted: { if (t3Req && t3Req.id) t3ReqId = String(t3Req.id); if (own) lastOwn = own; }
                readonly property var answerBox: answerSlot.item
                readonly property var answer: answerBox && answerSlot.visible ? answerBox : null
                readonly property bool asking: !!answer && answer.asking
                readonly property bool tinted: !!answer && (answer.answering || answer.phase === "failed")
                function answerWith(choice) {
                    if (ap.hidden) return;
                    if (own) AgentAnswers.answer(own.id, choice, own.what);
                    else if (kittyAsks) Kittymux.answer(askRaw, choice);
                    else if (t3Req) ap.answerT3(modelData, choice === "allow" ? "accept" : "decline");
                }
                ContextMenu {
                    id: rowMenu
                    target: row
                    bounds: ap
                    title: row.modelData.title
                    ContextMenuLabel { text: row.modelData.title }
                    ContextMenuItem {
                        text: row.modelData.src === "t3" ? "Open in T3 Code" : row.modelData.src === "desktop" ? "Focus " + Kittymux.agentLabel(row.modelData.agent) : row.modelData.fold ? row.modelData.title : "Open"
                        glyph: "arrow-square-out"; shortcut: "↵"
                        onTriggered: ap.go(row.modelData)
                    }
                    // A kitty agent asking permission: answer it from here too.
                    ContextMenuItem { text: "Allow"; glyph: "check"; shortcut: "⌃↵"; visible: row.asking && answer.canAllow && !answer.risky; onTriggered: answer.keyAllow() }
                    ContextMenuItem { text: "Deny"; shortcut: "⌃⌫"; visible: row.asking; onTriggered: answer.keyDeny() }
                    ContextMenuItem { text: "Copy title"; glyph: "copy"; onTriggered: Clipboard.copyText(row.modelData.title || "") }
                    ContextMenuItem { text: "Done"; glyph: "check"; shortcut: "⌫"; visible: row.dismissable; onTriggered: ap.dismiss(row.modelData) }
                }
                opacity: swipe.fade
                transform: Translate { x: swipe.offset }
                SwipeAway { id: swipe; enabled: row.dismissable; span: row.width; onLeaving: ap.dismiss(row.modelData) }
                Accessible.role: Accessible.ListItem
                Accessible.name: [modelData.title, modelData.word || ap.word(modelData.state), modelData.project, modelData.reply, modelData.evidence].filter(Boolean).join(", ")
                readonly property string fleetDetail: modelData.fold ? "" : [modelData.title, modelData.model, modelData.warm, modelData.room, modelData.cost,
                    Ag.fleetHint(modelData), (modelData.item?.files?.names || []).join(", ")].filter(Boolean).join(" · ")
                Accessible.description: [fleetDetail, modelData.question].filter(Boolean).join(" · ")
                Tip { text: ap.hidden ? "" : row.fleetDetail; below: true; shown: !ap.hidden && rowHover.hovered && row.fleetDetail !== "" && !row.answer?.pointed && !buttonsHover.hovered }
                Accessible.selected: ap.sel === index
                ListRow {
                    id: lrow
                    y: row.headH + Theme.s2
                    width: parent.width
                    lead: AgentMark {
                        anchors.fill: parent
                        visible: !row.modelData.fold
                        agent: row.modelData.agent
                        name: row.modelData.who || Kittymux.agentLabel(row.modelData.agent)
                        model: row.modelData.modelId || ""
                        t3: row.modelData.src === "t3"
                    }
                    readonly property bool work: row.modelData.section === "Working"
                    title: [work && !ap.grouped && !row.modelData.fold ? row.modelData.project : "", row.modelData.title].filter(Boolean).join(" · ")
                    forceStacked: !work && Theme.textScale >= 1.5
                    minHeight: forceStacked ? 0 : Theme.sp(Theme.rowMin)
                    titleWeight: work ? Theme.wRegular : Theme.wSemibold
                    titleColor: work ? Theme.textSecondary : Theme.textPrimary
                    sub: work ? "" : [!ap.grouped ? row.modelData.project : "", row.modelData.word || (row.modelData.state !== "done" ? ap.word(row.modelData.state) : "")].filter(Boolean).join(" · ")
                    subColor: row.needs || row.modelData.state === "limited" ? ap.tone(row.modelData.state) : row.modelData.state === "error" ? Theme.redText : Theme.textSecondary
                    markSize: row.modelData.fold ? 0 : Theme.rowMark
                    trail: Icon {
                        visible: !!row.modelData.fold
                        name: row.modelData.open ? "caret-up" : "caret-down"
                        size: Theme.sp(Theme.tBody)
                        color: Theme.textSecondary
                    }
                    trailOpacity: row.modelData.fold ? 1 : 0
                    Label {
                        visible: row.needs && !answer && text !== ""
                        width: parent.width
                        wrapMode: Text.Wrap; maximumLineCount: 3; elide: Text.ElideRight
                        text: row.modelData.question || ""
                        size: Theme.tSub; color: Theme.textPrimary
                    }
                    Label {
                        visible: row.dismissable && text !== ""
                        width: parent.width
                        wrapMode: Text.Wrap; maximumLineCount: 3; elide: Text.ElideRight
                        text: row.modelData.reply || ""
                        size: Theme.tSub; color: Theme.textPrimary
                    }
                    Label {
                        visible: row.dismissable && text !== ""
                        width: parent.width
                        wrapMode: Text.Wrap; maximumLineCount: 2; elide: Text.ElideRight
                        text: row.modelData.evidence || ""
                        size: Theme.tFootnote
                        tabular: true
                        color: row.modelData.item?.testExit ? Theme.redText : Theme.textSecondary
                    }
                    Row {
                        id: buttons
                        visible: row.dismissable
                        spacing: Theme.s2
                        x: parent.width - width
                        Button {
                            text: "Open"; kind: "quiet"; size: Theme.tSub
                            onClicked: ap.go(row.modelData)
                        }
                        Button {
                            text: "Done"; size: Theme.tSub
                            onClicked: ap.dismiss(row.modelData)
                        }
                        HoverHandler { id: buttonsHover }
                    }
                    Later {
                        id: answerSlot
                        readonly property var st: row.ownShown ? row.ownAnswer : row.askRaw ? Kittymux.answers[row.askRaw.key] || null
                            : row.t3ReqId ? ap.t3Answers[row.t3ReqId] || null : null
                        width: parent.width
                        wanted: !!row.ownShown || row.kittyAsks || !!row.t3Req || (!!st && !!st.done)
                        visible: wanted && !!item && item.showing && (item.what !== "" || item.kept !== "" || !item.canAllow)
                        sourceComponent: AskAnswer {
                            readonly property alias pointed: answerHover.hovered
                            what: row.ownShown ? row.ownShown.what : row.hookAsk ? String(row.hookAsk.what || "") : row.kittyAsks ? String(row.modelData.raw.question || "")
                                : row.t3Req ? String(row.t3Req.prompt || "") : ""
                            exact: !!row.ownShown
                            held: !!row.ownShown && row.ownShown.hold
                            tool: row.ownShown ? row.ownShown.tool : row.hookAsk ? String(row.hookAsk.tool || "") : ""
                            kind: row.ownShown ? row.ownShown.kind : row.t3Req ? String(row.t3Req.kind || "") : ""
                            askId: row.ownShown ? row.ownShown.id : row.t3Req ? String(row.t3Req.id || "") : row.hookAsk ? String(row.hookAsk.id || row.hookAsk.until || "") : ""
                            canAllow: row.ownShown ? !row.ownShown.cut : !row.t3Req || (what.trim() !== "" && what.length < 2000)
                            answer: answerSlot.st
                            until: row.ownShown ? row.ownShown.until * 1000 : row.hookAsk && row.hookAsk.until ? row.hookAsk.until * 1000 : 0
                            now: ap.now
                            room: list.maxH - row.headH - lrow.line - answerSlot.y - Theme.s2 * 2 - Theme.s5
                            onAllow: row.answerWith("allow")
                            onDeny: row.answerWith("deny")
                            onOpen: ap.go(row.modelData)
                            HoverHandler { id: answerHover }
                        }
                    }
                }
                HoverHandler {
                    id: rowHover
                    cursorShape: Qt.PointingHandCursor
                    onHoveredChanged: {
                        if (hovered) { ap.keyboard = false; ap.choose(row.index); ap.hoverRow = row.plate; }
                        else if (ap.hoverRow === row.plate) ap.hoverRow = null;
                    }
                }
                TapHandler {
                    onTapped: point => {
                        if (buttons.visible && buttons.contains(buttons.mapFromItem(row, point.position))) return;
                        if (answerSlot.visible && answerSlot.contains(answerSlot.mapFromItem(row, point.position))) return;
                        ap.go(row.modelData);
                    }
                }
                Accessible.onPressAction: ap.go(row.modelData)
            }
        }
        ScrollFade { flickable: list }
        ScrollHint { flickable: list; inside: true }

        KeyHints {
            id: keyHints
            visible: Island.via === "key" && !ap.crowded && ap.phase === "content"
            hints: [["↑↓", "Choose"], ["↵", "Open"], ["G", "Group"], ["⌫", "Done"], ["?", "Keys"]]
        }
        Label {
            id: budgetNote
            visible: !ap.hidden && ap.overBudget
            width: parent.width
            wrapMode: Text.Wrap; maximumLineCount: 2; elide: Text.ElideRight
            text: ap.budgetLine + " · over"
            size: Theme.tFootnote; color: Theme.orange
            tabular: true
        }
        Button {
            id: health
            visible: !ap.hidden && Providers.troubleLine !== "" && !ap.crowded
            kind: "quiet"; icon: "warning-circle"; tone: Theme.orange
            height: Theme.sp(30); size: Theme.tFootnote
            text: Providers.troubleLine + " ›"
            onClicked: Island.open("usage", Island.screen, health.activeFocus ? "key" : "pointer")
            label: Providers.troubleLine + ". Open Usage"
        }
        Row {
            id: footRow
            readonly property bool usage: !ap.inStrip
            visible: usage && !ap.crowded && !ap.hidden
            width: parent.width
            Button {
                visible: footRow.usage
                width: parent.width
                text: "Usage"
                onClicked: Island.open("usage", Island.screen, "pointer")
            }
        }
    }
}
