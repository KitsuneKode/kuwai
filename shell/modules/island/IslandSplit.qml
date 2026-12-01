// The split island (Apple's Dynamic Island: a second live activity leaves
// the island for a bubble of its own). At rest the notch keeps the time and
// the one thing live; everything else that's going on sits beside it in
// small floating capsules, shared out evenly left and right so the notch
// stays the centre:
//
//        ( ▣ ) ( ✳◐ Approval )   [   21:08 ·  live   ]   ( ⟲ 3 )
//
// What gets a capsule: music, stepped aside while dictation, a recording, a
// timer or an update has the island (always on the left: it's yours); the
// agents at work, kitty panes and T3 threads in one; system news (updates waiting, a
// warning, a used-up limit). Each new one goes to the side with fewer, and
// keeps its side while it's out (nothing jumps across); the nearer the
// notch, the more it matters.
//
// A capsule buds from under the island's edge on its own spring (carried by
// the edge, and by the capsules inside it, as they resize), and folds back
// under when the island grows: the grown island holds everything again.
// A capsule whose work blinks out for a moment (T3 between two runs of a
// thread) waits a few seconds before it goes. Settings → Bar & Island →
// Separate pills.
import QtQuick
import QtQuick.Effects
import Quickshell.Widgets
import qs.config
import qs.components
import qs.components.ui
import qs.services
import Quickshell.Hyprland
import "islandGestures.mjs" as IslandGestures
import "islandCarousel.mjs" as IslandCarousel
import "../../services/approvals.mjs" as Ap

