// Every agent you run, grown out of the island (click an agent's mark on the
// notch): kittymux's panes and T3 Code's threads in one list, the one waiting
// on you first. Each row says who (the agent's mark), what (the tab or
// thread), where (the project), on what (the model and its effort) and how
// it's doing; one waiting on you carries its question. A row takes you there:
// that kitty pane, that T3 thread.
//
//   Agents                               1 needs you · 2 working
//   ✳ Fix notch alerts                                   3m
//     Needs you · kuwai · Opus 5.5 high
//     Allow edit to Notifs.qml?
//   ✳ Handoff sidebar rebuild plan                       1m
//     Working · kittymux · Opus 5.5 high
//   ◇ Monitor sharpness                                  12m
//     Done · T3 · Grok 4.7 high
//   [ Usage ]  [ Mark all read (2) ]      Usage only outside the strip, Mark only when unread
//
//   ↑ ↓ choose · ↵ go · ⌫ remove (finished, closed) · A all read · U usage · Esc back
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Widgets
import qs.config
import qs.components
import qs.components.ui as Ui
import qs.components.ui
import qs.services
import "../../services/t3.mjs" as T3
import "../../services/agents.mjs" as Ag
import "../../services/approvals.mjs" as Ap
import "../../services/keynav.mjs" as Nav