Item {
    id: split
    required property var bar
    // The island's body edges (window x), its top and height, and whether
    // it's at rest (not grown, hidden or tucked).
    property real leftEdge: 0
    property real rightEdge: 0
    property real topY: 0
    property real h: 34
    property bool atRest: true
    property string activity: ""

    readonly property bool on: Settings.islandSplit
    readonly property var player: bar.player
    FontMetrics { id: pillMetrics; font.family: Theme.fontText; font.pixelSize: Theme.tBody * Theme.textScale }
    readonly property real ph: Math.max(h - 6, pillMetrics.height + Theme.s2)
    readonly property real minimumTarget: Theme.s5 + Theme.s4
    readonly property real gap: Theme.s2                    // island to capsule, capsule to capsule (Apple's ~8 pt)

    // ── What's out ──
    readonly property string musicKey: (player ? (player.trackTitle || player.identity || "") : "") + ":" + (Media.playing ? "1" : "0")
    property string musicHiddenKey: ""
    onPlayerChanged: if (player) musicHiddenKey = ""
    readonly property bool musicMasked: musicHiddenKey !== "" && musicKey === musicHiddenKey
    readonly property bool musicLive: !!player && Settings.restMedia && !musicMasked && Island.rehearseHiddenMarks.indexOf("music") < 0 && (Media.playing || !bar.mediaPauseStale)
        && (bar.mediaDetached || ["vox", "meet", "rec", "timer", "update", "shazam"].indexOf(activity) >= 0)
    // ── What state each is in: the light and the glyph say which ──
    //   waiting on you  orange  edge + halo, steady   (the agent's own ring)
    //   error           red     edge + halo, steady   ⚠
    //   hit a limit     amber   edge only (nothing to do)  ⏳ and when it resets
    //   finished, not yet seen  green  edge (a halo flashes once as each arrives)  ✓ and how many
    //   working         none    (its marks turn)
    // "Not yet seen" is each tool's own: kittymux's unread `done` events
    // (read once you visit that pane), T3's threads finished since you last
    // opened them. Nothing here keeps a second copy that could drift.
    readonly property var agentRows: Kittymux.running
    readonly property var agentsLim: agentRows.filter(r => r.state === "limited")
    readonly property string limReset: {
        const m = agentsLim.map(r => (String(r.status || "").match(/resets in (.+)$/) || [])[1]).filter(x => x);
        return m.length ? m[0] : "";
    }
    // More than one account in use (kittymux's `account`: "" for the default
    // config, else its label, e.g. "personal"): the limit says whose it is,
    // since the other account can carry on. One account says nothing extra.
    function accountOf(r) { return String(r.account || ""); }
    readonly property bool manyAccounts: new Set(agentRows.map(r => accountOf(r))).size > 1
    function accountName(r) { return accountOf(r) || "main"; }
    // Whose limit: the capsule's logos are the agents at work, not the one
    // that's out, so with more than one kind of agent out the ⏳ names it
    // ("Claude · 41m"). Without it, a working agy's logo beside Claude's
    // limit read as "agy hit a limit". Two accounts add which one.
    readonly property bool manyKinds: new Set(agentRows.map(r => r.agent)).size > 1
    readonly property string limWho: !agentsLim.length ? ""
        : (manyKinds ? Kittymux.agentLabel(agentsLim[0].agent) : "") + (manyKinds && manyAccounts ? " " : "") + (manyAccounts ? accountName(agentsLim[0]) : "")
    readonly property string limTip: agentsLim.map(r => Kittymux.agentLabel(r.agent) + (manyAccounts ? " (" + accountName(r) + ")" : "") + " " + (r.status || "hit a limit")).join(" · ")
        + (manyAccounts ? "\n" + [...new Set(agentRows.filter(r => r.state !== "limited").map(r => accountName(r)))].map(a => a + " can carry on").join(" · ") : "")
    // Finished and not yet seen (kittymux's unread `done` events, newest first).
    readonly property var agentsDone: Kittymux.attention.filter(e => e.kind === "done")
    property int agentsDoneWas: -1
    onAgentsDoneChanged: {
        if (agentsDoneWas >= 0 && agentsDone.length > agentsDoneWas) agentsPill.celebrate();
        agentsDoneWas = agentsDone.length;
    }
    function goDone() {
        const e = agentsDone[0];
        if (e) Kittymux.jumpEvent(e.id);
    }
    property int t3Finished: T3Code.finished
    property int t3FinishedWas: -1
    onT3FinishedChanged: {
        if (t3FinishedWas >= 0 && T3Code.finished > t3FinishedWas) agentsPill.celebrate();
        t3FinishedWas = T3Code.finished;
    }

    readonly property var agentsHead: Agents.head
    readonly property var askList: Agents.stack("needs")
    property var lastAskList: []
    onAskListChanged: {
        if (askList.length) {
            const grew = askList.length > lastAskList.length;
            lastAskList = askList;
            if (grew) {
                agentsHiddenKey = "";
                agentsPill.celebrate();
            }
        } else {
            askIndex = 0;
        }
    }
    readonly property var shownAskList: askList.length ? askList : lastAskList
    property int askIndex: 0
    readonly property int askIdx: IslandCarousel.clampIndex(askIndex, shownAskList.length)
    readonly property var askActive: shownAskList.length ? shownAskList[askIdx] : null
    function stepAsk(delta) {
        if (shownAskList.length <= 1) return false;
        const dir = delta >= 0 ? 1 : -1;
        askIndex = IslandCarousel.stepIndex(askIndex, dir, shownAskList.length);
        if (!Theme.reduceMotion) {
            askSlideX.snap(dir * Theme.s3);
            askSlideX.velocity = -dir * 120;
            askSlideX.target = 0;
        }
        return true;
    }
    readonly property var agentsSummaryNow: IslandCarousel.agentStackSummary(Agents.sessions, agentsHead.done)
    property var lastAgentsSummary: ({ avatars: [], total: 0, status: "", needs: 0, error: 0, working: 0, done: 0, items: [] })
    onAgentsSummaryNowChanged: if (agentsSummaryNow.total > 0) lastAgentsSummary = agentsSummaryNow
    readonly property var agentsSummary: agentsSummaryNow.total > 0 ? agentsSummaryNow : lastAgentsSummary
    readonly property string agentsStatus: agentsSummary.status
    readonly property color agentsDotColor: agentsStatus === "needs" ? Theme.orange
        : agentsStatus === "error" ? Theme.red
        : agentsStatus === "working" ? Theme.accent
        : agentsStatus === "done" ? Theme.green
        : Theme.textSecondary
    readonly property bool agentsReminding: agentsStatus === "needs" && Island.rehearseReminder
    readonly property bool agentsPresent: agentsSummaryNow.total > 0
    onAgentsPresentChanged: if (!agentsPresent) agentsHiddenKey = ""
    readonly property string agentsKey: agentsSummaryNow.status + ":" + agentsSummaryNow.total + ":" + agentsSummaryNow.items.map(x => x.key + ":" + x.state).join(",")
    property string agentsHiddenKey: ""
    readonly property bool agentsMasked: (agentsHiddenKey !== "" && agentsKey === agentsHiddenKey)
        || Island.rehearseHiddenMarks.indexOf("agents") >= 0
        || Island.rehearseHiddenMarks.indexOf("ask") >= 0
    readonly property bool agentsLive: agentsPresent && !agentsMasked
    Timer {
        id: askReminderTimer
        interval: 90000
        repeat: true
        running: split.agentsLive && split.agentsStatus === "needs" && !Saver.showing && !Saver.locked && !Saver.screensOff
        onTriggered: {
            if (!split.agentsLive || split.agentsStatus !== "needs") return;
            agentsPill.celebrate();
        }
    }
    readonly property bool sysPresent: sysMarks.any
    onSysPresentChanged: if (!sysPresent) sysHidden = ""
    readonly property string sysKey: sysPill.stateKey + ":" + Updates.setKey + ":" + Alerts.active.map(a => a.id).join()
    property string sysHidden: ""
    readonly property bool sysMasked: (sysHidden !== "" && sysKey === sysHidden) || Island.rehearseHiddenMarks.indexOf("sys") >= 0
    readonly property bool sysLive: sysPresent && !sysMasked
    readonly property var limitsPartition: Limits.partitionWith(Agents.extraLimited)
    readonly property var limitsNow: Settings.limitAlerts ? Limits.summarize(limitsPartition) : Limits.summarize(null)
    readonly property var limitList: Settings.limitAlerts ? Limits.carouselWith(Agents.extraLimited) : []
    property var lastLimitList: []
    onLimitListChanged: {
        if (limitList.length) lastLimitList = limitList;
        else {
            limitsHidden = "";
            limitIndex = 0;
        }
    }
    readonly property var shownLimitList: limitList.length ? limitList : lastLimitList
    property int limitIndex: 0
    readonly property int limitIdx: IslandCarousel.clampIndex(limitIndex, shownLimitList.length)
    readonly property var limitActive: shownLimitList.length ? shownLimitList[limitIdx] : null
    function stepLimit(delta) {
        if (shownLimitList.length <= 1) return false;
        const dir = delta >= 0 ? 1 : -1;
        limitIndex = IslandCarousel.stepIndex(limitIndex, dir, shownLimitList.length);
        if (!Theme.reduceMotion) {
            limitSlideX.snap(dir * Theme.s3);
            limitSlideX.velocity = -dir * 120;
            limitSlideX.target = 0;
        }
        return true;
    }
    readonly property string limitsKey: limitList.map(p => p.key + ":" + p.tone).join(",")
    property string limitsHidden: ""
    readonly property bool limitsMasked: (limitsHidden !== "" && limitsKey === limitsHidden) || Island.rehearseHiddenMarks.indexOf("limits") >= 0
    readonly property bool limitsLive: limitList.length > 0 && !limitsMasked
    readonly property int hiddenCount: (limitsMasked && limitList.length > 0 ? 1 : 0)
        + (sysMasked && sysMarks.any ? 1 : 0)
        + (agentsMasked && agentsPresent ? 1 : 0)
        + (musicMasked && !!player ? 1 : 0)
        + (caffeineHidden && Caffeine.on ? 1 : 0)
    property bool caffeineHidden: !Caffeine.news
    Connections { target: Caffeine; function onOnChanged() { split.caffeineHidden = false; if (Caffeine.on) caffeineFold.restart(); } }
    Timer { id: caffeineFold; interval: 8000; onTriggered: split.caffeineHidden = true }
    readonly property bool hasHidden: hiddenCount > 0 || Island.rehearseHiddenMarks.length > 0
    function restoreHidden() {
        const had = hasHidden;
        limitsHidden = "";
        sysHidden = "";
        agentsHiddenKey = "";
        musicHiddenKey = "";
        if (caffeineHidden) { caffeineHidden = false; caffeineFold.restart(); }
        if (Island.rehearseHiddenMarks.length) Island.rehearseHiddenMarks = [];
        return had;
    }
    readonly property bool askCarousel: agentsPill.shown && shownAskList.length > 1
    readonly property bool usageCarousel: limitsPill.shown && shownLimitList.length > 1
    property var limits: Limits.summarize(null)
    onLimitsNowChanged: if (limitsNow.items.length) limits = limitsNow
    readonly property color limitTint: !limitActive ? Theme.orange : limitActive.tone === "out" ? Theme.red : Theme.orange
    readonly property string pillHoverKind: agentsPill.shown && agentsPill.hovered && agentsSummary.total > 0 ? "agents"
        : limitsPill.shown && limitsPill.hovered && limitActive ? "limits"
        : ""
    property string keptHoverKind: ""
    property bool cardHovered: false
    onPillHoverKindChanged: {
        if (pillHoverKind !== "") { keptHoverKind = pillHoverKind; hoverGrace.stop(); }
        else if (!cardHovered) hoverGrace.restart();
    }
    onCardHoveredChanged: {
        if (cardHovered) hoverGrace.stop();
        else if (pillHoverKind === "") hoverGrace.restart();
    }
    Timer { id: hoverGrace; interval: Theme.hoverLeaveMs; onTriggered: split.keptHoverKind = "" }
    function closeHoverCard() { hoverGrace.stop(); keptHoverKind = ""; cardHovered = false; }
    function askOf(sess) {
        const r = sess && sess.pane && sess.pane.raw ? sess.pane.raw : null;
        const hook = r ? Kittymux.askFor(r) : null;
        const req = sess && sess.t3 ? sess.t3.request : null;
        const a = hook ? Ap.parse({ what: hook.what, tool: hook.tool })
            : req && req.prompt ? Ap.parse({ prompt: req.prompt, kind: req.kind })
            : r && Kittymux.canAnswer(r) ? Ap.parse({ what: r.question }) : null;
        return a && a.target ? a : null;
    }
    readonly property string activeHoverKind: (Island.rehearseHover === "agents" || Island.rehearseHover === "ask") && agentsPill.shown && agentsSummary.total > 0 ? "agents"
        : Island.rehearseHover === "limits" && limitsPill.shown && limitActive ? "limits"
        : pillHoverKind !== "" ? pillHoverKind
        : keptHoverKind === "agents" && agentsPill.shown && agentsSummary.total > 0 ? "agents"
        : keptHoverKind === "limits" && limitsPill.shown && limitActive ? "limits"
        : ""
    readonly property Item hoverCardItem: hoverDetailLoader.item ? hoverDetailLoader.item.card : null
    readonly property bool hoverCardShown: activeHoverKind !== ""
    property string heldHoverKind: ""
    onActiveHoverKindChanged: if (activeHoverKind !== "") heldHoverKind = activeHoverKind
    property real hoverFade: 0
    onHoverCardShownChanged: {
        hoverOut.stop();
        hoverBack.stop();
        if (!hoverCardShown) hoverOut.start();
        else if (hoverFade > 0.01 && hoverFade < 1) hoverBack.start();
        else hoverFade = 1;
    }
    NumberAnimation { id: hoverOut; target: split; property: "hoverFade"; to: 0; duration: Theme.menuOutMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut }
    NumberAnimation { id: hoverBack; target: split; property: "hoverFade"; to: 1; duration: Theme.menuInMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut }
    readonly property bool hoverCardOut: hoverCardShown || hoverFade > 0.01
    // A capsule folds only after its work has been gone a few seconds, and
    // shows its last value meanwhile.
    onAgentsLiveChanged: if (!agentsLive && !agentsMasked) agentsLinger.restart(); else if (agentsMasked) agentsLinger.stop()
    onSysLiveChanged: if (!sysLive && !sysMasked) sysLinger.restart(); else if (sysMasked) sysLinger.stop()
    onLimitsLiveChanged: if (!limitsLive && !limitsMasked) limitsLinger.restart(); else if (limitsMasked) limitsLinger.stop()
    Timer { id: agentsLinger; interval: 3000 }
    Timer { id: sysLinger; interval: 2000 }
    Timer { id: limitsLinger; interval: 2000 }
    readonly property var demand: ({
        music: on && musicLive,
        min: on && minimized.length > 0,
        agents: on && !agentsMasked && (agentsLive || agentsLinger.running),
        sys: on && !sysMasked && (sysLive || sysLinger.running),
        limits: on && !limitsMasked && (limitsLive || limitsLinger.running),
        custom: on && UserCapsules.latest !== null,
        caffeine: on && Caffeine.on && !caffeineHidden
    })

    // ── Who sits where ──
    // Fixed lanes, nearest the notch first: left is what you run, right is
    // what the system tells you. A lane never depends on what came first.
    readonly property var order: ["agents", "music", "sys", "limits", "custom", "caffeine", "min"]
    // Windows tucked away with Super+O (special:minimized): a capsule of their
    // icons, each one a way back. Without it they were nowhere to be seen.
    property var minimized: Hyprland.toplevels.values.filter(t => t.workspace && t.workspace.name === "special:minimized")
    // Onto the workspace you're on, focused (what Super+Shift+O does for the last one).
    function bringBack(t) {
        if (!t) return;
        const address = "0x" + String(t.address || "").replace(/^0x/, "");
        if (!/^0x[0-9a-f]+$/i.test(address)) return;
        const candidates = [bar && bar.screenWs ? bar.screenWs.id : 0, Hyprland.focusedWorkspace ? Hyprland.focusedWorkspace.id : 0, 1];
        const ws = candidates.map(Number).find(n => Number.isInteger(n) && n > 0 && n <= 2147483647);
        Hyprland.dispatch("hl.dsp.window.move({ window = " + JSON.stringify("address:" + address) + ", workspace = " + ws + " })");
        Hyprland.dispatch("hl.dsp.focus({ window = " + JSON.stringify("address:" + address) + " })");
    }
    readonly property var sideOf: ({ music: -1, agents: -1, min: -1, sys: 1, limits: 1, custom: 1, caffeine: 1 })
    function pillOf(k) { return ({ music: musicPill, agents: agentsPill, sys: sysPill, limits: limitsPill, custom: customPill, caffeine: caffeinePill, min: minPill, more: morePill })[k]; }

    // Reserve one slot for More when there are too many activities. Urgent
    // items take the available direct slots first, then keep their usual sides
    // wherever there is space. Side zero places More below a full-width notch.
    readonly property bool heldWanted: Island.rehearseHover === "held" || (!!bar && !!(bar.near || bar.hovered || bar.overPills))
    property bool heldOpen: false
    onHeldWantedChanged: { if (heldWanted) { heldClose.stop(); heldOpen = true; } else heldClose.restart(); }
    Timer { id: heldClose; interval: Theme.hoverLeaveMs; onTriggered: split.heldOpen = false }
    readonly property int marks: heldOpen ? 8 : 2
    function arrange(keys, preferred, leftSlots, rightSlots, budget) {
        const sides = {}, overflow = [];
        const free = { "-1": leftSlots, "1": rightSlots };
        const room = leftSlots + rightSlots;
        const allowed = budget > 0 ? Math.min(room, budget) : room;
        const directCount = keys.length > allowed ? Math.max(0, Math.min(allowed, room - 1)) : keys.length;
        for (const [index, key] of keys.entries()) {
            if (index >= directCount) { overflow.push(key); continue; }
            const side = preferred[key] || -1;
            const lane = free[side] > 0 ? side : -side;
            sides[key] = lane;
            free[lane]--;
        }
        if (overflow.length) sides.more = free[1] > 0 ? 1 : free[-1] > 0 ? -1 : 0;
        return { sides, overflow };
    }
    readonly property var activeKeys: order.filter(k => demand[k])
    readonly property var priorityKeys: {
        const urgent = [];
        if (Alerts.active.length) urgent.push("sys");
        if (agentsStatus === "needs" || agentsStatus === "error") urgent.push("agents");
        return urgent.filter(k => demand[k]).concat(activeKeys.filter(k => !urgent.includes(k)));
    }
    readonly property real leftRoom: Math.max(0, leftEdge - Theme.s2)
    readonly property real rightRoom: Math.max(0, width - rightEdge - Theme.s2)
    readonly property int leftSlots: Math.floor(leftRoom / (minimumTarget + gap))
    readonly property int rightSlots: Math.floor(rightRoom / (minimumTarget + gap))
    readonly property var arrangement: arrange(priorityKeys, sideOf, leftSlots, rightSlots, marks)
    readonly property var displayOrder: [...order, "more"]
    property var lastSides: ({})
    onArrangementChanged: lastSides = Object.assign({}, lastSides, arrangement.sides)
    function placement(k) {
        const lane = arrangement.sides[k];
        if (lane !== undefined) return lane;
        // A departing capsule (done, or held behind the dot) folds in its last
        // lane while a complete target still fits there. New activity owns the space.
        const previous = lastSides[k];
        if (!previous || !pillOf(k).out) return undefined;
        const capacity = previous < 0 ? leftSlots : rightSlots;
        const occupied = Object.values(arrangement.sides).filter(s => s === previous).length;
        const earlier = order.slice(0, order.indexOf(k)).filter(other => !demand[other] && sideOf[other] === previous && pillOf(other).out).length;
        return occupied + earlier < capacity ? previous : undefined;
    }
    function fromOf(k) {
        const side = placement(k);
        if (!side) return width / 2;
        let x = side > 0 ? rightEdge : leftEdge;
        for (const other of displayOrder) {
            if (other === k) break;
            if (placement(other) === side) x += side * pillOf(other).room;
        }
        return x;
    }
    function spaceFor(k) {
        const side = placement(k);
        if (!side) return k === "more" ? Math.max(1, width - 2 * Theme.s2) : minimumTarget + gap;
        const count = displayOrder.filter(other => placement(other) === side && (arrangement.sides[other] !== undefined || pillOf(other).out)).length;
        return (side < 0 ? leftRoom : rightRoom) / Math.max(1, count);
    }
    function labelFor(k) {
        if (k === "more") {
            const count = arrangement.overflow.length;
            return count === 1 ? "1 more activity" : count + " more activities";
        }
        if (k === "agents") {
            const a = agentsSummary;
            const state = a.status === "needs" ? (a.needs > 1 ? a.needs + " need you" : "one needs you")
                : a.status === "error" ? "one failed" : a.status === "working" ? "working" : a.status === "done" ? "done" : "";
            return "Agents, " + a.total + (state ? ", " + state : "");
        }
        return ({ask: "Needs you", fail: "Failed agent", music: "Now Playing", sys: "System status", limits: "Usage limits", min: "Restore minimized window"})[k] || k;
    }
    property var overflowSelection: []
    function openOverflow(how) {
        overflowSelection = arrangement.overflow.slice();
        Island.open("activities", bar.screenName, how);
    }
    function glyphFor(k) {
        if (k === "sys" && Alerts.active.length) return Alerts.active[0].glyph;
        return ({ask: "\u{f0026}", fail: "\u{f0029}", music: "\u{f0387}", agents: "\u{f06a9}", sys: "\u{f06b0}", limits: "\u{f0873}", min: "\u{f05b6}"})[k] || "";
    }
    readonly property bool hovered: pills.some(p => p.enabled && p.hovered)
    Component.onCompleted: { hoverFade = hoverCardShown ? 1 : 0; t3FinishedWas = T3Code.finished; agentsDoneWas = agentsDone.length; if (limitsNow.items.length) limits = limitsNow; }

    // What waits on you, by capsule: the light goes on what's asking
    // (IslandBar keeps its own rim for what's still in the island).
    readonly property bool agentsNeed: Agents.tally.needs > 0
    readonly property bool agentsHold: agentsPill.shown || (on && agentsMasked)
    // For the window's input mask (IslandBar): what's out takes clicks.
    readonly property var pills: [agentsPill, musicPill, sysPill, limitsPill, customPill, caffeinePill, minPill, morePill]
    // Is this point (in this item's coordinates) on a capsule, or within
    // `margin` of one? A capsule is its own target: the island does not take
    // a pointer that is on its way to one for a pointer reaching the island.
    function hitAt(x, y, margin) {
        const m = margin || 0;
        for (const p of pills)
            if (p.visible && p.enabled && x >= p.x - m && x <= p.x + p.width + m && y >= p.y - m && y <= p.y + p.height + m) return true;
        return false;
    }

    // One capsule: black glass like the island, sized to `content` (a
    // circle at least), budding from `from` toward `side`.
    component Pill: Item {
        id: pill
        property string name
        // Where a click on it, or pulling it down, takes you: the panel that
        // lists what it holds, to act on from there (not straight to one of
        // them; right-click does that where there's one to go to).
        property string panel: ""
        function openPanel(how = "pointer") {
            if (name === "more") split.openOverflow(how);
            else if (panel) Island.open(panel, split.bar.screenName, how);
        }
        function activate(how = "pointer") {
            if (name === "limits") {
                if (split.limitActive && split.limitActive.id) Limits.usageTab = split.limitActive.id;
                Island.open("usage", split.bar.screenName, how);
            } else if (name === "custom") UserCapsules.activate();
            else if (name === "caffeine") Notifs.openControls("display", how, split.bar.screenName);
            else if (panel) openPanel(how);
            else if (name === "min") split.bringBack(split.minimized[split.minimized.length - 1]);
        }
        readonly property bool hovered: pillHover.hovered
        readonly property alias inputTarget: hitTarget
        property bool needs: false        // something here waits on you: an orange glass edge
        // Its state's light (see "What state each is in"): a colour, and
        // whether it asks for you (a halo) or only says so (the edge).
        property color tone: needs ? Theme.orange : "transparent"
        property bool attention: needs
        readonly property bool toned: tone.a > 0
        // One finished just now: the halo flashes once (the edge stays green
        // while it's unseen, from `tone`).
        property real flash: 0
        function celebrate() { if (!Theme.reduceMotion) flashIn.restart(); }
        SequentialAnimation {
            id: flashIn
            NumberAnimation { target: pill; property: "flash"; to: 1; duration: Theme.enterMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut }
            NumberAnimation { target: pill; property: "flash"; to: 0; duration: Theme.breathOutMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeSine }
        }
        readonly property var lane: split.placement(name)
        readonly property int side: lane || 1
        readonly property bool belowNotch: lane === 0
        // Never an empty capsule: what it holds decides too (a linger, or a
        // state its marks don't draw, left a black pill with nothing in it).
        readonly property bool shown: split.atRest && split.arrangement.sides[name] !== undefined
        readonly property real from: split.fromOf(name)
        default property alias content: slot.data
        readonly property real naturalW: Math.max(split.minimumTarget, split.ph, Math.ceil(slot.childrenRect.width) + Theme.s4 + Theme.s1)
        readonly property real pillGap: belowNotch ? 0 : Math.min(split.gap, Math.max(0, split.spaceFor(name) - split.minimumTarget))
        readonly property real maximumW: Math.max(1, split.spaceFor(name) - pillGap)
        readonly property real bodyW: Math.min(naturalW, maximumW)
        readonly property bool compact: naturalW > maximumW + 0.5 || slot.childrenRect.width <= 0.5
        // The capsule's drawn width springs to its content's (it snapped to
        // each new width): wider with the island's give, narrower clean.
        readonly property real w: Math.max(1, Math.min(wv.value, maximumW))
        // settle(), not snap(): snap assigns the target and breaks its binding
        // to bodyW, and the capsule froze at its first width (T3's ✓ 4 spilled
        // out of it, 2026-11-17).
        Spring { id: wv; tier: pill.bodyW > wv.value ? Theme.surfaceIn : Theme.surfaceOut; epsilon: 0.25; target: pill.bodyW; Component.onCompleted: settle() }
        readonly property bool out: sv.value > 0.02
        readonly property bool glassy: visible && !bare && progress > 0.99 && opacity > 0.99 && pull.value === 0
        // The room it takes along its side (for the capsules beyond it).
        readonly property real progress: Math.max(0, Math.min(1, sv.value))
        readonly property real room: (w + pillGap) * progress

        // ── A state change inside the capsule (Clove's contentReveal, Emil's
        // island lesson): what it showed leaves in 110 ms (a snapshot, frozen
        // the moment the key changed), what it shows now arrives 30 ms later:
        // opacity, 0.97 → 1 from its centre, a 3 px blur clearing. One shape,
        // springing once to the new width. `stateKey` changes on a state, not
        // on every count (a new track, working → waiting → done).
        property string stateKey: ""
        property real reveal: 1
        property bool bare: false
        readonly property bool seen: out && split.atRest && !Saver.screensOff && !Saver.locked && !Saver.showing
        onStateKeyChanged: {
            swap.stop();
            if (!seen || Theme.reduceMotion) return;
            ghost.x = slot.x;
            ghost.show = 1;
            pill.reveal = 0;                 // now, not on the animation's first tick (one frame of the new at full)
            swap.start();
        }
        onSeenChanged: if (!seen) swap.stop()
        readonly property bool layered: swap.running && reveal < 0.999
        SequentialAnimation {
            id: swap
            onRunningChanged: if (!running) { pill.reveal = 1; ghost.show = 0; }
            onFinished: Qt.callLater(pill.snap)
            ParallelAnimation {
                // Overlapping, so the capsule is never empty between them.
                NumberAnimation { target: ghost; property: "show"; to: 0; duration: Theme.durExit; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut }
                SequentialAnimation {
                    PauseAnimation { duration: Theme.handoffMs }
                    NumberAnimation { target: pill; property: "reveal"; to: 1; duration: Theme.enterMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut }
                }
            }
        }
        Spring { id: sv; tier: pill.shown ? Theme.surfaceIn : Theme.surfaceOut; epsilon: 0.002; target: pill.shown ? 1 : 0; Component.onCompleted: settle() }
        // From 60 % tucked behind the edge to a gap clear of it.
        readonly property real off: -w * 0.6 + (w * 0.6 + pillGap) * progress
        x: (belowNotch ? (split.width - w) / 2 : side > 0 ? from + off : from - off - w) + swipeX.value
        readonly property real pullLine: Theme.swipeThreshold * 0.8
        readonly property real pullP: Math.max(0, Math.min(1, pull.value / pullLine))
        readonly property bool pullArmed: pullDrag.active && pull.value >= pullLine
        property bool dismissible: false
        property bool carousel: false
        property bool hasAlt: false
        signal dismissed()
        signal stepped(int delta)
        signal altActivated()
        y: split.topY + (belowNotch ? split.h + Theme.s2 : Math.round((split.h - split.ph) / 2)) + Math.max(0, pull.value) * 0.6 + Math.min(0, pull.value)
        Spring { id: pull; tier: Theme.springFast; target: 0; epsilon: 0.2 }
        Spring { id: swipeX; tier: Theme.springFast; target: 0; epsilon: 0.2 }
        onShownChanged: {
            if (shown) {
                pull.target = 0;
                swipeX.target = 0;
                if (!out) { wv.settle(); pull.snap(0); swipeX.snap(0); }
            }
        }
        DragHandler {
            id: pullDrag
            parent: hitTarget
            enabled: pill.enabled && (pill.panel !== "" || pill.dismissible || pill.carousel) && pill.name !== "more"
            target: null
            dragThreshold: 4
            property real grabY: 0
            property real grabX: 0
            property real rawX: 0
            property real rawY: 0
            property string axis: ""
            property int gesture: 0
            onCanceled: gesture++
            onActiveChanged: {
                if (active) {
                    gesture++;
                    axis = "";
                    grabY = pull.value;
                    grabX = swipeX.value;
                    rawX = 0;
                    rawY = 0;
                    pull.snap(pull.value);
                    swipeX.snap(swipeX.value);
                    return;
                }
                const ended = gesture;
                const usedAxis = axis || IslandGestures.lockAxis(rawX, rawY, "", 4);
                const vx = centroid.velocity.x, vy = centroid.velocity.y;
                const outcome = IslandGestures.pillSwipeOutcome({
                    axis: usedAxis,
                    rawX: rawX,
                    rawY: rawY,
                    pullY: pull.value,
                    vx: vx,
                    vy: vy,
                    pullLine: pill.pullLine,
                    dismissible: pill.dismissible,
                    carousel: pill.carousel,
                    swipeThreshold: Theme.swipeThreshold,
                    swipeFlick: Theme.swipeFlick
                });
                pull.velocity = Theme.reduceMotion ? 0 : vy;
                pull.target = outcome === "dismissUp" ? -Theme.swipeThreshold * 1.4 : 0;
                swipeX.velocity = Theme.reduceMotion ? 0 : vx;
                swipeX.target = outcome === "dismiss" ? -Theme.swipeThreshold * 1.4 : 0;
                if (outcome === "next") {
                    Qt.callLater(() => { if (ended === gesture && !active) pill.stepped(1); });
                    return;
                }
                if (outcome === "prev") {
                    Qt.callLater(() => { if (ended === gesture && !active) pill.stepped(-1); });
                    return;
                }
                if (outcome === "dismiss" || outcome === "dismissUp") {
                    Qt.callLater(() => { if (ended === gesture && !active) pill.dismissed(); });
                    return;
                }
                if (outcome === "open" && pill.panel !== "") Qt.callLater(() => {
                    if (ended === gesture && pill.enabled && !active) pill.openPanel();
                });
            }
            onTranslationChanged: {
                if (!active) return;
                rawX = translation.x;
                rawY = translation.y;
                axis = IslandGestures.lockAxis(rawX, rawY, axis, 6);
                if (axis === "x") {
                    const dx = grabX + rawX;
                    swipeX.snap(dx <= 0 ? (pill.dismissible && !pill.carousel ? dx : -Theme.swipeDamp(-dx) * (pill.carousel ? 0.65 : 0.25)) : Theme.swipeDamp(dx) * (pill.carousel ? 0.65 : 0.25));
                    pull.snap(0);
                    return;
                }
                if (axis === "y" && (pill.panel !== "" || pill.dismissible)) {
                    const d = grabY + rawY, L = pill.pullLine;
                    pull.snap(d <= 0 ? (pill.dismissible ? d : -Theme.swipeDamp(-d) * 0.25) : pill.panel !== "" ? (d <= L ? d : L + (d - L) * L * 0.55 / (L + 0.55 * (d - L))) : Theme.swipeDamp(d) * 0.25);
                    swipeX.snap(0);
                }
            }
        }
        width: w
        height: split.ph + Math.max(0, pull.value) * 0.4
        visible: out && lane !== undefined
        enabled: shown && w >= split.minimumTarget - 0.5 && progress >= 0.995
        activeFocusOnTab: enabled
        Accessible.role: Accessible.Button
        Accessible.name: split.labelFor(name)
        Accessible.onPressAction: activate()
        Keys.onReturnPressed: activate("key")
        Keys.onEnterPressed: activate("key")
        Keys.onSpacePressed: activate("key")
        Keys.onLeftPressed: e => { e.accepted = carousel; if (carousel) stepped(-1); }
        Keys.onRightPressed: e => { e.accepted = carousel; if (carousel) stepped(1); }
        // Vertical slop adds a dense-desktop target without increasing the
        // painted capsule. Horizontal targets keep their allocated lanes.
        Item {
            id: hitTarget
            width: pill.width
            height: Math.max(split.minimumTarget, pill.height)
            y: Math.max(-pill.y, (pill.height - height) / 2)
        }
        HoverHandler { id: pillHover; parent: hitTarget; enabled: pill.enabled; cursorShape: Qt.PointingHandCursor }
        TapHandler {
            parent: hitTarget
            acceptedButtons: pill.hasAlt ? (Qt.LeftButton | Qt.RightButton) : Qt.LeftButton
            gesturePolicy: TapHandler.WithinBounds
            onTapped: (point, button) => {
                if (button === Qt.RightButton) {
                    pill.altActivated();
                    return;
                }
                const p = slot.mapFromItem(hitTarget, point.position.x, point.position.y);
                if (pill.name === "min" && !pill.compact && p.x >= 0 && p.x < slot.width && p.y >= 0 && p.y < slot.height) return;
                pill.activate();
            }
        }
        FocusRing { cornerRadius: split.ph / 2 }
        opacity: Math.min(1, sv.value * 2) * (1 - Math.min(0.65, Math.max(0, -swipeX.value) / (Theme.swipeThreshold * 1.6))) * (1 - Math.min(0.65, Math.max(0, -pull.value) / (Theme.swipeThreshold * 1.4)))
        scale: 0.86 + 0.14 * sv.value
        transformOrigin: side > 0 ? Item.Left : Item.Right

        // Asking for you: a soft halo outside, the edge lit inside (the
        // island's needs-you light, at capsule size); just finished: the
        // same in green, fading.
        Rectangle {
            anchors { fill: parent; margins: -3 }
            radius: split.ph / 2 + 3
            color: "transparent"
            border.width: 3
            border.color: Qt.alpha(pill.toned ? pill.tone : Theme.green, 0.22)
            opacity: Math.max(pill.toned && pill.attention ? 1 : 0, pill.flash)
            visible: opacity > 0.01
            Behavior on opacity { enabled: pill.flash < 0.01; NumberAnimation { duration: Theme.enterMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
        }
        Rectangle {
            anchors.fill: parent
            radius: split.ph / 2         // stays a capsule as it stretches
            color: pill.bare ? "transparent" : Theme.glassIsland
            // A hairline of light at the edge: glass, not a hole in the screen.
            border.width: (pill.toned && pill.attention) || pill.pullArmed ? 1.5 : 1
            // Pulled, the glass edge brightens with the pull; at the line it's lit.
            border.color: pill.bare ? "transparent"
                : pill.pullArmed ? Qt.rgba(1, 1, 1, 0.55)
                : pill.toned && pill.attention ? Qt.alpha(pill.tone, 0.9)
                : pill.toned ? Qt.alpha(pill.tone, 0.48)
                : Qt.rgba(1, 1, 1, 0.07 + 0.2 * pill.pullP)
            Behavior on border.color { ColorAnimation { duration: Theme.colorMs } }
        }
        Item {
          anchors.fill: parent
          clip: true
          Item {
            id: slot
            x: Math.round((pill.w - childrenRect.width) / 2)
            y: Math.round((split.ph - childrenRect.height) / 2)
            width: childrenRect.width; height: childrenRect.height
            // The content arrives once the capsule is mostly out, leaves first.
            readonly property real arrive: Math.max(0, Math.min(1, (sv.value - (pill.shown ? 0.45 : 0.6)) / 0.35))
            readonly property real fit: {
                const t = Math.max(0, Math.min(1, ((pill.bodyW > 0 ? pill.w / pill.bodyW : 1) - 0.8) / 0.2));
                return t * t * (3 - 2 * t);
            }
            opacity: pill.compact ? 0 : arrive * pill.reveal * fit
            enabled: !pill.compact
            // Clove's live ears: the icon comes once its capsule has opened,
            // growing from 70 % on the capsule's own spring (its give included).
            readonly property real grown: Math.max(0, Math.min(1.05, (sv.value - 0.45) / 0.55))   // past 1 with the spring's give
            scale: (0.7 + 0.3 * grown) * (0.97 + 0.03 * pill.reveal)
            layer.enabled: pill.layered
            layer.smooth: true
            layer.effect: MultiEffect { blurEnabled: true; blurMax: 12; blur: (1 - pill.reveal) * 0.25; autoPaddingEnabled: true }
        }
        // The old content, for the swap: a snapshot taken when the capsule
        // settles into a state (snap() below), never live (live, an animating
        // capsule — T3's spinner — rendered twice every frame: +3 % CPU at
        // rest). States change rarely; a count a minute old is still the old
        // state for the 110 ms it takes to leave.
        ShaderEffectSource {
            id: ghost
            y: slot.y
            width: slot.width; height: slot.height
            sourceItem: slot
            live: false
            hideSource: false
            property real show: 0
            opacity: Math.max(0.002, show)
            visible: pill.out && !pill.compact
        }
          Text {
            anchors.centerIn: parent
            visible: pill.compact
            textFormat: Text.PlainText
            text: pill.name === "more" ? "•" : split.glyphFor(pill.name)
            font.family: pill.name === "more" ? Theme.compactFamily(Theme.wSemibold) : Theme.fontGlyph
            font.pixelSize: Theme.tSub * Theme.textScale
            font.weight: Theme.wSemibold
            color: pill.toned ? pill.tone : Theme.textPrimary
          }
        }
        Tip { text: split.labelFor(pill.name) + " · open for details"; shown: pill.compact && pill.hovered; below: true }
        // Snapshot the moments the capsule shows a state at rest: as it comes
        // out, once it has arrived, after a swap, and when what it holds
        // changes size (a count, a time). A timer refreshing it twice a second
        // drew a frame every 500 ms for as long as a capsule was out.
        function snap() { if (pill.out && !pill.compact && !Theme.reduceMotion && !swap.running) ghost.scheduleUpdate(); }
        readonly property bool arrived: slot.arrive >= 1
        onOutChanged: if (out) Qt.callLater(snap)
        onArrivedChanged: if (arrived) Qt.callLater(snap)
        onCompactChanged: if (!compact) Qt.callLater(snap)
        onNaturalWChanged: Qt.callLater(snap)
    }

    // A state's glyph, and a word or time beside it, in its colour.
    component Badge: Row {
        id: badge
        property string glyph
        property string text: ""
        property color tint: Theme.textSecondary
        property string tip: ""
        signal clicked()
        signal altClicked()
        spacing: 4
        anchors.verticalCenter: parent.verticalCenter
        Text {
            textFormat: Text.PlainText
            visible: badge.glyph !== ""
            anchors.verticalCenter: parent.verticalCenter
            text: badge.glyph
            font.family: Theme.fontGlyph; font.pixelSize: Theme.tCallout
            color: badge.tint
        }
        Label {
            visible: badge.text !== ""
            anchors.verticalCenter: parent.verticalCenter
            // On the wordmark's baseline: "T3" is a size larger and already
            // sits 1 px low (RestMark), so a centred count read 1.5 px higher
            // than the "T3 ③" beside it (measured on both screens).
            anchors.verticalCenterOffset: 2
            text: badge.text
            size: Theme.tSub; weight: Theme.wSemibold
            color: badge.tint
            tabular: true
        }
        HoverHandler { id: badgeHover; enabled: badge.enabled; cursorShape: Qt.PointingHandCursor }
        TapHandler { acceptedButtons: Qt.LeftButton | Qt.RightButton; gesturePolicy: TapHandler.WithinBounds; onTapped: (point, button) => button === Qt.RightButton ? badge.altClicked() : badge.clicked() }
        Tip { text: badge.tip; shown: badgeHover.hovered && badge.tip !== ""; below: true }
        Accessible.role: Accessible.Button
        Accessible.name: badge.tip || badge.text
        Accessible.onPressAction: badge.clicked()
    }

    Pill {
        id: musicPill
        name: "music"
        panel: "media"
        dismissible: true
        hasAlt: true
        onDismissed: { split.musicHiddenKey = split.musicKey; if (split.bar.mediaDetached) split.bar.mediaDetached = false; }
        onAltActivated: { if (split.player) split.player.togglePlaying(); }
        stateKey: (split.player ? (split.player.trackTitle || "") : "") + ":" + (Media.playing ? "1" : "0")
        tone: Media.playing ? Media.artColor : "transparent"
        attention: Media.playing
        Row {
            id: musicPillRow
            spacing: Theme.s1
            Item {
                width: Theme.glyphM; height: Theme.glyphM
                anchors.verticalCenter: parent.verticalCenter
                Rectangle {
                    visible: Media.playing
                    anchors { fill: parent; margins: -2 }
                    radius: Theme.r1 - 1
                    color: Qt.alpha(Media.artColor, 0.26)
                }
                ClippingRectangle {
                    anchors.fill: parent
                    radius: Theme.r1 - 3
                    color: Theme.wash(2)
                    ArtImage { anchors.fill: parent; source: split.player ? (split.player.trackArtUrl || "") : ""; px: 36 }
                    Rectangle {
                        visible: !Media.playing
                        anchors.fill: parent
                        color: Qt.alpha(Theme.cutout, 0.48)
                        Row {
                            anchors.centerIn: parent
                            spacing: 2
                            Repeater {
                                model: 2
                                Rectangle { width: 2; height: Theme.s2; radius: 1; color: Theme.textPrimary }
                            }
                        }
                    }
                    Rectangle {
                        anchors.fill: parent
                        radius: Theme.r1 - 3
                        color: "transparent"
                        border.width: 1
                        border.color: Media.playing ? Qt.alpha(Media.artColor, 0.55) : Theme.edge(1)
                    }
                }
            }
            Row {
                id: musicPillBars
                visible: Media.playing
                anchors.verticalCenter: parent.verticalCenter
                spacing: 2
                property int tick: 0
                Timer {
                    running: musicPill.visible && Media.playing && !Saver.showing && !Saver.locked && !Saver.screensOff && !Theme.reduceMotion && (!split.bar || split.bar.screenName === Screens.focusedName)
                    interval: 90
                    repeat: true
                    onTriggered: musicPillBars.tick = (musicPillBars.tick + 1) % 12
                }
                Repeater {
                    model: 3
                    Rectangle {
                        required property int index
                        readonly property var phases: [[0.45, 0.9, 0.6], [0.85, 0.5, 0.95], [0.55, 1.0, 0.4], [0.95, 0.65, 0.8], [0.4, 0.85, 0.55], [0.75, 0.45, 0.9], [0.6, 0.95, 0.5], [0.9, 0.55, 0.75], [0.5, 0.8, 0.95], [0.8, 0.4, 0.65], [0.45, 0.9, 0.85], [0.7, 0.6, 0.45]]
                        anchors.verticalCenter: parent.verticalCenter
                        width: 2
                        height: Theme.reduceMotion ? [6, 10, 7][index] : Math.round(4 + 8 * phases[musicPillBars.tick][index])
                        radius: 1
                        color: Media.artAt(index / 2)
                        Behavior on color { ColorAnimation { duration: Theme.artMs } }
                    }
                }
            }
            Tip { text: (split.player ? (Media.title(split.player) || split.player.identity || "Playing") : "") + (Media.playing ? " · playing" : " · paused") + "\nClick: Now Playing · right-click: play/pause · swipe up: hide"; shown: musicPill.hovered; below: true }
        }
    }

    Spring { id: askSlideX; tier: Theme.springFast; target: 0; epsilon: 0.2 }
    Spring { id: limitSlideX; tier: Theme.springFast; target: 0; epsilon: 0.2 }

    Pill {
        id: agentsPill
        name: "agents"
        panel: "agents"
        needs: split.agentsStatus === "needs"
        dismissible: true
        carousel: split.shownAskList.length > 1
        hasAlt: true
        onDismissed: { split.agentsHiddenKey = split.agentsKey; agentsLinger.stop(); }
        onStepped: d => split.stepAsk(d)
        onAltActivated: {
            if (split.agentsStatus === "needs" && split.askActive) Agents.go(split.askActive);
            else if (split.agentsStatus === "error") Agents.goError();
            else if (split.agentsDone.length) split.goDone();
            else agentsPill.openPanel();
        }
        stateKey: split.agentsStatus + ":" + split.agentsSummary.total + ":" + split.agentsSummary.avatars.map(a => a.agent).join(",")
        tone: split.agentsStatus === "needs" ? Theme.orange
            : split.agentsStatus === "error" ? Theme.red
            : split.agentsStatus === "done" ? Theme.green
            : "transparent"
        attention: split.agentsReminding || split.agentsStatus === "error"
        readonly property bool fanned: agentsPill.hovered || Island.rehearseHover === "agents" || Island.rehearseHover === "ask"
        Spring { id: fanSpring; tier: Theme.springFast; target: agentsPill.fanned ? 1 : 0; epsilon: 0.005; Component.onCompleted: settle() }
        Row {
            id: agentsContent
            spacing: Theme.s1
            transform: Translate { x: askSlideX.value }
            opacity: 1 - Math.min(0.35, Math.abs(askSlideX.value) / 28)
            MarkStack {
                id: avatarStack
                anchors.verticalCenter: parent.verticalCenter
                fan: fanSpring.value
                marks: split.agentsSummary.avatars.map(a => ({
                    source: Kittymux.brand(a.agent),
                    edge: a.state === "needs" ? Theme.orange : a.state === "error" ? Theme.red : ""
                }))
            }
            Label {
                id: agentCount
                visible: split.agentsSummary.total > 1
                anchors.verticalCenter: parent.verticalCenter
                property int was: split.agentsSummary.total
                readonly property int now: split.agentsSummary.total
                onNowChanged: { if (now > was && !Theme.reduceMotion) countPop.value = 1.3; was = now; }
                Spring { id: countPop; tier: Theme.springFast; target: 1; epsilon: 0.004; Component.onCompleted: settle() }
                scale: countPop.value
                text: String(split.agentsSummary.total)
                size: Theme.tSub
                weight: Theme.wSemibold
                tabular: true
                color: Theme.textSecondary
            }
            Rectangle {
                anchors.verticalCenter: parent.verticalCenter
                width: Theme.sp(7)
                height: width
                radius: width / 2
                color: split.agentsDotColor
                Behavior on color { ColorAnimation { duration: Theme.colorMs } }
            }
        }
    }

    // ── System news: updates waiting, a warning, a used-up limit ──
    Pill {
        id: sysPill
        name: "sys"
        stateKey: Alerts.active.length ? Alerts.active[0].level + Alerts.active[0].id : Updates.fresh ? "updates" : Sweep.fresh ? "sweep" : ""
        // Pulled: what it's saying most loudly (a warning, else updates, else idle projects, else a used-up limit).
        panel: Alerts.active.length ? "system" : Updates.fresh || Updates.running ? "updates" : Sweep.fresh ? "sweep" : "updates"
        tone: Alerts.active.length ? (Alerts.active[0].level === "crit" ? Theme.red : Theme.orange) : "transparent"
        attention: Alerts.active.length > 0
        dismissible: true
        onDismissed: { split.sysHidden = split.sysKey; sysLinger.stop(); }
        SysMarks {
            id: sysMarks
            bar: split.bar
            showLimit: false
            quiet: split.activity !== "" && split.activity !== "media"
            updateOffStage: Updates.running && split.activity !== "update"
        }
    }

    Pill {
        id: caffeinePill
        name: "caffeine"
        dismissible: true
        hasAlt: true
        stateKey: String(Caffeine.until)
        onDismissed: { split.caffeineHidden = true; caffeineFold.stop(); }
        onAltActivated: Caffeine.stop()
        Icon {
            name: "coffee"
            size: Theme.sp(Theme.tSub)
            active: true
            color: Qt.alpha(Theme.yellow, 0.9)
        }
        Tip { text: "Caffeine on, " + Caffeine.endsText + "\nClick: Display · right-click: off"; shown: caffeinePill.hovered; below: true }
        Accessible.name: "Caffeine on, " + Caffeine.endsText
    }
    Pill {
        id: customPill
        name: "custom"
        stateKey: UserCapsules.latest ? UserCapsules.latest.name : ""
        tone: !UserCapsules.latest ? "transparent" : ({ green: Theme.green, orange: Theme.orange, red: Theme.red })[UserCapsules.latest.tone] || "transparent"
        dismissible: true
        onDismissed: UserCapsules.dismiss()
        Row {
            spacing: Theme.s1
            Text {
                visible: !!UserCapsules.latest && UserCapsules.latest.glyph !== ""
                anchors.verticalCenter: parent.verticalCenter
                textFormat: Text.PlainText
                text: UserCapsules.latest ? UserCapsules.latest.glyph : ""
                font.family: Theme.fontGlyph; font.pixelSize: Theme.sp(Theme.glyphS)
                color: Theme.textSecondary
            }
            Label {
                anchors.verticalCenter: parent.verticalCenter
                text: UserCapsules.latest ? UserCapsules.latest.text + (UserCapsules.items.length > 1 ? "  +" + (UserCapsules.items.length - 1) : "") : ""
                size: Theme.tFootnote; weight: Theme.wMedium
                tabular: true
            }
        }
        Accessible.name: UserCapsules.latest ? UserCapsules.latest.text : ""
    }

    // ── Usage limits: when you can carry on (orange: back within soonMs; red: later) ──
    Pill {
        id: limitsPill
        name: "limits"
        panel: "usage"
        stateKey: split.limitActive ? (split.limitActive.key + ":" + split.limitActive.tone + ":" + split.shownLimitList.length) : ""
        tone: split.limitTint
        attention: false
        dismissible: true
        carousel: split.shownLimitList.length > 1
        hasAlt: true
        onDismissed: { split.limitsHidden = split.limitsKey; limitsLinger.stop(); }
        onStepped: d => split.stepLimit(d)
        onAltActivated: {
            if (split.limitActive && split.limitActive.id) Limits.usageTab = split.limitActive.id;
            Island.open("usage", split.bar.screenName, "pointer");
        }
        Row {
            id: limitsContent
            spacing: Theme.s1
            transform: Translate { x: limitSlideX.value }
            opacity: 1 - Math.min(0.35, Math.abs(limitSlideX.value) / 28)
            MarkStack {
                id: limitStack
                anchors.verticalCenter: parent.verticalCenter
                fan: limitFan.value
                marks: {
                    const list = split.shownLimitList, n = list.length, out = [], seen = new Set();
                    for (let k = 0; k < n && out.length < 3; k++) {
                        const p = list[(split.limitIdx + k) % n];
                        const key = String((p && p.brand) || (p && p.name) || k);
                        if (seen.has(key)) continue;
                        seen.add(key);
                        out.push({ source: (p && p.brand) || "", icon: "timer", edge: out.length === 0 ? split.limitTint : "" });
                    }
                    return out;
                }
                Spring { id: limitFan; tier: Theme.springFast; target: limitsPill.hovered || Island.rehearseHover === "limits" ? 1 : 0; epsilon: 0.005; Component.onCompleted: settle() }
            }
            Label {
                anchors.verticalCenter: parent.verticalCenter
                text: split.limitActive ? split.limitActive.label : ""
                size: Theme.tSub
                weight: Theme.wSemibold
                tabular: true
                color: split.limitTint
            }
        }
    }

    // ── Minimized windows (Super+O) ──
    Pill {
        id: minPill
        name: "min"
        Row {
            spacing: 6
            Repeater {
                model: split.minimized.slice(0, 3)
                delegate: Item {
                    id: mw
                    required property var modelData
                    readonly property string cls: modelData.lastIpcObject ? (modelData.lastIpcObject.class || "") : ""
                    width: 18; height: 18
                    anchors.verticalCenter: parent ? parent.verticalCenter : undefined
                    Text {
                        textFormat: Text.PlainText
                        // No icon found (or not loaded yet): a window, so the slot isn't blank.
                        visible: mwImg.status !== Image.Ready
                        anchors.centerIn: parent
                        text: "\u{f05b6}"                   // window-maximize
                        font.family: Theme.fontGlyph; font.pixelSize: Theme.tCallout
                        color: Theme.textSecondary
                    }
                    Image {
                        id: mwImg
                        anchors.fill: parent
                        source: mw.cls ? NotifAdapters.iconForApp(mw.cls) : ""
                        sourceSize: Qt.size(36, 36)
                        asynchronous: true
                        opacity: mwHover.hovered ? 1 : 0.85
                    }
                    HoverHandler { id: mwHover; enabled: parent.enabled; margin: 3; cursorShape: Qt.PointingHandCursor }
                    TapHandler { gesturePolicy: TapHandler.WithinBounds; onTapped: split.bringBack(mw.modelData) }
                    Tip { text: (mw.modelData.title || mw.cls) + "\nClick to bring it back"; shown: mwHover.hovered; below: true }
                    Accessible.role: Accessible.Button
                    Accessible.name: "Bring back " + (mw.modelData.title || mw.cls)
                    Accessible.onPressAction: split.bringBack(mw.modelData)
                }
            }
            Item {
                visible: split.minimized.length > 3
                anchors.verticalCenter: parent.verticalCenter
                width: Theme.s3; height: Theme.s5
                Rectangle {
                    anchors.centerIn: parent
                    width: Theme.sp(4); height: width; radius: width / 2
                    color: Qt.alpha(Theme.textSecondary, 0.75)
                }
                HoverHandler { id: moreHover; enabled: parent.enabled; cursorShape: Qt.PointingHandCursor }
                TapHandler { gesturePolicy: TapHandler.WithinBounds; onTapped: split.bringBack(split.minimized[split.minimized.length - 1]) }
                Accessible.role: Accessible.Button
                Accessible.name: (split.minimized.length - 3) + " more minimized, bring one back"
                Accessible.description: split.minimized.slice(3).map(t => t.title).join(", ")
                Accessible.onPressAction: split.bringBack(split.minimized[split.minimized.length - 1])
                Tip { text: split.minimized.slice(3).map(t => t.title).join(" · ") + "\nClick: bring one back (or Super+Shift+O)"; shown: moreHover.hovered; below: true }
            }
        }
    }

    Pill {
        id: morePill
        name: "more"
        panel: "activities"
        needs: split.arrangement.overflow.some(k => split.pillOf(k).attention)
        bare: true
        Rectangle {
            width: Theme.sp(12); height: width; radius: width / 2
            color: Theme.glassIsland
            border.width: 1
            border.color: Theme.wash(2)
            Rectangle {
                anchors.centerIn: parent
                width: Theme.sp(4); height: width; radius: width / 2
                color: morePill.needs ? Theme.orange : Theme.textSecondary
            }
        }
    }

    Loader {
        id: hoverDetailLoader
        anchors.fill: parent
        z: 20
        active: split.hoverCardOut
        sourceComponent: Item {
            anchors.fill: parent
            opacity: split.hoverFade
            readonly property Item card: hoverCard
            Item {
                id: hoverCard
                HoverHandler { onHoveredChanged: split.cardHovered = hovered }
                property int hot: -1
                readonly property bool floats: true
                readonly property bool isAgents: split.heldHoverKind === "agents"
                readonly property Item anchorPill: isAgents ? agentsPill : limitsPill
                readonly property var fanData: isAgents ? IslandCarousel.agentFanRows(Agents.sessions, Agents.now, 6) : ({ rows: [], more: 0 })
                readonly property var rows: isAgents
                    ? fanData.rows.map(r => ({
                        source: Kittymux.brand(r.agent), icon: "robot",
                        title: r.task ? r.who + " · " + r.task : r.who,
                        state: r.stateLabel, loud: r.state === "needs" || r.state === "error",
                        tone: r.state === "needs" ? Theme.orange : r.state === "error" ? Theme.red : r.state === "working" ? Theme.accent : Theme.green,
                        ask: r.state === "needs" ? split.askOf(r.raw) : null,
                        raw: r.raw }))
                    : []
                readonly property var usage: isAgents ? ({ groups: [], more: 0 }) : Limits.usageCard
                readonly property int more: isAgents ? fanData.more : usage.more
                function choose(row) {
                    split.closeHoverCard();
                    if (row.ask || !Agents.go(row.raw)) agentsPill.openPanel("pointer");
                }
                function chooseUsage(group) {
                    split.closeHoverCard();
                    if (group.id) Limits.usageTab = group.id;
                    Island.open("usage", split.bar.screenName, "pointer");
                }
                function toneOf(t) { return t === "out" ? Theme.red : t === "near" ? Theme.orange : Qt.alpha(Theme.textPrimary, 0.72); }
                readonly property real maxCardW: Math.min(Theme.sp(380), Math.max(Theme.sp(220), split.width - 2 * Theme.s2))
                width: Math.min(maxCardW, Math.max(Theme.sp(250), Math.min(Theme.sp(330), maxCardW)))
                height: Math.ceil(agentsCol.implicitHeight) + 2 * Theme.s2
                x: Math.round(Math.max(Theme.s2, Math.min(split.width - width - Theme.s2, anchorPill.x + anchorPill.width / 2 - width / 2)))
                y: Math.round(anchorPill.y + anchorPill.height + Theme.s1)
                property real k: 0
                Behavior on k { NumberAnimation { duration: Theme.quickMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
                Component.onCompleted: k = 1
                opacity: k
                transform: Scale {
                    origin.x: hoverCard.width / 2
                    origin.y: 0
                    xScale: Theme.reduceMotion ? 1 : 0.96 + 0.04 * hoverCard.k
                    yScale: xScale
                }
                MenuSurface { anchors.fill: parent; radius: Theme.r2 }
                FluidHighlight {
                    radius: Theme.r1
                    readonly property Item rows: hoverCard.isAgents ? fanRep : usageRep
                    target: hoverCard.hot >= 0 && hoverCard.hot < rows.count ? rows.itemAt(hoverCard.hot) : null
                }
                Column {
                    id: agentsCol
                    anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; leftMargin: Theme.s3; rightMargin: Theme.s3 }
                    spacing: 0
                    Repeater {
                        id: fanRep
                        model: hoverCard.rows
                        Item {
                            id: fanRow
                            required property var modelData
                            required property int index
                            width: agentsCol.width
                            readonly property real headH: Math.max(Theme.s5, Math.ceil(Math.max(rowLeft.implicitHeight, rowRight.implicitHeight)) + Theme.s1)
                            height: headH + (askLine.visible ? askLine.implicitHeight + Theme.s1 : 0)
                            AskLine {
                                id: askLine
                                visible: !!fanRow.modelData.ask
                                y: fanRow.headH - Theme.s1 / 2
                                x: Theme.sp(14) + Theme.s1 + 2
                                width: fanRow.width - x
                                icon: fanRow.modelData.ask ? fanRow.modelData.ask.icon : ""
                                text: fanRow.modelData.ask ? fanRow.modelData.ask.target : ""
                            }
                            MouseArea {
                                anchors { fill: parent; leftMargin: -Theme.s1; rightMargin: -Theme.s1 }
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onContainsMouseChanged: if (containsMouse) hoverCard.hot = fanRow.index; else if (hoverCard.hot === fanRow.index) hoverCard.hot = -1
                                onClicked: hoverCard.choose(fanRow.modelData)
                            }
                            Accessible.role: Accessible.Button
                            Accessible.name: fanRow.modelData.title + ", " + fanRow.modelData.state + (fanRow.modelData.ask ? ", " + fanRow.modelData.ask.verb + " " + fanRow.modelData.ask.target : "")
                            Accessible.onPressAction: hoverCard.choose(fanRow.modelData)
                            Row {
                                id: rowRight
                                anchors.right: parent.right
                                y: (fanRow.headH - height) / 2
                                spacing: Theme.s1
                                Rectangle {
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: Theme.sp(6); height: width; radius: width / 2
                                    color: fanRow.modelData.tone
                                }
                                Label {
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: fanRow.modelData.state
                                    size: Theme.tFootnote
                                    weight: fanRow.modelData.loud ? Theme.wSemibold : Theme.wMedium
                                    color: fanRow.modelData.loud ? fanRow.modelData.tone : Theme.textSecondary
                                    tabular: true
                                }
                            }
                            Row {
                                id: rowLeft
                                anchors { left: parent.left; right: rowRight.left; rightMargin: Theme.s2 }
                                y: (fanRow.headH - height) / 2
                                spacing: Theme.s1 + 2
                                Item {
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: Theme.sp(14); height: width
                                    Image {
                                        id: rowBrand
                                        anchors.fill: parent
                                        sourceSize: Qt.size(Math.ceil(width * 2), Math.ceil(width * 2))
                                        source: fanRow.modelData.source || ""
                                        visible: status === Image.Ready
                                        smooth: true; mipmap: true
                                    }
                                    Icon {
                                        visible: !rowBrand.visible
                                        anchors.centerIn: parent
                                        name: fanRow.modelData.icon || "robot"
                                        size: Theme.sp(12)
                                        color: Theme.textSecondary
                                    }
                                }
                                Label {
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: Math.max(Theme.sp(40), rowLeft.width - Theme.sp(14) - Theme.s1 - 2)
                                    text: fanRow.modelData.title
                                    size: Theme.tSub
                                    weight: fanRow.modelData.loud ? Theme.wSemibold : Theme.wMedium
                                    color: Theme.textPrimary
                                    elide: Text.ElideRight
                                }
                            }
                        }
                    }
                    Repeater {
                        id: usageRep
                        model: hoverCard.usage.groups
                        Item {
                            id: grp
                            required property var modelData
                            required property int index
                            width: agentsCol.width
                            readonly property real headH: Math.max(Theme.s5, Math.ceil(grpName.implicitHeight) + Theme.s1)
                            readonly property real indent: Theme.sp(14) + Theme.s1 + 2
                            height: headH + lineCol.implicitHeight + Theme.s1
                            MouseArea {
                                anchors { fill: parent; leftMargin: -Theme.s1; rightMargin: -Theme.s1 }
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onContainsMouseChanged: if (containsMouse) hoverCard.hot = grp.index; else if (hoverCard.hot === grp.index) hoverCard.hot = -1
                                onClicked: hoverCard.chooseUsage(grp.modelData)
                            }
                            Accessible.role: Accessible.Button
                            Accessible.name: grp.modelData.name + ": " + grp.modelData.lines.map(l => l.label + " " + (l.tone === "out" ? "out" : l.leftPct + " percent left") + (l.reset ? ", resets in " + l.reset : "")).join("; ")
                            Accessible.onPressAction: hoverCard.chooseUsage(grp.modelData)
                            Row {
                                y: (grp.headH - height) / 2
                                spacing: Theme.s1 + 2
                                Item {
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: Theme.sp(14); height: width
                                    Image {
                                        id: grpBrand
                                        anchors.fill: parent
                                        sourceSize: Qt.size(Math.ceil(width * 2), Math.ceil(width * 2))
                                        source: grp.modelData.brand || ""
                                        visible: status === Image.Ready
                                        smooth: true; mipmap: true
                                    }
                                    Icon {
                                        visible: !grpBrand.visible
                                        anchors.centerIn: parent
                                        name: "timer"
                                        size: Theme.sp(12)
                                        color: Theme.textSecondary
                                    }
                                }
                                Label {
                                    id: grpName
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: Math.min(implicitWidth, grp.width - grp.indent)
                                    text: grp.modelData.name
                                    size: Theme.tSub
                                    weight: grp.modelData.tone !== "" ? Theme.wSemibold : Theme.wMedium
                                    color: Theme.textPrimary
                                    elide: Text.ElideRight
                                }
                            }
                            Column {
                                id: lineCol
                                x: grp.indent
                                y: grp.headH
                                width: grp.width - x
                                spacing: 2
                                Repeater {
                                    model: grp.modelData.lines
                                    Item {
                                        id: ln
                                        required property var modelData
                                        required property int index
                                        width: lineCol.width
                                        height: Math.max(lnLabel.implicitHeight, lnLeft.implicitHeight)
                                        Label {
                                            id: lnLabel
                                            anchors.verticalCenter: parent.verticalCenter
                                            width: Theme.sp(52)
                                            text: ln.modelData.label
                                            size: Theme.tCaption
                                            color: Theme.textTertiary
                                            elide: Text.ElideRight
                                        }
                                        SegmentBar {
                                            anchors.verticalCenter: parent.verticalCenter
                                            x: lnLabel.width + Theme.s1
                                            width: Math.max(Theme.s5, lnLeft.x - x - Theme.s2)
                                            height: 4
                                            value: ln.modelData.left
                                            tone: hoverCard.toneOf(ln.modelData.tone)
                                            delay: (grp.index * 2 + ln.index) * Theme.handoffMs * 2
                                        }
                                        Label {
                                            id: lnLeft
                                            anchors { right: lnBack.left; rightMargin: Theme.s1; verticalCenter: parent.verticalCenter }
                                            width: Theme.sp(54)
                                            horizontalAlignment: Text.AlignRight
                                            text: ln.modelData.tone === "out" ? "Out" : ln.modelData.leftPct + "% left"
                                            size: Theme.tFootnote
                                            weight: ln.modelData.tone !== "" ? Theme.wSemibold : Theme.wMedium
                                            color: ln.modelData.tone === "out" ? Theme.redText : ln.modelData.tone === "near" ? Theme.orange : Theme.textSecondary
                                            tabular: true
                                        }
                                        Label {
                                            id: lnBack
                                            anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                                            width: Theme.sp(26)
                                            horizontalAlignment: Text.AlignRight
                                            text: ln.modelData.reset
                                            size: Theme.tCaption
                                            color: Theme.textTertiary
                                            tabular: true
                                        }
                                    }
                                }
                            }
                        }
                    }
                    Label {
                        visible: hoverCard.more > 0
                        width: parent.width
                        text: "+" + hoverCard.more + " more"
                        size: Theme.tFootnote
                        color: Theme.textSecondary
                        tabular: true
                    }
                }
            }
        }
    }

}