FocusScope {
    id: ap
    Accessible.role: Accessible.List
    Accessible.name: Island.titleOf("agents")
    Spoken { id: choice; live: ap.activeFocus; text: ap.rows[ap.sel] ? [String(ap.rows[ap.sel].title || ""), ap.rows[ap.sel].word || ap.word(ap.rows[ap.sel].state), (ap.sel + 1) + " of " + ap.rows.length].filter(Boolean).join(", ") : "No agents running" }
    focus: true
    implicitWidth: Theme.panelS
    implicitHeight: col.implicitHeight + (ap.inStrip ? Theme.s2 + Theme.s5 : Theme.s4 + Theme.s5)

    property int sel: 0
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
    function askModels() { if (modelArgs.length && !modelsProc.running) modelsProc.running = true; }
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
    Timer { interval: 30000; repeat: true; running: ap.visible; onTriggered: ap.askModels() }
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
    readonly property string headerMeta: [needN ? needN + " need" + (needN === 1 ? "s" : "") + " you" : "", workN ? workN + " working" : ""].filter(x => x).join(" · ")
    readonly property color headerMetaTone: needN ? Theme.orange : Theme.textTertiary
    function markAllRead() { Kittymux.ackAll(); }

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
    function esc(t) { return String(t || "").replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;"); }
    function on(model, effort) { const n = modelName(model); return n ? n + (effort ? " " + effort : "") : ""; }
    function ago(ms) {
        if (!ms) return "";
        const m = Math.max(0, Math.round((ap.now - ms) / 60000));
        return m < 1 ? "now" : m < 60 ? m + "m" : m < 1440 ? Math.floor(m / 60) + "h" : Math.floor(m / 1440) + "d";
    }
    function t3Agent(p) { return Agents.t3Agent(p); }

    // ── One list: kittymux panes, then T3 threads, by how much they need you ─
    readonly property var sections: [...new Set(rows.map(r => r.section))]
    readonly property string phase: rows.length > 0 ? "content"
        : (Kittymux.available && !Kittymux.loaded) || (T3Code.alive && T3Code.lastGoodAt === 0) ? "loading" : "empty"
    readonly property var rows: {
        const out = [];
        for (const x of Agents.sessions) {
            const r = x.pane && x.pane.raw ? x.pane.raw : null, i = x.t3, d = x.hook;
            const ev = x.event ? Kittymux.eventById(x.event) : null;
            const m = r ? ap.models[r.agent + ":" + r.where] || {} : {};
            const location = Ag.locationOf(x, Limits.windows, Limits.now);
            const back = x.state === "limited" ? Ag.until(x.reset, ap.now) : "";
            out.push({
                section: x.section,
                word: x.stateKey === "blocked" ? (i && i.held ? "Waiting on background work" : x.src === "t3" ? "Waiting on another thread" : "Waiting")
                    : x.state === "limited" && i?.workspaceCredits ? "Out of credits"
                    : back ? "Retry in " + back
                    : ({ approval: "Approval", question: "Question", request: "Request", woke: "Woke", goal: "Goal" })[x.stateKey] || "",
                stateKey: x.stateKey || x.state,
                key: x.key, src: x.src, agent: x.agent, who: i ? Providers.name(i.provider) : "", title: x.title || (x.src === "t3" ? "Untitled thread" : Kittymux.agentLabel(x.agent)),
                where: location.place, location,
                model: m.model ? ap.on(m.model, m.effort)
                    : i ? (Providers.modelName(i.provider, i.model) ? Providers.modelName(i.provider, i.model) + (i.effort ? " " + i.effort : "") : ap.on(i.model, i.effort))
                    : d ? ap.on(d.model, "") : "",
                modelId: m.model || (i && i.model) || (d && d.model) || "",
                state: x.state, status: r ? r.status : "", ctx: m.context || (i && i.ctx) || 0, win: m.window || (i && i.win) || 0,
                warm: i && (x.state === "done" || x.state === "idle") ? Ag.warm(i.cacheUntil, ap.now) : "",
                cost: i ? ap.costOf(i.thread) : "",
                room: i && !i.workspaceCredits && x.state === "limited" ? Providers.roomFor(i.provider) : "", reply: m.reply || "", steps: m.steps || [],
                question: x.question || (ev && ev.severity === "needs-you" ? Notifs.readable(ev.body || "") : ""),
                request: i ? i.request || null : null, own: AgentAnswers.askFor(x),
                answerable: x.state === "needs" && (AgentAnswers.askFor(x) ? true : r ? Kittymux.canAnswer(r) : !!(i && i.request)),
                t: x.t, event: x.event, action: x.action, thread: x.thread, item: i,
                windowClass: x.windowClass, ancestors: d?.ancestors || [], desktopId: x.desktopId, raw: r || d, sources: x.sources
            });
        }
        // Closed conversations to reopen (kittymux asks before resuming one),
        // last: what the center's Agents tab had that this list didn't.
        for (const r of Kittymux.recent) {
            out.push({
                section: "Recent",
                stateKey: "",
                key: "r" + r.hideKey, src: "recent", agent: r.agent, title: r.title,
                where: r.project || String(r.where || "").replace(/^.*\//, ""),
                model: "", state: "recent", status: r.status || "", question: "", t: 0, action: r.action, hideKey: r.hideKey, raw: r
            });
        }
        const rank = { needs: 0, error: 1, limited: 2, working: 3, done: 4, idle: 5, recent: 6 };
        const secOrder = { "T3 Code": 0, "Terminal": 1, "Desktop": 2, "Recent": 3 };
        const secUrgent = {}, secAsks = {};
        for (const row of out) {
            if (row.answerable) secAsks[row.section] = true;
            const r = rank[row.state] ?? 9;
            if (secUrgent[row.section] === undefined || r < secUrgent[row.section]) secUrgent[row.section] = r;
        }
        return out.sort((a, b) => {
            if (a.section !== b.section) {
                if (a.section === "Recent") return 1;
                if (b.section === "Recent") return -1;
                const ua = secAsks[a.section] ? 0 : secUrgent[a.section] <= 1 ? 1 : 2;
                const ub = secAsks[b.section] ? 0 : secUrgent[b.section] <= 1 ? 1 : 2;
                if (ua !== ub) return ua - ub;
                return (secOrder[a.section] ?? 9) - (secOrder[b.section] ?? 9);
            }
            return (rank[a.state] - rank[b.state]) || (!!b.answerable - !!a.answerable) || (a.state === "needs" ? (a.t || Infinity) - (b.t || Infinity) : b.t - a.t);
        });
    }
    onRowsChanged: {
        sel = Math.min(sel, Math.max(0, rows.length - 1));
        if (list.followTop) Qt.callLater(() => list.positionViewAtBeginning());
    }
    readonly property int askN: rows.filter(r => r.answerable).length
    property int askedN: 0
    onAskNChanged: {
        if (askN > askedN && askedN === 0) { list.followTop = true; Qt.callLater(() => list.positionViewAtBeginning()); }
        askedN = askN;
    }
    readonly property bool crowded: askN > 0 && Theme.textScale >= 1.5
    readonly property int unreadN: (Kittymux.attention || []).length
    readonly property int needN: Agents.tally.needs
    readonly property int workN: Agents.tally.working

    // What can be put away from here: a finished T3 thread, a finished kitty
    // agent's unread event, a kitty agent's limit or error (until its state
    // changes), a closed conversation. Working and waiting ones can't:
    // they're live, and swiping one away would hide something still on.
    function canDismiss(r) {
        return !!r && ((r.src === "t3" && (r.state === "done" || r.state === "error")) || r.src === "recent"
            || (r.src === "desktop" && (r.state === "done" || r.state === "error" || r.state === "limited"))
            || (r.src === "kitty" && (r.state === "limited" || r.state === "error")));
    }
    function dismiss(r) {
        if (!canDismiss(r)) return;
        if (r.src === "t3") T3Code.dismiss(r.item);
        else if (r.src === "desktop") Agents.dismissDesktop(r.desktopId);
        else if (r.src === "recent") Kittymux.hideRecent(r.raw);
        else {
            if (r.event) Kittymux.ack(r.event);
            if (r.state === "limited" || r.state === "error") Kittymux.quiet(r.raw);
        }
    }
    function go(r) {
        if (!r) return;
        Island.close();
        if (r.src === "t3") T3Code.openThread(r.thread);
        else if (r.src === "desktop") Agents.focusDesktop(r);
        else if (r.event) Kittymux.jumpEvent(r.event);
        else Kittymux.act(r.action);
    }
    function fill(r) {
        if (!r || !r.ctx) return "";
        if (r.win > 0) {
            const p = r.ctx / r.win;
            return p >= 0.7 ? "<font color='" + (p >= 0.9 ? Theme.orange : Theme.textSecondary) + "'>Context " + Math.round(p * 100) + "%</font>" : "";
        }
        return r.ctx >= 140000 ? "Context " + Math.round(r.ctx / 1000) + "K" : "";
    }
    function word(s) {
        return ({ needs: "Needs you", working: "Working", error: "Error", limited: "Hit a limit", done: "Done", idle: "Idle", recent: "Closed · reopen" })[s] || "";
    }
    function tone(s) {
        return s === "needs" ? Theme.orange : s === "limited" ? Theme.activityWarning : s === "error" ? Theme.red : s === "done" ? Theme.green : s === "working" ? Theme.cyan : Theme.textTertiary;
    }
    function pillText(r) {
        const age = ago(r.t);
        if (r.state === "done") return "Done" + (age && age !== "now" ? " " + age : "");
        if (r.state === "working") return "Working";
        if (r.state === "idle") return age || "Idle";
        return r.word || word(r.state);
    }

    function letGoHold() { for (let i = 0; i < rows.length; i++) { const it = list.itemAtIndex(i); it?.answerBox?.holdEnd(); } }
    onActiveFocusChanged: if (!activeFocus) letGoHold()
    onSelChanged: letGoHold()
    function askKey(e, release) {
        const ctrl = !!(e.modifiers & Qt.ControlModifier);
        const enter = e.key === Qt.Key_Return || e.key === Qt.Key_Enter;
        const back = e.key === Qt.Key_Backspace || e.key === Qt.Key_Delete;
        if (release && !e.isAutoRepeat && (enter || e.key === Qt.Key_Control)) letGoHold();
        if (!ctrl || !(enter || back)) return false;
        const it = list.itemAtIndex(sel);
        if (!it?.answerBox?.visible) return false;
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
        onMoved: i => ap.sel = i
        onActivated: i => ap.go(ap.rows[i])
    }
    readonly property var keyMap: ({ home: list, more: [{ k: ["↑", "↓"], t: "Choose" }, { k: ["↵"], t: "Go to it" }, { k: ["⌫"], t: "Mark read, or forget" },
        { k: ["Ctrl", "Shift", "⌫"], t: "Mark all read" }, { k: ["Ctrl", "↵"], t: "Allow what it asks" }, { k: ["Ctrl", "⌫"], t: "Deny it" }] })
    Keys.onReleased: e => { if (askKey(e, true)) e.accepted = true; }
    Keys.onPressed: e => {
        Island.noteKey();
        if ((e.key === Qt.Key_Backspace || e.key === Qt.Key_Delete) && (e.modifiers & Qt.ControlModifier) && (e.modifiers & Qt.ShiftModifier)) { ap.markAllRead(); e.accepted = true; return; }
        if (askKey(e, false)) { e.accepted = true; return; }
        if (!onList()) return;
        // Menu / Shift+F10: the chosen row's menu (what a right-click shows).
        if (e.key === Qt.Key_Menu || (e.key === Qt.Key_F10 && (e.modifiers & Qt.ShiftModifier))) {
            const it = list.itemAtIndex(sel);
            if (it) { list.positionViewAtIndex(sel, ListView.Contain); it.menu.popup(); }
            e.accepted = true;
            return;
        }
        if (rowKeys.handle(e)) keyboard = true;
        else if ((e.key === Qt.Key_Delete || e.key === Qt.Key_Backspace) && rows[sel]) {
            if (canDismiss(rows[sel])) dismiss(rows[sel]);
            else if (rows[sel].event) Kittymux.ack(rows[sel].event);     // a waiting one: marked read, still listed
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
        spacing: 10

        // ── The live activity line: what it is, then how they're doing ──
        Item {
            id: head
            visible: !ap.inStrip
            width: parent.width
            height: Theme.sp(24)
            Label {
                anchors { left: parent.left; verticalCenter: parent.verticalCenter }
                text: "Agents"
                size: Theme.tTitle3; weight: Theme.wSemibold
            }
            Label {
                anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                text: [ap.needN ? ap.needN + " need" + (ap.needN === 1 ? "s" : "") + " you" : "", ap.workN ? ap.workN + " working" : ""].filter(x => x).join(" · ")
                size: Theme.tFootnote; weight: Theme.wMedium
                color: ap.needN ? Theme.orange : Theme.textTertiary
                tabular: true
            }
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
            title: "No agents running"
            body: !Kittymux.available && !T3Code.alive ? "Neither kittymux nor T3 Code is running."
                : "Search for “claude” or “codex” to start one here."
            actionLabel: Kittymux.available || T3Code.alive ? "Search" : ""
            onActionTriggered: Island.open("launcher", Island.screen, "pointer")
        }

        ListView {
            id: list
            visible: ap.phase === "content"
            focus: true
            activeFocusOnTab: true
            keyNavigationEnabled: false
            function keyPlace() { return itemAtIndex(ap.sel); }
            onActiveFocusChanged: ap.keyboard = activeFocus && !FocusVia.pointerish() && (ap.keyboard || Island.via === "key")
            function keyArrived() { ap.keyboard = true; }
            Accessible.role: Accessible.List
            Accessible.name: "Agents"
            opacity: visible ? 1 : 0
            Behavior on opacity { enabled: !Theme.reduceMotion; NumberAnimation { duration: Theme.enterMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
            width: parent.width
            readonly property real others: (head.visible ? head.height + col.spacing : 0) + (footRow.visible ? footRow.height + col.spacing : 0)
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
            // One move (choreograph): a swiped row's spring carries it out while
            // the rows below rise into its place, together, not one after the other.
            remove: Transition { PauseAnimation { duration: Theme.reduceMotion ? 0 : Theme.swipeOutMs } }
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
                readonly property bool firstOfGroup: index === 0 || (ap.rows[index - 1] || {}).section !== modelData.section
                readonly property real headH: firstOfGroup && ap.sections.length > 1 ? Theme.sp(30) : 0
                readonly property alias plate: plate
                width: list.width
                height: headH + lrow.implicitHeight + Theme.s2 * 2
                Row {
                    visible: row.headH > 0
                    x: Theme.s1
                    y: row.headH - height - 8
                    spacing: 6
                    Image {
                        visible: row.modelData.section === "T3 Code" && status === Image.Ready
                        anchors.verticalCenter: parent.verticalCenter
                        width: 14; height: 14
                        sourceSize: Qt.size(28, 28)
                        source: row.modelData.section === "T3 Code" && row.headH > 0 ? NotifAdapters.entryIcon("t3code") : ""
                        asynchronous: true; smooth: true; mipmap: true
                    }
                    Icon {
                        visible: row.modelData.section === "Terminal" || row.modelData.section === "Desktop"
                        anchors.verticalCenter: parent.verticalCenter
                        color: Theme.textTertiary
                        name: row.modelData.section === "Desktop" ? "monitor" : "terminal"
                        size: Theme.tSub
                    }
                    Label {
                        anchors.verticalCenter: parent.verticalCenter
                        text: row.modelData.section
                        size: Theme.tFootnote; weight: Theme.wSemibold
                        color: Theme.textSecondary
                    }
                    Label {
                        anchors.verticalCenter: parent.verticalCenter
                        text: String(ap.rows.filter(r => r.section === row.modelData.section).length)
                        size: Theme.tFootnote; weight: Theme.wMedium; rounded: true
                        color: Theme.textTertiary
                        tabular: true
                    }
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
                // Swipe away sideways (or ×, or ⌫ on the selected row): it slides
                // out, then goes; the rest close the gap.
                readonly property bool dismissable: ap.canDismiss(modelData)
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
                        text: row.modelData.src === "t3" ? "Open in T3 Code" : row.modelData.src === "desktop" ? "Focus " + Kittymux.agentLabel(row.modelData.agent) : row.modelData.src === "recent" ? "Reopen" : "Go to it"
                        glyph: "arrow-square-out"; shortcut: "↵"
                        onTriggered: ap.go(row.modelData)
                    }
                    // A kitty agent asking permission: answer it from here too.
                    ContextMenuItem { text: "Allow"; glyph: "check"; shortcut: "⌃↵"; visible: row.asking && answer.canAllow && !answer.risky; onTriggered: answer.keyAllow() }
                    ContextMenuItem { text: "Deny"; shortcut: "⌃⌫"; visible: row.asking; onTriggered: answer.keyDeny() }
                    ContextMenuItem { text: "Copy title"; glyph: "copy"; onTriggered: Clipboard.copyText(row.modelData.title || "") }
                    ContextMenuSeparator {}
                    ContextMenuItem { text: "Mark read"; visible: !!row.modelData.event && !row.dismissable; onTriggered: Kittymux.ack(row.modelData.event) }
                    ContextMenuItem { text: row.modelData.src === "recent" ? "Forget" : "Remove from here"; glyph: "x"; shortcut: "⌫"; visible: row.dismissable; onTriggered: swipe.away(1) }
                    ContextMenuItem { text: "Mark all read"; shortcut: "Ctrl+Shift+⌫"; visible: (Kittymux.attention || []).length > 1; onTriggered: ap.markAllRead() }
                }
                opacity: swipe.fade
                transform: Translate { x: swipe.offset }
                SwipeAway { id: swipe; enabled: row.dismissable; span: row.width; onLeaving: ap.dismiss(row.modelData) }
                Accessible.role: Accessible.ListItem
                Accessible.name: modelData.title + ", " + (modelData.word || ap.word(modelData.state)) + (modelData.where ? ", " + modelData.where : "") + (modelData.model ? ", " + modelData.model : "") + (modelData.win && modelData.ctx / modelData.win >= 0.7 ? ", context " + Math.round(modelData.ctx / modelData.win * 100) + " percent full" : "")
                readonly property string creditHint: {
                    if (!modelData.item?.workspaceCredits) return "";
                    const wait = Ag.until(Date.parse(modelData.item.retryAt || ""), ap.now);
                    return "Check workspace billing" + (wait ? " · T3 retry estimate " + wait : "");
                }
                readonly property string fleetDetail: [creditHint, Ag.fleetHint(modelData)].filter(Boolean).join(" · ")
                Accessible.description: [fleetDetail, modelData.question].filter(Boolean).join(" · ")
                Tip { text: row.fleetDetail; below: true; shown: rowHover.hovered && row.fleetDetail !== "" }
                Accessible.selected: ap.sel === index
                // The keyboard's ring is the list's FluidHighlight (ring: keyboard).

                // The shared row (components/ListRow): who (the agent's mark, its
                // state on the corner; the words say it too), the title, the state
                // in its colour then where and on what, its age at the right edge,
                // and what it asks under it.
                ListRow {
                    id: lrow
                    y: row.headH + Theme.s2
                    width: parent.width
                    lead: AgentMark {
                        anchors.fill: parent
                        agent: row.modelData.agent
                        name: row.modelData.who || Kittymux.agentLabel(row.modelData.agent)
                        model: row.modelData.modelId || ""
                        t3: row.modelData.src === "t3"
                    }
                    title: row.modelData.title
                    minHeight: forceStacked ? 0 : Theme.sp(Theme.rowMin)
                    trail: Column {
                        opacity: row.dismissable && rowHover.hovered ? 0 : 1
                        Ui.Chip { text: ap.pillText(row.modelData); tone: ap.tone(row.modelData.state) }
                    }
                    trailOpacity: forceStacked ? 0 : 1
                    subFormat: Text.StyledText
                    readonly property string details: [row.modelData.who || Kittymux.agentLabel(row.modelData.agent), row.modelData.where, row.modelData.model]
                        .filter(x => x).map(x => ap.esc(x)).join(" · ")
                        + (ap.fill(row.modelData) ? " · " + ap.fill(row.modelData) : "")
                        + (row.modelData.warm ? " · " + row.modelData.warm : "")
                        + (row.modelData.cost ? " · " + row.modelData.cost : "")
                        + (row.modelData.room ? " · " + ap.esc(row.modelData.room) + " has room" : "")
                    sub: forceStacked ? "" : details
                    subColor: Theme.textSecondary
                    Label {
                        visible: lrow.forceStacked
                        width: parent.width
                        color: Theme.textSecondary
                        textFormat: Text.StyledText
                        text: "<font color='" + ap.tone(row.modelData.state) + "'>" + ap.esc(ap.pillText(row.modelData)) + "</font> · " + lrow.details
                        wrapMode: Text.Wrap
                        maximumLineCount: 3
                        elide: Text.ElideRight
                        size: Theme.tFootnote
                    }
                    Label {
                        visible: row.needs && !answer && text !== ""
                        width: parent.width
                        wrapMode: Text.Wrap
                        maximumLineCount: 3
                        elide: Text.ElideRight
                        text: row.modelData.question
                        size: Theme.tSub; lineHeight: 1.3; color: Theme.textPrimary
                    }
                    Column {
                        visible: row.modelData.state === "working" && (row.modelData.steps || []).length > 0
                        width: parent.width
                        spacing: 2
                        Repeater {
                            model: row.modelData.steps || []
                            Row {
                                id: stepRow
                                required property string modelData
                                required property int index
                                readonly property bool newest: index === (row.modelData.steps || []).length - 1
                                spacing: 6
                                Icon {
                                    anchors.verticalCenter: parent.verticalCenter
                                    color: stepRow.newest ? ap.tone("working") : Theme.textTertiary
                                    name: stepRow.newest ? "caret-right" : "check"
                                    size: Theme.tFootnote
                                }
                                Label {
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: lrow.width - Theme.rowInset * 2 - Theme.rowMark - Theme.rowGap - 20
                                    elide: Text.ElideRight
                                    text: stepRow.modelData
                                    size: Theme.tSub
                                    color: stepRow.newest ? Theme.textSecondary : Theme.textTertiary
                                }
                            }
                        }
                    }
                    Label {
                        visible: row.modelData.state === "done" && !!row.modelData.reply
                        width: parent.width
                        wrapMode: Text.Wrap; maximumLineCount: 2; elide: Text.ElideRight
                        text: row.modelData.reply ? T3.excerpt(row.modelData.reply) : ""
                        size: Theme.tSub; lineHeight: 1.3; color: Theme.textTertiary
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
                        if (hovered) { ap.keyboard = false; ap.sel = row.index; ap.hoverRow = row.plate; }
                        else if (ap.hoverRow === row.plate) ap.hoverRow = null;
                    }
                }
                TapHandler { onTapped: if (!xHover.hovered && !row.answer?.pointed) ap.go(row.modelData) }
                Accessible.onPressAction: ap.go(row.modelData)
                Rectangle {
                    visible: row.dismissable
                    opacity: rowHover.hovered ? 1 : 0
                    Behavior on opacity { NumberAnimation { duration: Theme.hoverMs } }
                    anchors { right: parent.right; rightMargin: 8; top: plate.top; topMargin: 8 }
                    width: Theme.sp(22); height: width; radius: Theme.r1
                    color: xHover.hovered ? Theme.pillHover : Theme.pill
                    border.width: 1
                    border.color: xHover.hovered ? Theme.edge(2) : Theme.edge(1)
                    Behavior on color { ColorAnimation { duration: Theme.hoverMs } }
                    Behavior on border.color { ColorAnimation { duration: Theme.hoverMs } }
                    Icon { anchors.centerIn: parent; color: Theme.textSecondary; name: "x"; size: Theme.tSub }
                    HoverHandler { id: xHover; margin: 8 }
                    TapHandler { margin: 8; gesturePolicy: TapHandler.ReleaseWithinBounds; onTapped: swipe.away(1) }
                    Accessible.role: Accessible.Button
                    Accessible.name: "Remove " + row.modelData.title
                    Accessible.onPressAction: swipe.away(1)
                }
            }
        }
        ScrollFade { flickable: list }
        ScrollHint { flickable: list; inside: true }

        // Opened from the keyboard: the keys, quietly (the pointer has the buttons).
        KeyHints {
            id: keyHints
            visible: Island.via === "key"
            hints: !ap.rows.length ? [["esc", "Back"]] : ap.needN ? [["↑↓", "Choose"], ["↵", "Go"], ["⌃↵", "Allow"], ["⌃⌫", "Deny"], ["esc", "Leave it"]]
                : [["↑↓", "Choose"], ["↵", "Go"], ["⌫", "Mark read / forget"]].concat(ap.unreadN ? [["⌃⇧⌫", "All read"]] : [], [["?", "Keys"], ["esc", "Back"]])
        }
        // The way on: how much they've got left, or the full list with recent ones to resume.
        Label {
            id: budgetNote
            visible: ap.overBudget
            width: parent.width
            wrapMode: Text.Wrap; maximumLineCount: 2; elide: Text.ElideRight
            text: ap.budgetLine + " · over"
            size: Theme.tFootnote; color: Theme.orange
            tabular: true
        }
        Button {
            id: health
            visible: Providers.troubleLine !== "" && !ap.crowded
            kind: "quiet"; icon: "warning-circle"; tone: Theme.orange
            height: Theme.sp(30); size: Theme.tFootnote
            text: Providers.troubleLine + " ›"
            onClicked: Island.open("usage", Island.screen, health.activeFocus ? "key" : "pointer")
            label: Providers.troubleLine + ". Open Usage"
        }
        Row {
            id: footRow
            readonly property bool usage: !ap.inStrip
            readonly property bool unread: ap.phase === "content" && ap.unreadN > 0
            visible: (usage || unread) && !ap.crowded
            width: parent.width
            spacing: Theme.s2
            Button {
                visible: footRow.usage
                width: footRow.unread ? (parent.width - parent.spacing) / 2 : parent.width
                text: "Usage"
                onClicked: Island.open("usage", Island.screen, "pointer")
            }
            Button {
                id: markAll
                visible: footRow.unread
                width: footRow.usage ? (parent.width - parent.spacing) / 2 : parent.width
                text: "Mark all read (" + ap.unreadN + ")"
                onClicked: ap.markAllRead()
            }
        }
    }
}
