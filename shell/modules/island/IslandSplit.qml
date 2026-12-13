// The split island (Apple's Dynamic Island: a second live activity leaves
// the island for a bubble of its own). At rest the notch keeps the time and
// the one thing live; everything else that's going on sits beside it in
// small floating capsules, shared out evenly left and right so the notch
// stays the centre:
//
//        ( ▣ ) ( ✳◐ Approval )   [   21:08 ·  live   ]   ( ⟲ 3 )
//
// What gets a capsule: music, stepped aside while dictation, a recording, a
// timer or an update has the island, or handed aside (left: it's yours);
// the agents at work in one; a warning in its tone; the news (updates, idle
// projects), calm; a used-up limit. Two a side at most: a full side stacks
// its outer slot, the real capsule in front and the rest peeking behind,
// taking turns (islandCarousel.arrangeStacks). No "+2" to decode.
//
// A capsule buds from under the island's edge on its own spring (carried by
// the edge, and by the capsules inside it, as they resize), and folds back
// under when the island grows: the grown island holds everything again.
// A capsule whose work blinks out for a moment (T3 between two runs of a
// thread) waits a few seconds before it goes. Settings → Bar & Island →
// Separate pills.
import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Widgets
import qs.config
import qs.components
import qs.components.ui
import qs.services
import Quickshell.Hyprland
import "islandGestures.mjs" as IslandGestures
import "islandCarousel.mjs" as IslandCarousel
import "panelSwipe.mjs" as PanelSwipe
import "hoverCard.mjs" as HoverCard
import "../../services/approvals.mjs" as Ap
import "../../services/switcher.mjs" as SwitchLogic
import "../../services/notchKeys.mjs" as NK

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

    readonly property bool on: (bar && bar.splitOn !== undefined ? bar.splitOn : Settings.islandSplit) && (!bar || bar.activitiesShown !== false)
    readonly property var player: bar.player
    FontMetrics { id: pillMetrics; font.family: Theme.fontText; font.pixelSize: Theme.tBody * Theme.textScale }
    readonly property real ph: Math.max(h - 6, pillMetrics.height + Theme.s2 + 2)
    readonly property real minimumTarget: Theme.s5 + Theme.s4
    readonly property real gap: Theme.s2                    // island to capsule, capsule to capsule (Apple's ~8 pt)

    // ── What's out ──
    readonly property string musicKey: (player ? (player.trackTitle || player.identity || "") : "") + ":" + (Media.playing ? "1" : "0")
    property string musicHiddenKey: ""
    onMusicHiddenKeyChanged: if (musicHiddenKey !== "" && !Media.playing) Media.dismiss()
    onPlayerChanged: if (player) musicHiddenKey = ""
    readonly property bool musicMasked: musicHiddenKey !== "" && musicKey === musicHiddenKey
    readonly property bool musicLive: !!player && Settings.restMedia && !musicMasked && !Media.dismissed && Island.rehearseHiddenMarks.indexOf("music") < 0 && (Media.playing || !bar.mediaPauseStale)
        && (!!bar.mediaAside || ["vox", "meet", "rec", "timer", "update", "shazam"].indexOf(activity) >= 0)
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
    property var askKeys: []
    onAskListChanged: {
        const keys = askList.map(a => String(a.key || ""));
        const grew = IslandCarousel.asksGrew(askKeys, keys);
        askKeys = keys;
        if (askList.length) {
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
    readonly property bool sysPresent: sysMarks.warns
    onSysPresentChanged: if (!sysPresent) sysHidden = ""
    readonly property string sysKey: Alerts.active.map(a => a.id + ":" + a.level).join()
    property string sysHidden: ""
    readonly property bool sysMasked: (sysHidden !== "" && sysKey === sysHidden) || Island.rehearseHiddenMarks.indexOf("sys") >= 0
    readonly property bool sysLive: sysPresent && !sysMasked
    readonly property bool updatesPresent: updatesMarks.news
    onUpdatesPresentChanged: if (!updatesPresent && !(updatesHidden.startsWith("restart:") && Updates.restartPending)) updatesHidden = ""
    Connections { target: Limits; function onNudged() { limitsPill.celebrate(); } }
    Connections {
        target: Updates
        function onRestartPendingChanged() {
            if (!Updates.restartPending && split.updatesHidden.startsWith("restart:")) split.updatesHidden = "";
        }
    }
    readonly property string updatesKey: updatesPill.stateKey === "restart" ? ("restart:" + Updates.restartSummary)
        : updatesPill.stateKey === "updates" ? ("updates:" + Updates.setKey)
        : updatesPill.stateKey === "sweep" ? ("sweep:" + Sweep.compact)
        : updatesPill.stateKey
    property string updatesHidden: ""
    readonly property bool updatesMasked: (updatesHidden !== "" && updatesKey === updatesHidden)
        || Island.rehearseHiddenMarks.indexOf("updates") >= 0 || Island.rehearseHiddenMarks.indexOf("sys") >= 0
    readonly property bool updatesLive: updatesPresent && !updatesMasked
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
    property bool caffeineDismissed: false
    property bool caffeineHidden: !Caffeine.news
    Connections { target: Caffeine; function onOnChanged() { split.caffeineHidden = false; split.caffeineDismissed = false; if (Caffeine.on) caffeineFold.restart(); } }
    Timer { id: caffeineFold; interval: 8000; onTriggered: split.caffeineHidden = true }
    readonly property int hiddenLeft: ((agentsMasked && agentsPresent) || Island.rehearseHiddenMarks.indexOf("agents") >= 0 || Island.rehearseHiddenMarks.indexOf("ask") >= 0 ? 1 : 0)
        + ((musicMasked && !!player) || Island.rehearseHiddenMarks.indexOf("music") >= 0 ? 1 : 0)
    readonly property int hiddenRight: ((limitsMasked && limitList.length > 0) || Island.rehearseHiddenMarks.indexOf("limits") >= 0 ? 1 : 0)
        + ((sysMasked && sysPresent) || Island.rehearseHiddenMarks.indexOf("sys") >= 0 ? 1 : 0)
        + ((updatesMasked && updatesPresent) || Island.rehearseHiddenMarks.indexOf("updates") >= 0 ? 1 : 0)
        + (caffeineDismissed && Caffeine.on ? 1 : 0)
    readonly property int hiddenCount: (limitsMasked && limitList.length > 0 ? 1 : 0)
        + (sysMasked && sysPresent ? 1 : 0)
        + (updatesMasked && updatesPresent ? 1 : 0)
        + (agentsMasked && agentsPresent ? 1 : 0)
        + (musicMasked && !!player ? 1 : 0)
        + (caffeineDismissed && Caffeine.on ? 1 : 0)
    readonly property bool hasHidden: hiddenCount > 0 || Island.rehearseHiddenMarks.length > 0
    function restoreOne(k) {
        if (!k) return false;
        let had = false;
        if (k === "agents" || k === "ask") { had = agentsMasked; agentsHiddenKey = ""; }
        else if (k === "music") { had = musicMasked; musicHiddenKey = ""; }
        else if (k === "limits") { had = limitsMasked; limitsHidden = ""; }
        else if (k === "sys") { had = sysMasked; sysHidden = ""; }
        else if (k === "updates") { had = updatesMasked; updatesHidden = ""; }
        else if (k === "caffeine") { had = caffeineDismissed || caffeineHidden; caffeineDismissed = false; caffeineHidden = false; if (Caffeine.on) caffeineFold.restart(); }
        if (Island.rehearseHiddenMarks.indexOf(k) >= 0) {
            had = true;
            Island.rehearseHiddenMarks = Island.rehearseHiddenMarks.filter(x => x !== k);
        }
        return had;
    }
    function restoreHidden() {
        const had = hasHidden;
        limitsHidden = "";
        sysHidden = "";
        updatesHidden = "";
        agentsHiddenKey = "";
        musicHiddenKey = "";
        if (caffeineDismissed) { caffeineDismissed = false; caffeineHidden = false; if (Caffeine.on) caffeineFold.restart(); }
        if (Island.rehearseHiddenMarks.length) Island.rehearseHiddenMarks = [];
        return had;
    }
    function restoreSide(side) {
        if (side < 0) {
            const had = hiddenLeft > 0;
            agentsHiddenKey = "";
            musicHiddenKey = "";
            if (Island.rehearseHiddenMarks.length)
                Island.rehearseHiddenMarks = Island.rehearseHiddenMarks.filter(k => k !== "agents" && k !== "ask" && k !== "music");
            return had;
        }
        if (side > 0) {
            const had = hiddenRight > 0;
            limitsHidden = "";
            sysHidden = "";
            updatesHidden = "";
            if (caffeineDismissed) { caffeineDismissed = false; caffeineHidden = false; if (Caffeine.on) caffeineFold.restart(); }
            if (Island.rehearseHiddenMarks.length)
                Island.rehearseHiddenMarks = Island.rehearseHiddenMarks.filter(k => k !== "limits" && k !== "sys" && k !== "updates" && k !== "caffeine");
            return had;
        }
        return restoreHidden();
    }
    function iconFor(k) {
        return ({ agents: "robot", music: "music-notes", sys: "warning-circle", updates: "arrow-circle-up", limits: "timer", custom: "sparkle", caffeine: "coffee", calc: "calculator", shelf: "tray", min: "app-window" })[k] || "eye";
    }
    function hiddenItemsFor(side) {
        const keys = [];
        if (side <= 0) {
            if ((agentsMasked && agentsPresent) || Island.rehearseHiddenMarks.indexOf("agents") >= 0 || Island.rehearseHiddenMarks.indexOf("ask") >= 0) keys.push("agents");
            if ((musicMasked && !!player) || Island.rehearseHiddenMarks.indexOf("music") >= 0) keys.push("music");
        }
        if (side >= 0) {
            if ((limitsMasked && limitList.length > 0) || Island.rehearseHiddenMarks.indexOf("limits") >= 0) keys.push("limits");
            if ((sysMasked && sysPresent) || Island.rehearseHiddenMarks.indexOf("sys") >= 0) keys.push("sys");
            if ((updatesMasked && updatesPresent) || Island.rehearseHiddenMarks.indexOf("updates") >= 0) keys.push("updates");
            if (caffeineDismissed && Caffeine.on) keys.push("caffeine");
        }
        return keys.map(k => ({
            key: k,
            title: titleFor(k),
            name: k === "agents" ? "Agents" : titleFor(k),
            state: stateFor(k) || "Hidden",
            icon: iconFor(k),
            source: sourceFor(k),
            tone: pillOf(k) && pillOf(k).toned ? pillOf(k).tone : Theme.textSecondary
        }));
    }
    readonly property var hiddenItemsAll: hiddenItemsFor(0)
    function appTitleFor(t) {
        if (!t) return "Window";
        const cls = t.lastIpcObject ? (t.lastIpcObject.class || "") : "";
        const app = cls ? DesktopEntries.heuristicLookup(cls) : null;
        return app ? app.name : (cls || "Window");
    }
    function closeMinimized(t) {
        if (!t) return;
        const address = "0x" + String(t.address || "").replace(/^0x/, "");
        if (!/^0x[0-9a-f]+$/i.test(address)) return;
        Hyprland.dispatch("hl.dsp.window.close({ window = " + JSON.stringify("address:" + address) + " })");
    }
    readonly property bool askCarousel: agentsPill.shown && shownAskList.length > 1
    readonly property bool usageCarousel: limitsPill.shown && shownLimitList.length > 1
    property var limits: Limits.summarize(null)
    onLimitsNowChanged: if (limitsNow.items.length) limits = limitsNow
    readonly property color limitTint: !limitActive ? Theme.orange : limitActive.tone === "out" ? Theme.red : Theme.orange
    readonly property int hoverStackSide: {
        for (const side of [-1, 0, 1]) {
            const st = arrangement.stacks[side];
            if (st && st.members.length > 1 && pillOf(st.front).shown && pillOf(st.front).hovered) return side;
        }
        return 2;
    }
    property int heldStackSide: 2
    onHoverStackSideChanged: if (hoverStackSide !== 2) heldStackSide = hoverStackSide
    readonly property var heldStack: heldStackSide !== 2 ? (arrangement.stacks[heldStackSide] || null) : null
    readonly property string pillHoverKind: hoverStackSide !== 2 ? "stack"
        : leftBud.visible && leftBud.hovered && hiddenLeft > 0 ? "hidden-left"
        : rightBud.visible && rightBud.hovered && hiddenRight > 0 ? "hidden-right"
        : agentsPill.shown && agentsPill.hovered && agentsSummary.total > 0 ? "agents"
        : limitsPill.shown && limitsPill.hovered && limitActive ? "limits"
        : minPill.shown && minPill.hovered && minimized.length > 0 ? "min"
        : sysPill.shown && sysPill.hovered && Alerts.active.length > 0 ? "sys"
        : updatesPill.shown && updatesPill.hovered && updatesPresent ? "updates"
        : musicPill.shown && musicPill.hovered && !!player ? "music"
        : caffeinePill.shown && caffeinePill.hovered && Caffeine.on ? "caffeine"
        : customPill.shown && customPill.hovered && UserCapsules.items.length > 0 ? "custom"
        : ""
    property var hoverMachine: HoverCard.CLOSED
    readonly property string keptHoverKind: hoverMachine.kept
    readonly property string pinnedHoverKind: hoverMachine.pinned
    readonly property bool cardHovered: !!hoverDetailLoader.item && hoverDetailLoader.item.hovered
    function hoverEvent(event, kind) {
        const r = HoverCard.hoverStep(hoverMachine, event, { pill: pillHoverKind, card: cardHovered, out: hoverCardOut }, kind || "");
        if (r.state.kept !== hoverMachine.kept || r.state.pinned !== hoverMachine.pinned) hoverMachine = r.state;
        if (r.open === "restart") hoverOpenTimer.restart(); else if (r.open === "stop") hoverOpenTimer.stop();
        if (r.grace === "restart") hoverGrace.restart(); else if (r.grace === "stop") hoverGrace.stop();
    }
    Timer { id: hoverOpenTimer; interval: Math.max(80, Settings.hoverDelay); onTriggered: split.hoverEvent("opened") }
    Timer { id: hoverGrace; interval: Theme.hoverLeaveMs; onTriggered: split.hoverEvent("grace") }
    onPillHoverKindChanged: hoverEvent("pill")
    onCardHoveredChanged: hoverEvent("card")
    onAtRestChanged: if (!atRest) closeHoverCard()
    function pinHoverCard(kind) { hoverEvent("pin", kind); }
    function closeHoverCard() { hoverEvent("close"); }
    readonly property bool railKeys: Island.railScreen !== "" && Island.railScreen === bar.screenName && pinnedHoverKind !== ""
    function railKindsNow() {
        const live = ["agents", "music", "min", "limits", "caffeine", "sys", "updates", "custom", "hidden-left", "hidden-right"].filter(k => hoverKindValid(k));
        return NK.railKinds(live, agentsStatus === "needs");
    }
    function railStep(delta) {
        const next = NK.railStep(railKindsNow(), pinnedHoverKind, delta);
        if (next !== "" && next !== pinnedHoverKind) pinHoverCard(next);
    }
    onPinnedHoverKindChanged: if (pinnedHoverKind === "" && Island.railScreen === bar.screenName) Island.railScreen = ""
    Connections {
        target: Island
        function onRailRequested(screenName) {
            if (Island.railAnswer !== "" || !split.on || !split.atRest) return;
            if (screenName !== "" && screenName !== split.bar.screenName) return;
            const kinds = split.railKindsNow();
            if (!kinds.length) return;
            if (split.pinnedHoverKind !== kinds[0]) split.pinHoverCard(kinds[0]);
            Island.railAnswer = kinds[0];
            Island.railScreen = split.bar.screenName;
        }
        function onRailReleased() { if (Island.railScreen === split.bar.screenName) split.closeHoverCard(); }
    }
    function askOf(sess) {
        const r = sess && sess.pane && sess.pane.raw ? sess.pane.raw : null;
        const hook = r ? Kittymux.askFor(r) : null;
        const req = sess && sess.t3 ? sess.t3.request : null;
        const a = hook ? Ap.parse({ what: hook.what, tool: hook.tool })
            : req && req.prompt ? Ap.parse({ prompt: req.prompt, kind: req.kind })
            : r && Kittymux.canAnswer(r) ? Ap.parse({ what: r.question }) : null;
        return a && a.target ? a : null;
    }
    function hoverKindValid(k) {
        if (k === "hidden-left") return hiddenLeft > 0 && leftBud.visible;
        if (k === "hidden-right") return hiddenRight > 0 && rightBud.visible;
        if (k === "stack") return !!heldStack && heldStack.members.length > 1;
        if (k === "agents") return agentsPill.shown && agentsSummary.total > 0;
        if (k === "limits") return limitsPill.shown && !!limitActive;
        if (k === "min") return minPill.shown && minimized.length > 0;
        if (k === "sys") return sysPill.shown && Alerts.active.length > 0;
        if (k === "updates") return updatesPill.shown && updatesPresent;
        if (k === "music") return musicPill.shown && !!player;
        if (k === "caffeine") return caffeinePill.shown && Caffeine.on;
        if (k === "custom") return customPill.shown && UserCapsules.items.length > 0;
        return false;
    }
    readonly property string activeHoverKind: (Island.rehearseHover === "agents" || Island.rehearseHover === "ask") && agentsPill.shown && agentsSummary.total > 0 ? "agents"
        : Island.rehearseHover === "limits" && limitsPill.shown && limitActive ? "limits"
        : Island.rehearseHover === "music" && musicPill.shown && player ? "music"
        : pinnedHoverKind !== "" && hoverKindValid(pinnedHoverKind) ? pinnedHoverKind
        : keptHoverKind !== "" && hoverKindValid(keptHoverKind) ? keptHoverKind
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
    onUpdatesLiveChanged: if (!updatesLive && !updatesMasked) updatesLinger.restart(); else if (updatesMasked) updatesLinger.stop()
    onLimitsLiveChanged: if (!limitsLive && !limitsMasked) limitsLinger.restart(); else if (limitsMasked) limitsLinger.stop()
    Timer { id: agentsLinger; interval: 3000 }
    Timer { id: sysLinger; interval: 2000 }
    Timer { id: updatesLinger; interval: 2000 }
    Timer { id: limitsLinger; interval: 2000 }
    readonly property var demand: ({
        music: on && musicLive,
        min: on && minimized.length > 0,
        agents: on && !agentsMasked && (agentsLive || agentsLinger.running),
        sys: on && !sysMasked && (sysLive || sysLinger.running),
        updates: on && !updatesMasked && (updatesLive || updatesLinger.running),
        limits: on && !limitsMasked && (limitsLive || limitsLinger.running),
        custom: on && UserCapsules.latest !== null,
        caffeine: on && Caffeine.on && !caffeineHidden,
        calc: on && !!Island.calcPin,
        shelf: on && Island.shelfFiles.length > 0 && Island.shelfOpenOn !== split.bar.screenName
    })

    // ── Who sits where ──
    // Fixed lanes, nearest the notch first: left is what you run, right is
    // what the system tells you. A lane never depends on what came first.
    readonly property var order: ["agents", "music", "calc", "shelf", "sys", "updates", "limits", "custom", "caffeine", "min"]
    // Windows tucked away with Super+O (special:minimized): a capsule of their
    // icons, each one a way back. Without it they were nowhere to be seen.
    property var minimized: Switcher.minimized
    readonly property var minOrder: Switcher.minMeta
    readonly property var orderedMinimized: {
        if (!minimized.length || !minOrder.length) return minimized;
        const rank = {};
        for (let i = 0; i < minOrder.length; i++) {
            const addr = String(minOrder[i].address || "").replace(/^0x/, "").toLowerCase();
            if (addr) rank[addr] = i;
        }
        return minimized.slice().sort((a, b) => {
            const ka = String(a.address || "").replace(/^0x/, "").toLowerCase();
            const kb = String(b.address || "").replace(/^0x/, "").toLowerCase();
            const ra = rank[ka] !== undefined ? rank[ka] : 9999;
            const rb = rank[kb] !== undefined ? rank[kb] : 9999;
            return ra - rb;
        });
    }
    function minMetaFor(t) {
        if (!t || !minOrder.length) return null;
        const k = String(t.address || "").replace(/^0x/, "").toLowerCase();
        return minOrder.find(x => String(x.address || "").replace(/^0x/, "").toLowerCase() === k) || null;
    }
    // Onto the workspace you're on, focused (what Super+Shift+O does for the last one).
    function bringBack(t) {
        if (!t) return;
        const address = "0x" + String(t.address || "").replace(/^0x/, "");
        if (!/^0x[0-9a-f]+$/i.test(address)) return;
        Island.closeSpecial();
        const candidates = [bar && bar.screenWs ? bar.screenWs.id : 0, Hyprland.focusedWorkspace ? Hyprland.focusedWorkspace.id : 0, 1];
        const ws = candidates.map(Number).find(n => Number.isInteger(n) && n > 0 && n <= 2147483647);
        Hyprland.dispatch("hl.dsp.window.move({ window = " + JSON.stringify("address:" + address) + ", workspace = " + ws + " })");
        Hyprland.dispatch("hl.dsp.focus({ window = " + JSON.stringify("address:" + address) + " })");
    }
    function bringBackAll() {
        const list = minimized.slice();
        if (!list.length) return;
        const candidates = [bar && bar.screenWs ? bar.screenWs.id : 0, Hyprland.focusedWorkspace ? Hyprland.focusedWorkspace.id : 0, 1];
        Switcher.restoreMany(list, candidates.map(Number).find(n => Number.isInteger(n) && n > 0 && n <= 2147483647));
    }
    function showAllMinimized() {
        closeHoverCard();
        Switcher.beginMinimized();
    }
    readonly property var sideOf: ({ music: -1, calc: -1, shelf: -1, agents: -1, min: -1, sys: 1, updates: 1, limits: 1, custom: 1, caffeine: 1 })
    function pillOf(k) { return ({ music: musicPill, calc: calcPill, shelf: shelfPill, agents: agentsPill, sys: sysPill, updates: updatesPill, limits: limitsPill, custom: customPill, caffeine: caffeinePill, min: minPill })[k]; }

    // Never from the pointer: what shows mustn't change as you come near it.
    readonly property int marks: Island.rehearseHover === "held" ? 8 : 4
    readonly property int perSide: Math.max(1, Math.floor(marks / 2))
    readonly property var activeKeys: order.filter(k => demand[k])
    readonly property var urgentKeys: {
        const urgent = [];
        if (Alerts.active.length) urgent.push("sys");
        if (agentsStatus === "needs" || agentsStatus === "error") urgent.push("agents");
        return urgent;
    }
    readonly property var priorityKeys: urgentKeys.filter(k => demand[k]).concat(activeKeys.filter(k => !urgentKeys.includes(k)))
    readonly property real leftRoom: Math.max(0, leftEdge - Theme.s2)
    readonly property real rightRoom: Math.max(0, width - rightEdge - Theme.s2)
    readonly property int leftSlots: Math.floor(leftRoom / (minimumTarget + gap))
    readonly property int rightSlots: Math.floor(rightRoom / (minimumTarget + gap))
    property var stackFronts: ({})
    readonly property var arrangement: IslandCarousel.arrangeStacks(priorityKeys, sideOf, leftSlots, rightSlots, perSide, stackFronts)
    function stackOf(k) { return IslandCarousel.stackOf(arrangement, k); }
    property var seenKeys: []
    onArrangementChanged: Qt.callLater(frontNewcomers)
    function frontNewcomers() {
        const fresh = activeKeys.filter(k => seenKeys.indexOf(k) < 0);
        seenKeys = activeKeys.slice();
        let fronts = null;
        for (const k of fresh) {
            const st = stackOf(k);
            if (!st || st.front === k) continue;
            if (!fronts) { fronts = {}; for (const f of Object.keys(stackFronts)) fronts[f] = stackFronts[f]; }
            fronts[st.side] = k;
        }
        if (fronts) stackFronts = fronts;
    }
    function stepStack(side, delta) {
        const st = arrangement.stacks[side];
        if (!st || st.members.length < 2) return false;
        const fronts = {};
        for (const k of Object.keys(stackFronts)) fronts[k] = stackFronts[k];
        fronts[side] = IslandCarousel.nextFront(st.members, st.front, delta);
        stackFronts = fronts;
        return true;
    }
    readonly property bool stackTurns: IslandCarousel.stackTurns({ on: on, atRest: atRest, hovered: hovered, card: hoverCardOut,
        locked: Saver.locked, off: Saver.screensOff, saver: Saver.showing, reduceMotion: Theme.reduceMotion, rehearsing: Island.rehearseHover !== "" })
    component StackTurn: Timer {
        required property int side
        readonly property var stack: split.arrangement.stacks[side] || null
        readonly property string front: stack ? stack.front : ""
        interval: IslandCarousel.stackDwell(front, split.urgentKeys)
        running: !!stack && stack.members.length > 1 && split.stackTurns
        repeat: true
        onFrontChanged: if (running) restart()
        onTriggered: split.stepStack(side, 1)
    }
    StackTurn { side: -1 }
    StackTurn { side: 0 }
    StackTurn { side: 1 }
    function placement(k) {
        const lane = arrangement.sides[k];
        if (lane !== undefined) return lane;
        const st = stackOf(k);
        if (st) return pillOf(k).out ? st.side : undefined;
        // A departing activity can animate in its old lane only while a
        // complete target still fits there. New activity owns the space.
        const previous = sideOf[k];
        if (demand[k] || !previous || !pillOf(k).out) return undefined;
        const capacity = Math.min(perSide, previous < 0 ? leftSlots : rightSlots);
        const occupied = Object.values(arrangement.sides).filter(s => s === previous).length;
        const earlier = order.slice(0, order.indexOf(k)).filter(other => !demand[other] && sideOf[other] === previous && pillOf(other).out && !stackOf(other)).length;
        return occupied + earlier < capacity ? previous : undefined;
    }
    function fromOf(k) {
        const side = placement(k);
        if (!side) return width / 2;
        let x = side > 0 ? rightEdge : leftEdge;
        const st = arrangement.stacks[side];
        const inStack = !!st && st.members.indexOf(k) >= 0;
        const at = order.indexOf(k);
        for (const other of order) {
            if (other === k || placement(other) !== side) continue;
            if (st && st.members.indexOf(other) >= 0) continue;
            if (!inStack && order.indexOf(other) > at) continue;
            x += side * pillOf(other).room;
        }
        return x;
    }
    function spaceFor(k) {
        const side = placement(k);
        if (side === 0) return Math.max(1, width - 2 * Theme.s2);
        if (!side) return minimumTarget + gap;
        const st = arrangement.stacks[side];
        let count = st ? 1 : 0;
        for (const other of order) {
            if (placement(other) !== side || (st && st.members.indexOf(other) >= 0)) continue;
            if (arrangement.sides[other] !== undefined || pillOf(other).out) count++;
        }
        return (side < 0 ? leftRoom : rightRoom) / Math.max(1, count);
    }
    function labelFor(k) {
        if (k === "agents") {
            const a = agentsSummary;
            const state = a.status === "needs" ? (a.needs > 1 ? a.needs + " need you" : "one needs you")
                : a.status === "error" ? "one failed" : a.status === "working" ? "working" : a.status === "done" ? "done" : "";
            return "Agents, " + a.total + (state ? ", " + state : "");
        }
        if (k === "sys" && Alerts.active.length) return "Warning, " + Alerts.active[0].title;
        return ({ask: "Needs you", fail: "Failed agent", music: "Now Playing", sys: "System status", updates: "Updates", limits: "Usage limits", custom: "Status", caffeine: "Caffeine", calc: "Pinned result", shelf: "Kept files", min: "Restore minimized window"})[k] || k;
    }
    function glyphFor(k) {
        if (k === "sys" && Alerts.active.length) return Alerts.active[0].glyph;
        if (k === "updates" && !Updates.fresh && !Updates.running && Sweep.fresh) return "\u{f00e2}";
        if (k === "updates" && !Updates.fresh && !Updates.running && !Sweep.fresh && Updates.restartPending) return "\u{f0709}";
        return ({ask: "\u{f0026}", fail: "\u{f0029}", music: "\u{f0387}", agents: "\u{f06a9}", sys: "\u{f0026}", updates: "\u{f06b0}", limits: "\u{f0873}", custom: UserCapsules.latest && UserCapsules.latest.glyph ? UserCapsules.latest.glyph : "\u{f0765}", caffeine: "\u{f0176}", min: "\u{f05b6}"})[k] || "";
    }
    function budEdge(side) {
        let x = side > 0 ? rightEdge : leftEdge;
        const seen = {};
        for (const k of order) {
            if (placement(k) !== side) continue;
            const st = stackOf(k);
            if (st) {
                if (seen[st.side]) continue;
                seen[st.side] = true;
                x += side * pillOf(st.front).room;
            } else {
                x += side * pillOf(k).room;
            }
        }
        return x;
    }
    readonly property bool hovered: pills.some(p => p.enabled && p.hovered) || leftBud.hovered || rightBud.hovered
    readonly property Item leftBudTarget: leftBud.visible && leftBud.enabled ? leftBud.inputTarget : null
    readonly property Item rightBudTarget: rightBud.visible && rightBud.enabled ? rightBud.inputTarget : null
    Component.onCompleted: { seenKeys = activeKeys.slice(); hoverFade = hoverCardShown ? 1 : 0; t3FinishedWas = T3Code.finished; agentsDoneWas = agentsDone.length; if (limitsNow.items.length) limits = limitsNow; }

    // What waits on you, by capsule: the light goes on what's asking
    // (IslandBar keeps its own rim for what's still in the island).
    readonly property bool agentsNeed: Agents.tally.needs > 0
    readonly property bool agentsHold: agentsPill.shown || (on && agentsMasked)
    // For the window's input mask (IslandBar): what's out takes clicks.
    readonly property var pills: [agentsPill, musicPill, calcPill, shelfPill, sysPill, updatesPill, limitsPill, customPill, caffeinePill, minPill]
    // Is this point (in this item's coordinates) on a capsule, or within
    // `margin` of one? A capsule is its own target: the island does not take
    // a pointer that is on its way to one for a pointer reaching the island.
    function hitAt(x, y, margin) {
        const m = margin || 0;
        for (const p of pills)
            if (p.visible && p.enabled && x >= p.x - m && x <= p.x + p.width + m && y >= p.y - m && y <= p.y + p.height + m) return true;
        for (const b of [leftBud, rightBud])
            if (b.visible && b.enabled && x >= b.x - m && x <= b.x + b.width + m && y >= b.y - m && y <= b.y + b.height + m) return true;
        return false;
    }

    function cardAt(x, y) {
        const c = hoverCardItem;
        return !!c && hoverCardShown && x >= c.x && x <= c.x + c.width && y >= c.y && y <= c.y + c.height;
    }
    function laneAt(x, margin) {
        for (const p of pills)
            if (p.visible && p.enabled && !p.belowNotch && x >= p.x - margin && x <= p.x + p.width + margin) return true;
        return false;
    }

    HiddenBud {
        id: leftBud
        z: -1
        side: -1
        count: split.hiddenLeft
        armed: (split.bar.near || split.bar.hovered || split.hovered || split.hoverCardOut) && split.atRest
        edgeX: split.budEdge(-1)
        ph: split.ph
        maxW: split.width
        y: split.topY + Math.round((split.h - height) / 2)
        onRestore: {
            const list = split.hiddenItemsFor(-1);
            if (list.length) split.restoreOne(list[list.length - 1].key);
        }
        onClicked: {
            const list = split.hiddenItemsFor(-1);
            if (list.length === 1) split.restoreOne(list[0].key);
            else if (list.length > 1) split.pinHoverCard("hidden-left");
        }
    }
    HiddenBud {
        id: rightBud
        z: -1
        side: 1
        count: split.hiddenRight
        armed: (split.bar.near || split.bar.hovered || split.hovered || split.hoverCardOut) && split.atRest
        edgeX: split.budEdge(1)
        ph: split.ph
        maxW: split.width
        y: split.topY + Math.round((split.h - height) / 2)
        onRestore: {
            const list = split.hiddenItemsFor(1);
            if (list.length) split.restoreOne(list[list.length - 1].key);
        }
        onClicked: {
            const list = split.hiddenItemsFor(1);
            if (list.length === 1) split.restoreOne(list[0].key);
            else if (list.length > 1) split.pinHoverCard("hidden-right");
        }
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
            if (name === "calc") Island.prefill = "= ";
            if (panel) Island.open(panel, split.bar.screenName, how);
        }
        function activate(how = "pointer") {
            if (name === "limits") {
                if (split.limitActive && split.limitActive.id) Limits.usageTab = split.limitActive.id;
                Island.open("usage", split.bar.screenName, how);
            } else if (name === "custom") UserCapsules.activate();
            else if (name === "caffeine") Notifs.openControls("", how, split.bar.screenName);
            else if (name === "calc") split.copyCalc();
            else if (name === "shelf") Island.shelfShow(split.bar.screenName);
            else if (panel) openPanel(how);
            else if (name === "min") {
                if (split.minimized.length === 1) split.bringBack(split.minimized[0]);
                else split.pinHoverCard("min");
            }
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
        readonly property var stack: split.stackOf(name)
        readonly property bool stacked: !!stack && stack.members.length > 1
        readonly property bool stackFront: stacked && stack.front === name
        readonly property int stackDepth: stackFront ? Math.min(2, stack.members.length - 1) : 0
        readonly property bool cycles: carousel || stacked
        function step(delta) {
            if (stacked) split.stepStack(stack.side, delta);
            else if (carousel) stepped(delta);
        }
        z: stackFront ? 2 : stacked ? 1 : 0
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
        // From 60 % tucked behind the edge; a stack's cards turn in place.
        readonly property real off: stacked ? pillGap : -w * 0.6 + (w * 0.6 + pillGap) * progress
        x: (belowNotch ? (split.width - w) / 2 : side > 0 ? from + off : from - off - w) + swipeX.value
        readonly property real pullLine: Theme.swipeThreshold * 0.8
        readonly property real pullP: Math.max(0, Math.min(1, pull.value / pullLine))
        readonly property bool pullArmed: pullDrag.active && pull.value >= pullLine
        property bool dismissible: false
        property bool carousel: false
        property bool hasAlt: false
        property bool mergeable: false
        signal dismissed()
        signal stepped(int delta)
        signal altActivated()
        signal merged()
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
            enabled: pill.enabled && (pill.panel !== "" || pill.dismissible || pill.cycles || pill.mergeable)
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
                if (!pill.enabled || !split.atRest) {
                    pull.target = 0;
                    swipeX.target = 0;
                    return;
                }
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
                    carousel: pill.cycles,
                    mergeable: pill.mergeable,
                    swipeThreshold: Theme.swipeThreshold,
                    swipeFlick: Theme.swipeFlick
                });
                pull.velocity = Theme.reduceMotion ? 0 : vy;
                pull.target = outcome === "dismissUp" ? -Theme.swipeThreshold * 1.4 : 0;
                swipeX.velocity = Theme.reduceMotion ? 0 : vx;
                swipeX.target = outcome === "dismiss" ? -Theme.swipeThreshold * 1.4 : 0;
                if (outcome === "next") {
                    Qt.callLater(() => { if (ended === gesture && pill.enabled && split.atRest && !active) pill.step(1); });
                    return;
                }
                if (outcome === "prev") {
                    Qt.callLater(() => { if (ended === gesture && pill.enabled && split.atRest && !active) pill.step(-1); });
                    return;
                }
                if (outcome === "merge") {
                    Qt.callLater(() => { if (ended === gesture && pill.enabled && split.atRest && !active) pill.merged(); });
                    return;
                }
                if (outcome === "dismiss" || outcome === "dismissUp") {
                    Qt.callLater(() => { if (ended === gesture && pill.enabled && split.atRest && !active) pill.dismissed(); });
                    return;
                }
                if (outcome === "open" && pill.panel !== "") Qt.callLater(() => {
                    if (ended === gesture && pill.enabled && split.atRest && !active) pill.openPanel();
                });
            }
            onTranslationChanged: {
                if (!active) return;
                rawX = translation.x;
                rawY = translation.y;
                axis = IslandGestures.lockAxis(rawX, rawY, axis, 6);
                if (axis === "x") {
                    const dx = grabX + rawX;
                    swipeX.snap(dx <= 0 ? ((pill.dismissible || pill.mergeable) && !pill.cycles ? dx : -Theme.swipeDamp(-dx) * (pill.cycles ? 0.65 : 0.25)) : Theme.swipeDamp(dx) * (pill.cycles ? 0.65 : 0.25));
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
        readonly property bool interactiveTarget: shown && w >= split.minimumTarget - 0.5 && progress >= 0.995
        property bool interactive: interactiveTarget
        onInteractiveTargetChanged: Qt.callLater(() => { if (pill) pill.interactive = pill.interactiveTarget; })
        enabled: interactive
        activeFocusOnTab: enabled
        Accessible.role: Accessible.Button
        Accessible.name: split.labelFor(name)
        Accessible.onPressAction: activate()
        Keys.onReturnPressed: activate("key")
        Keys.onEnterPressed: activate("key")
        Keys.onSpacePressed: activate("key")
        Keys.onLeftPressed: e => { e.accepted = cycles; if (cycles) step(-1); }
        Keys.onRightPressed: e => { e.accepted = cycles; if (cycles) step(1); }
        // Vertical slop adds a dense-desktop target without increasing the
        // painted capsule. Horizontal targets keep their allocated lanes.
        Item {
            id: hitTarget
            width: pill.width
            height: Math.max(split.minimumTarget, pill.height)
            y: Math.max(-pill.y, (pill.height - height) / 2)
        }
        HoverHandler { id: pillHover; parent: hitTarget; cursorShape: Qt.PointingHandCursor }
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
        MouseArea {
            parent: hitTarget
            anchors.fill: parent
            enabled: pill.enabled && pill.cycles
            acceptedButtons: Qt.NoButton
            hoverEnabled: false
            property real sum: 0
            onEnabledChanged: if (!enabled) sum = 0
            onWheel: wheel => {
                if (wheelRest.running) { wheel.accepted = true; return; }
                const px = wheel.pixelDelta, ad = wheel.angleDelta;
                const devType = wheel.device ? wheel.device.type : 0;
                const phased = wheel.phase !== Qt.NoScrollPhase;
                const touch = PanelSwipe.isTouchpadWheel(devType, px.y, px.x, wheel.phase, ad.y, ad.x);
                const nat = touch ? SessionState.trackpadNatural : SessionState.mouseNatural;
                const dx = touch ? (phased ? px.x * 3 : (px.x ? px.x * 3 : ad.x)) : ad.x;
                const dy = touch ? (phased ? px.y * 3 : (px.y ? px.y * 3 : ad.y)) : ad.y;
                const raw = Math.abs(dx) > Math.abs(dy) ? dx : -dy;
                sum += (wheel.inverted || nat ? -1 : 1) * raw;
                wheel.accepted = true;
                if (Math.abs(sum) < 120) return;
                pill.step(sum > 0 ? 1 : -1);
                sum = 0;
                wheelRest.restart();
            }
        }
        Timer { id: wheelRest; interval: 280 }
        FocusRing { cornerRadius: Math.min(split.ph * 0.42, Theme.r3) }
        readonly property real fade: stacked ? Math.max(0, Math.min(1, shown ? (sv.value - 0.3) / 0.7 : (sv.value - 0.55) / 0.45))
                                             : Math.min(1, sv.value * 2)
        opacity: fade * (1 - Math.min(0.65, Math.max(0, -swipeX.value) / (Theme.swipeThreshold * 1.6))) * (1 - Math.min(0.65, Math.max(0, -pull.value) / (Theme.swipeThreshold * 1.4)))
        scale: 0.86 + 0.14 * sv.value
        transformOrigin: side > 0 ? Item.Left : Item.Right

        Repeater {
            model: pill.stackDepth
            SquirclePill {
                required property int index
                readonly property int depth: index + 1
                z: -1 - index
                x: -4 + pill.w * 0.07 * depth
                y: -4 + 3 * depth
                width: pill.w * (1 - 0.14 * depth) + 8
                height: split.ph + 8
                spread: 4
                radius: Math.min(split.ph * 0.42, Theme.r3)
                fill: Qt.alpha(Theme.glassIsland, 0.62 - 0.2 * depth)
                opacity: Math.max(0, Math.min(1, (pill.progress - 0.5) / 0.5))
            }
        }
        Row {
            visible: pill.stackFront && pill.stack.members.length > 2 && !pill.compact
            z: 3
            anchors.horizontalCenter: parent.horizontalCenter
            y: split.ph - 4
            spacing: 2
            Repeater {
                model: pill.stackFront ? Math.min(4, pill.stack.members.length) : 0
                Rectangle {
                    required property int index
                    width: 2.5; height: 2.5; radius: 1.25
                    color: Qt.rgba(1, 1, 1, index === Math.min(3, pill.stack.index) ? 0.55 : 0.2)
                }
            }
        }
        SquirclePill {
            visible: !pill.bare
            anchors { fill: parent; margins: -4 }
            spread: 4
            radius: Math.min(split.ph * 0.42, Theme.r3)
            fill: Theme.glassIsland
            tone: pill.toned ? pill.tone : pill.flash > 0.01 ? Theme.green : "transparent"
            aura: Math.max(pill.toned && pill.attention ? 1 : 0, pill.flash)
            edgeBoost: pill.pullArmed ? 1.0 : pill.pullP * 0.7
            Behavior on aura { enabled: pill.flash < 0.01; NumberAnimation { duration: Theme.enterMs; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeOut } }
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
            text: split.glyphFor(pill.name)
            font.family: Theme.fontGlyph
            font.pixelSize: Theme.tSub * Theme.textScale
            font.weight: Theme.wSemibold
            color: pill.toned ? pill.tone : Theme.textPrimary
          }
        }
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
        mergeable: !!split.bar.canAttachMedia
        onMerged: if (split.bar.attachMedia) split.bar.attachMedia()
        onDismissed: { split.musicHiddenKey = split.musicKey; }
        onAltActivated: { if (split.player) split.player.togglePlaying(); }
        stateKey: (split.player ? (split.player.trackTitle || "") : "") + ":" + (Media.playing ? "1" : "0")
        readonly property var calm: IslandCarousel.calmTone(Media.artColor.r, Media.artColor.g, Media.artColor.b)
        tone: Media.playing ? Qt.rgba(calm.r, calm.g, calm.b, calm.a) : "transparent"
        attention: false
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
                    color: Qt.rgba(musicPill.calm.r, musicPill.calm.g, musicPill.calm.b, 0.22)
                }
                ClippingRectangle {
                    anchors.fill: parent
                    radius: Theme.r1 - 3
                    color: Theme.wash(2)
                    ArtImage { anchors.fill: parent; source: split.player ? (split.player.trackArtUrl || "") : ""; px: 36; player: split.player; frame: MediaFrame }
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
                        border.color: Media.playing ? Qt.rgba(musicPill.calm.r, musicPill.calm.g, musicPill.calm.b, 0.5) : Theme.edge(1)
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
        attention: split.agentsStatus === "needs" || split.agentsStatus === "error"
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

    // ── A warning (amber, red); the news beside it is calm ──
    Pill {
        id: sysPill
        name: "sys"
        stateKey: Alerts.active.length ? Alerts.active[0].level + Alerts.active[0].id : ""
        panel: "system"
        tone: Alerts.active.length ? (Alerts.active[0].level === "crit" ? Theme.red : Theme.orange) : "transparent"
        attention: Alerts.active.length > 0
        dismissible: true
        onDismissed: { split.sysHidden = split.sysKey; sysLinger.stop(); }
        SysMarks {
            id: sysMarks
            bar: split.bar
            interactive: false
            showLimit: false
            showUpdates: false
            suppressTip: true
        }
    }

    Pill {
        id: updatesPill
        name: "updates"
        stateKey: Updates.running ? "run" : Updates.fresh ? "updates" : Sweep.fresh ? "sweep" : Updates.restartPending ? "restart" : ""
        panel: Updates.fresh || Updates.running ? "updates" : Sweep.fresh ? "sweep" : "updates"
        dismissible: true
        onDismissed: { split.updatesHidden = split.updatesKey; updatesLinger.stop(); }
        SysMarks {
            id: updatesMarks
            bar: split.bar
            interactive: false
            showLimit: false
            showWarn: false
            suppressTip: true
            quiet: split.activity !== "" && split.activity !== "media"
            yieldRestart: split.sysLive || split.limitsLive
            updateOffStage: Updates.running && split.activity !== "update"
        }
    }

    Pill {
        id: caffeinePill
        name: "caffeine"
        dismissible: true
        hasAlt: true
        stateKey: String(Caffeine.until)
        onDismissed: { split.caffeineDismissed = true; split.caffeineHidden = true; caffeineFold.stop(); }
        onAltActivated: Caffeine.stop()
        Icon {
            name: "coffee"
            size: Theme.sp(Theme.tSub)
            active: true
            color: Qt.alpha(Theme.yellow, 0.9)
        }
        Accessible.name: "Caffeine on, " + Caffeine.endsText
    }
    function copyCalc() {
        const pin = Island.calcPin;
        if (!pin) return;
        Clipboard.copyText(String(pin.value).replace(/,(?=\d{3})/g, ""));
        Moments.show({ kind: "copied", glyph: "copy", label: "Copied", value: String(pin.value), ring: -1, tone: Theme.textPrimary }, Theme.copiedMs);
    }
    Pill {
        id: calcPill
        name: "calc"
        panel: "launcher"
        dismissible: true
        stateKey: Island.calcPin ? Island.calcPin.expr + "=" + Island.calcPin.value : ""
        onDismissed: Island.calcPin = null
        Row {
            spacing: Theme.s1
            Label {
                anchors.verticalCenter: parent.verticalCenter
                text: "="
                size: Theme.tFootnote; weight: Theme.wMedium
                color: Theme.textTertiary
                rounded: true
            }
            Label {
                anchors.verticalCenter: parent.verticalCenter
                width: Math.min(implicitWidth, Theme.sp(140))
                elide: Text.ElideRight
                text: Island.calcPin ? Island.calcPin.value : ""
                size: Theme.tFootnote; weight: Theme.wMedium
                rounded: true
                tabular: true
            }
        }
        Accessible.name: Island.calcPin ? "Pinned result " + Island.calcPin.value + ", from " + Island.calcPin.expr : ""
    }
    Pill {
        id: shelfPill
        name: "shelf"
        dismissible: true
        stateKey: String(Island.shelfFiles.length)
        onDismissed: Island.shelfClear()
        Row {
            spacing: Theme.s1
            Icon {
                anchors.verticalCenter: parent.verticalCenter
                name: "tray"
                size: Theme.sp(Theme.tSub)
                color: Theme.textSecondary
            }
            Label {
                anchors.verticalCenter: parent.verticalCenter
                text: String(Island.shelfFiles.length)
                size: Theme.tFootnote; weight: Theme.wMedium
                tabular: true
            }
        }
        Accessible.name: Island.shelfFiles.length === 1 ? "1 kept file" : Island.shelfFiles.length + " kept files"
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
                visible: !!UserCapsules.latest && !!UserCapsules.latest.glyph
                anchors.verticalCenter: parent.verticalCenter
                textFormat: Text.PlainText
                text: UserCapsules.latest ? UserCapsules.latest.glyph || "" : ""
                font.family: Theme.fontGlyph; font.pixelSize: Theme.sp(Theme.glyphS)
                color: Theme.textSecondary
            }
            Label {
                anchors.verticalCenter: parent.verticalCenter
                text: UserCapsules.latest ? UserCapsules.latest.text : ""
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
            spacing: split.minimized.length > 3 ? -4 : 6
            Repeater {
                model: split.orderedMinimized.slice(0, 3)
                delegate: Item {
                    id: mw
                    required property var modelData
                    required property int index
                    readonly property string cls: modelData.lastIpcObject ? (modelData.lastIpcObject.class || "") : ""
                    width: 18; height: 18
                    z: 3 - index
                    anchors.verticalCenter: parent ? parent.verticalCenter : undefined
                    Rectangle {
                        visible: split.minimized.length > 3
                        anchors.fill: parent; radius: width / 2
                        color: Theme.chip
                        border.width: 1; border.color: Theme.edge(1)
                    }
                    Icon {
                        visible: mwImg.status !== Image.Ready
                        anchors.centerIn: parent
                        name: "app-window"
                        size: split.minimized.length > 3 ? Theme.sp(Theme.tCaption) : Theme.sp(Theme.tBody)
                        color: Theme.textSecondary
                    }
                    Image {
                        id: mwImg
                        anchors.centerIn: parent
                        width: split.minimized.length > 3 ? 13 : 18
                        height: width
                        source: mw.cls ? NotifAdapters.iconForApp(mw.cls) : ""
                        sourceSize: Qt.size(36, 36)
                        asynchronous: true
                        opacity: mwHover.hovered ? 1 : 0.88
                    }
                    HoverHandler { id: mwHover; enabled: parent.enabled; margin: 3; cursorShape: Qt.PointingHandCursor }
                    TapHandler { gesturePolicy: TapHandler.WithinBounds; onTapped: split.bringBack(mw.modelData) }
                    Accessible.role: Accessible.Button
                    Accessible.name: "Bring back " + (mw.modelData.title || mw.cls)
                    Accessible.onPressAction: split.bringBack(mw.modelData)
                }
            }
            Item {
                visible: split.minimized.length > 3
                anchors.verticalCenter: parent.verticalCenter
                width: Theme.s3
                height: 18
                Rectangle {
                    anchors.centerIn: parent
                    width: Theme.sp(4); height: width; radius: width / 2
                    color: Qt.alpha(Theme.textSecondary, 0.75)
                }
                HoverHandler { id: moreHover; enabled: parent.enabled; cursorShape: Qt.PointingHandCursor }
                TapHandler { gesturePolicy: TapHandler.WithinBounds; onTapped: split.showAllMinimized() }
                Accessible.role: Accessible.Button
                Accessible.name: "Show all " + split.minimized.length + " minimized windows"
                Accessible.onPressAction: split.showAllMinimized()
            }
        }
    }

    function stateFor(k) {
        if (k === "agents") { const a = agentsSummary; return a.status === "needs" ? (a.needs > 1 ? a.needs + " need you" : "Needs you") : a.status === "error" ? "Failed" : a.status === "working" ? "Working" : a.status === "done" ? "Done" : ""; }
        if (k === "music") return Media.playing ? "Playing" : "Paused";
        if (k === "sys") return Alerts.active.length ? (Alerts.active[0].level === "crit" ? "Critical" : "Warning") : "";
        if (k === "updates") return Updates.running ? "Updating" : Updates.fresh ? (Updates.total > 99 ? "99+" : String(Updates.total)) + " waiting" : Sweep.fresh ? Sweep.compact : Updates.restartPending ? "Restart ready" : "";
        if (k === "limits") return limitActive ? limitActive.label : "";
        if (k === "custom") return UserCapsules.latest ? UserCapsules.latest.text : "";
        if (k === "caffeine") return Caffeine.endsText;
        if (k === "min") return minimized.length + (minimized.length === 1 ? " window" : " windows");
        return "";
    }
    function titleFor(k) {
        if (k === "music" && player) return Media.title(player) || player.identity || "Now Playing";
        if (k === "sys" && Alerts.active.length) return Alerts.active[0].title;
        if (k === "agents") return "Agents · " + agentsSummary.total;
        return labelFor(k);
    }
    function sourceFor(k) {
        if (k === "music" && player) return player.trackArtUrl || MediaFrame.url;
        if (k === "agents" && agentsSummary.avatars.length) return Kittymux.brand(agentsSummary.avatars[0].agent);
        if (k === "limits" && limitActive) return limitActive.brand || "";
        return "";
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
            readonly property bool hovered: cardHover.hovered
            Item {
                id: hoverCard
                focus: split.pinnedHoverKind !== ""
                onFocusChanged: if (focus) { forceActiveFocus(); if (hot < 0 && rows.length) hot = 0; }
                Accessible.role: Accessible.List
                Accessible.name: hoverCard.headTitle
                Keys.onEscapePressed: e => { split.closeHoverCard(); e.accepted = true; }
                Keys.onDeletePressed: e => {
                    const r = hot >= 0 && hot < rows.length ? rows[hot] : null;
                    if (isMin && r && r.minTarget) split.closeMinimized(r.minTarget);
                    e.accepted = true;
                }
                Keys.onPressed: e => {
                    const c = NK.cardKey(e.key, e.modifiers, { surface: "rail" });
                    if (c.cmd === "capsule") split.railStep(c.delta);
                    else if (c.cmd === "menu") { const name = split.bar.screenName; split.closeHoverCard(); Island.openNotchMenu(name); }
                    else if (c.cmd === "edge" && rows.length) hot = c.delta < 0 ? 0 : rows.length - 1;
                    else return;
                    e.accepted = true;
                }
                Keys.onUpPressed: e => {
                    if (!rows.length) return;
                    hot = hot <= 0 ? rows.length - 1 : hot - 1;
                    e.accepted = true;
                }
                Keys.onDownPressed: e => {
                    if (!rows.length) return;
                    hot = hot < 0 || hot >= rows.length - 1 ? 0 : hot + 1;
                    e.accepted = true;
                }
                Keys.onReturnPressed: e => {
                    const i = hot >= 0 && hot < rows.length ? hot : 0;
                    if (rows.length) choose(rows[i]);
                    e.accepted = true;
                }
                Keys.onEnterPressed: e => {
                    const i = hot >= 0 && hot < rows.length ? hot : 0;
                    if (rows.length) choose(rows[i]);
                    e.accepted = true;
                }
                Keys.onSpacePressed: e => {
                    const i = hot >= 0 && hot < rows.length ? hot : 0;
                    if (rows.length) choose(rows[i]);
                    e.accepted = true;
                }
                HoverHandler { id: cardHover }
                property int hot: -1
                readonly property bool floats: true
                readonly property string kind: split.heldHoverKind
                onKindChanged: hot = split.railKeys && rows.length ? 0 : -1
                readonly property bool isAgents: kind === "agents"
                readonly property bool isMin: kind === "min"
                readonly property bool isSys: kind === "sys"
                readonly property bool isUpdates: kind === "updates"
                readonly property bool isMusic: kind === "music"
                readonly property bool isCaffeine: kind === "caffeine"
                readonly property bool isCustom: kind === "custom"
                readonly property bool isHiddenL: kind === "hidden-left"
                readonly property bool isHiddenR: kind === "hidden-right"
                readonly property bool isHidden: isHiddenL || isHiddenR
                readonly property bool isStack: kind === "stack" && !!split.heldStack
                readonly property bool isLimits: kind === "limits"
                readonly property Item anchorPill: isHiddenL ? leftBud
                    : isHiddenR ? rightBud
                    : isStack ? split.pillOf(split.heldStack.front)
                    : isAgents ? agentsPill
                    : isMin ? minPill
                    : isSys ? sysPill
                    : isUpdates ? updatesPill
                    : isMusic ? musicPill
                    : isCaffeine ? caffeinePill
                    : isCustom ? customPill
                    : limitsPill
                readonly property var fanData: isAgents ? IslandCarousel.agentFanRows(Agents.sessions, Agents.now, 40) : ({ rows: [], more: 0 })
                readonly property string headTitle: isAgents ? "Agents"
                    : isLimits ? "Usage & quotas"
                    : isSys ? "System alerts"
                    : isUpdates ? (Updates.running ? "Updating" : "Updates")
                    : isMusic ? "Now Playing"
                    : isCaffeine ? "Caffeine"
                    : isMin ? "Minimized windows"
                    : isHidden ? "Hidden capsules"
                    : isCustom ? "Status"
                    : ""
                readonly property string headIcon: isAgents ? "robot"
                    : isLimits ? "gauge"
                    : isSys ? "warning-circle"
                    : isUpdates ? "arrow-circle-up"
                    : isMusic ? "music-notes"
                    : isCaffeine ? "coffee"
                    : isMin ? "app-window"
                    : isHidden ? "eye-slash"
                    : isCustom ? "sparkle"
                    : ""
                readonly property string headChipText: {
                    if (isAgents) {
                        const a = split.agentsSummary;
                        return a.needs > 0 ? a.needs + " waiting" : a.error > 0 ? a.error + " failed" : a.working > 0 ? a.working + " active" : a.done > 0 ? a.done + " done" : "";
                    }
                    if (isLimits) {
                        const out = split.shownLimitList.filter(p => p.tone === "out").length;
                        return out > 0 ? (out === 1 ? "Exhausted" : out + " exhausted") : split.shownLimitList.length + " near limit";
                    }
                    if (isSys) {
                        const crits = Alerts.active.filter(a => a.level === "crit").length;
                        return crits > 0 ? (crits === 1 ? "Critical" : crits + " critical") : Alerts.active.length + (Alerts.active.length === 1 ? " warning" : " warnings");
                    }
                    if (isCaffeine) return Caffeine.endsText || "On";
                    if (isMin) return String(split.minimized.length);
                    if (isHidden) return String(isHiddenL ? split.hiddenLeft : split.hiddenRight);
                    return "";
                }
                readonly property color headChipTone: isAgents ? split.agentsDotColor
                    : isLimits ? split.limitTint
                    : isSys ? (Alerts.active.some(a => a.level === "crit") ? Theme.redText : Theme.orange)
                    : isCaffeine ? Theme.yellow
                    : isMusic && Media.playing ? Theme.accent
                    : Theme.textSecondary
                function alertIcon(a) {
                    const id = String((a && a.id) || "");
                    if (id.indexOf("disk") >= 0) return "hard-drives";
                    if (id === "temp") return "thermometer";
                    if (id === "battery") return "battery-warning";
                    if (id === "mem" || id === "swap" || id.indexOf("hog:") === 0) return "cpu";
                    return "warning-circle";
                }
                function alertBar(a) {
                    if (!a) return undefined;
                    const txt = String(a.title || "") + " " + String(a.detail || "");
                    const pct = txt.match(/(\d+)\s*%/);
                    if (pct) return Math.max(0, Math.min(1, Number(pct[1]) / 100));
                    const deg = txt.match(/(\d+)\s*°/);
                    if (deg) return Math.max(0, Math.min(1, Number(deg[1]) / 105));
                    return undefined;
                }
                function alertState(a) {
                    if (!a) return "";
                    const t = String(a.title || "");
                    const m = t.match(/(\d+\s*[%°])/);
                    if (m) return m[1].replace(/\s+/g, "");
                    const d = t.match(/in\s+(a\s+day|\d+\s+days?)/i);
                    if (d) return d[1] === "a day" ? "~1d left" : "~" + d[1].replace(/\s+days?/i, "d") + " left";
                    return a.level === "crit" ? "Critical" : "Warning";
                }
                readonly property var rows: {
                    if (isHidden) {
                        return split.hiddenItemsFor(isHiddenL ? -1 : 1).map(h => ({
                            source: h.source || "", glyph: "", icon: h.icon || "eye",
                            title: h.title,
                            detail: h.state,
                            state: "Show",
                            loud: false,
                            tone: Theme.accent,
                            restoreKey: h.key
                        }));
                    }
                    if (isSys) {
                        const sorted = Alerts.active.slice().sort((a, b) => (b.level === "crit" ? 1 : 0) - (a.level === "crit" ? 1 : 0));
                        return sorted.slice(0, 6).map(a => {
                            const barVal = alertBar(a);
                            const crit = a.level === "crit" || (barVal !== undefined && barVal >= 0.9);
                            return {
                                source: "", glyph: "", icon: alertIcon(a),
                                title: String(a.title || "System alert"),
                                detail: String(a.detail || ""),
                                state: alertState(a),
                                loud: true,
                                tone: crit ? Theme.redText : Theme.orange,
                                bar: barVal,
                                barTone: crit ? Theme.red : Theme.orange,
                                panelTarget: a.panel || "system"
                            };
                        });
                    }
                    if (isUpdates) {
                        const out = [];
                        if (Updates.running) {
                            out.push({
                                source: "", glyph: "", icon: "arrow-circle-up",
                                title: Updates.phaseLabel || "Installing updates",
                                state: Math.round(Updates.progress * 100) + "%",
                                loud: true, tone: Theme.accent,
                                bar: Math.max(0.04, Math.min(1, Updates.progress)),
                                barTone: Theme.accent,
                                panelTarget: "updates"
                            });
                        } else {
                            if (Updates.repoLive.length) out.push({ source: "", glyph: "", icon: "package", title: "Arch packages", state: String(Updates.repoLive.length), loud: false, tone: Theme.accent, panelTarget: "updates" });
                            if (Updates.aurLive.length) out.push({ source: "", glyph: "", icon: "cube", title: "AUR packages", detail: Updates.waitingReview ? Updates.waitingReview + " waiting review" : "", state: String(Updates.aurLive.length), loud: Updates.waitingReview > 0, tone: Updates.waitingReview > 0 ? Theme.orange : Theme.textSecondary, panelTarget: "updates" });
                            if (Updates.flatpak.length) out.push({ source: "", glyph: "", icon: "squares-four", title: "Flatpak apps", state: String(Updates.flatpak.length), loud: false, tone: Theme.textSecondary, panelTarget: "updates" });
                            if (Updates.restartPending) out.push({ source: "", glyph: "", icon: "arrow-clockwise", title: "Restart when ready", detail: Updates.restartSummary || "", state: "Ready", loud: false, tone: Theme.orange, panelTarget: "updates" });
                            if (Sweep.fresh) out.push({ source: "", glyph: "", icon: "broom", title: "Reclaimable build files", detail: Sweep.tip || "", state: Sweep.compact, loud: false, tone: Theme.textSecondary, panelTarget: "sweep" });
                        }
                        return out.slice(0, 6);
                    }
                    if (isMusic && split.player) {
                        return [{
                            source: split.sourceFor("music"), glyph: "", icon: "music-notes",
                            title: Media.title(split.player) || split.player.identity || "Now Playing",
                            detail: split.player.trackArtist || split.player.identity || "",
                            state: Media.playing ? "" : "Paused",
                            loud: false,
                            tone: Theme.textSecondary,
                            panelTarget: "media"
                        }];
                    }
                    if (isCaffeine) {
                        return [{
                            source: "", glyph: "", icon: "coffee",
                            title: "Keeping screen awake",
                            detail: Caffeine.endsText || "Active",
                            state: "On",
                            loud: true,
                            tone: Theme.yellow,
                            openControls: true
                        }];
                    }
                    if (isCustom) {
                        return UserCapsules.items.slice(0, 6).map(u => ({
                            source: "", glyph: u.glyph || "", icon: "sparkle",
                            title: u.text || u.name || "Status",
                            detail: u.detail || "",
                            state: u.badge || "",
                            loud: u.tone === "red" || u.tone === "orange",
                            tone: ({ green: Theme.green, orange: Theme.orange, red: Theme.redText })[u.tone] || Theme.textSecondary,
                            customName: u.name
                        }));
                    }
                    if (isStack) {
                        const out = [];
                        for (const k of split.heldStack.members) {
                            out.push({
                                source: split.sourceFor(k), glyph: "", icon: split.iconFor(k),
                                title: split.titleFor(k),
                                state: split.stateFor(k),
                                loud: split.urgentKeys.indexOf(k) >= 0,
                                tone: split.pillOf(k).toned ? split.pillOf(k).tone : Theme.textSecondary,
                                front: k === split.heldStack.front,
                                stackKey: k
                            });
                            if (k === "min") {
                                for (const t of split.orderedMinimized.slice(0, 3)) {
                                    const cls = t.lastIpcObject ? (t.lastIpcObject.class || "") : "";
                                    out.push({
                                        nested: true,
                                        source: cls ? NotifAdapters.iconForApp(cls) : "",
                                        glyph: "", icon: "app-window",
                                        title: t.title || split.appTitleFor(t),
                                        detail: split.appTitleFor(t),
                                        state: "Restore",
                                        loud: false,
                                        tone: Theme.textTertiary,
                                        minTarget: t
                                    });
                                }
                            } else if (k === "agents") {
                                const af = IslandCarousel.agentFanRows(Agents.sessions, Agents.now, 3);
                                for (const r of af.rows) {
                                    out.push({
                                        nested: true,
                                        source: Kittymux.brand(r.agent), glyph: "", icon: "robot",
                                        title: r.task ? r.who + " · " + r.task : r.who,
                                        state: r.stateLabel,
                                        loud: r.state === "needs" || r.state === "error",
                                        tone: r.state === "needs" ? Theme.orange : r.state === "error" ? Theme.redText : r.state === "working" ? Theme.cyan : Theme.green,
                                        ask: r.state === "needs" ? split.askOf(r.raw) : null,
                                        raw: r.raw
                                    });
                                }
                            } else if (k === "limits") {
                                for (const p of split.shownLimitList.slice(0, 3)) {
                                    out.push({
                                        nested: true,
                                        source: p.brand || "", glyph: "", icon: "timer",
                                        title: [String(p.name || "Usage"), p.windowLabel || ""].filter(x => x).join(" · "),
                                        state: p.tone === "near" ? (p.usedPct ? p.usedPct + "% used" : "Almost out") : p.resetsAt > Limits.now ? "Back in " + p.label : "Out",
                                        loud: p.tone !== "near",
                                        tone: p.tone === "out" ? Theme.redText : Theme.orange,
                                        limit: p
                                    });
                                }
                            }
                        }
                        return out;
                    }
                    if (isMin) {
                        return split.orderedMinimized.slice(0, 6).map(t => {
                            const cls = t.lastIpcObject ? (t.lastIpcObject.class || "") : "";
                            const meta = split.minMetaFor(t);
                            const appName = split.appTitleFor(t);
                            return {
                                source: cls ? NotifAdapters.iconForApp(cls) : "",
                                glyph: "", icon: "app-window",
                                title: t.title || appName,
                                detail: meta && SwitchLogic.validWorkspace(meta.from_ws) ? appName + " · ws " + SwitchLogic.workspaceLabel(meta.from_ws) : appName,
                                state: "Restore",
                                loud: false,
                                tone: Theme.textSecondary,
                                minTarget: t
                            };
                        });
                    }
                    if (isAgents) {
                        return fanData.rows.map(r => ({
                            source: Kittymux.brand(r.agent), icon: "robot",
                            title: r.task ? r.who + " · " + r.task : r.who,
                            state: r.stateLabel, loud: r.state === "needs" || r.state === "error",
                            tone: r.state === "needs" ? Theme.orange : r.state === "error" ? Theme.redText : r.state === "working" ? Theme.cyan : Theme.green,
                            ask: r.state === "needs" ? split.askOf(r.raw) : null,
                            raw: r.raw
                        }));
                    }
                    const toneOf = t => t === "out" ? Theme.redText : t === "near" ? Theme.orange : Theme.textSecondary;
                    return Limits.usageGlance.rows.map(r => ({
                        source: r.brand || "", glyph: "", icon: "timer",
                        title: r.name + " · " + r.line.label,
                        state: (r.line.tone === "out" ? "Out" : (100 - r.line.leftPct) + "% used") + (r.line.reset ? " · " + r.line.reset : ""),
                        loud: r.tone !== "", tone: toneOf(r.tone),
                        limit: { id: r.id }
                    }));
                }
                readonly property int more: isStack ? 0 : isMin ? Math.max(0, split.minimized.length - 6) : isAgents ? fanData.more : isSys ? Math.max(0, Alerts.active.length - 6) : (isUpdates || isMusic || isCaffeine || isCustom || isHidden) ? 0 : Limits.usageGlance.more
                readonly property string footerLabel: isSys ? "Open System"
                    : isUpdates ? (Sweep.fresh && !Updates.fresh && !Updates.running ? "Open Cleanup" : "Open Updates")
                    : isCaffeine ? "Turn off"
                    : isHidden && (isHiddenL ? split.hiddenLeft : split.hiddenRight) > 1 ? "Show all (" + (isHiddenL ? split.hiddenLeft : split.hiddenRight) + ")"
                    : isMin && split.minimized.length > 1 ? "Restore all (" + split.minimized.length + ")"
                    : more > 0 ? ("+" + more + " more · Open " + (isAgents ? "Agents" : "Usage"))
                    : isLimits ? "Open Usage"
                    : ""
                readonly property string footerAltLabel: isCaffeine ? "Display"
                    : isMin ? "Pick"
                    : ""
                function runFooter() {
                    split.closeHoverCard();
                    if (isSys) Island.open("system", split.bar.screenName, "pointer");
                    else if (isUpdates) Island.open(Sweep.fresh && !Updates.fresh && !Updates.running ? "sweep" : "updates", split.bar.screenName, "pointer");
                    else if (isCaffeine) Caffeine.stop();
                    else if (isHidden) split.restoreSide(isHiddenL ? -1 : 1);
                    else if (isMin) split.bringBackAll();
                    else if (isAgents) Island.open("agents", split.bar.screenName, "pointer");
                    else Island.open("usage", split.bar.screenName, "pointer");
                }
                function runFooterAlt() {
                    split.closeHoverCard();
                    if (isCaffeine) Notifs.openControls("", "pointer", split.bar.screenName);
                    else if (isMin) Switcher.beginMinimized();
                }
                function choose(row) {
                    split.closeHoverCard();
                    if (row.restoreKey) split.restoreOne(row.restoreKey);
                    else if (row.restoreAll) split.bringBackAll();
                    else if (row.minTarget) split.bringBack(row.minTarget);
                    else if (row.openControls) Notifs.openControls("", "pointer", split.bar.screenName);
                    else if (row.panelTarget) Island.open(row.panelTarget, split.bar.screenName, "pointer");
                    else if (row.customName) UserCapsules.activate(row.customName);
                    else if (row.stackKey) split.pillOf(row.stackKey).activate();
                    else if (row.limit) {
                        if (row.limit.id) Limits.usageTab = row.limit.id;
                        Island.open("usage", split.bar.screenName, "pointer");
                    } else if (row.ask || !Agents.go(row.raw)) agentsPill.openPanel("pointer");
                }
                readonly property real maxCardW: Math.min(Theme.sp(380), Math.max(Theme.sp(220), split.width - 2 * Theme.s2))
                width: Math.min(maxCardW, Math.max(Theme.sp(260), Math.min(Theme.sp(340), maxCardW)))
                height: Math.ceil(agentsCol.implicitHeight) + 2 * Theme.s3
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
                MenuSurface { anchors.fill: parent; radius: Theme.r3 }
                FluidHighlight {
                    radius: Theme.r1
                    inset: -Theme.s1
                    target: hoverCard.hot >= 0 && hoverCard.hot < fanRep.count ? fanRep.itemAt(hoverCard.hot) : null
                }
                Column {
                    id: agentsCol
                    anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; leftMargin: Theme.s3; rightMargin: Theme.s3 }
                    spacing: Theme.s1
                    Item {
                        visible: hoverCard.headTitle !== ""
                        width: parent.width
                        height: visible ? Math.max(Theme.sp(22), headChip.visible ? headChip.height : headRow.implicitHeight) + Theme.s1 : 0
                        Row {
                            id: headRow
                            anchors { left: parent.left; verticalCenter: parent.verticalCenter }
                            spacing: Theme.s1 + 2
                            Icon {
                                visible: hoverCard.headIcon !== ""
                                anchors.verticalCenter: parent.verticalCenter
                                name: hoverCard.headIcon
                                size: Theme.sp(Theme.tSub)
                                color: hoverCard.headChipTone
                            }
                            Label {
                                anchors.verticalCenter: parent.verticalCenter
                                text: hoverCard.headTitle
                                size: Theme.tSub; weight: Theme.wSemibold
                                color: Theme.textPrimary
                            }
                        }
                        Chip {
                            id: headChip
                            visible: hoverCard.headChipText !== ""
                            anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                            text: hoverCard.headChipText
                            tone: hoverCard.headChipTone
                        }
                        Rectangle {
                            anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
                            height: 1; color: Theme.edge(0)
                        }
                    }
                    Item {
                        id: rowsBox
                        width: parent.width
                        readonly property Item cut: fanRep.count > 7 ? fanRep.itemAt(5) : null
                        height: cut ? Math.ceil(cut.y + cut.height) : rowsCol.implicitHeight
                        Flickable {
                            id: rowsFlick
                            anchors.fill: parent
                            contentHeight: rowsCol.implicitHeight
                            interactive: contentHeight > height + 1
                            boundsBehavior: Flickable.StopAtBounds
                            clip: true
                            Column {
                                id: rowsCol
                                width: rowsFlick.width
                                spacing: Theme.s1
                            Repeater {
                                id: fanRep
                                model: hoverCard.rows
                                Item {
                                    id: fanRow
                                    required property var modelData
                                    required property int index
                                    width: rowsCol.width
                                    readonly property bool hasDetail: !!(fanRow.modelData.detail && fanRow.modelData.detail !== "")
                                    readonly property real headH: Math.max(Theme.s5, Math.ceil(Math.max(rowLeft.implicitHeight, rowRight.implicitHeight)) + Theme.s1)
                                    readonly property bool barred: fanRow.modelData.bar !== undefined
                                    readonly property real detailY: headH
                                    readonly property real detailH: hasDetail ? detailLbl.implicitHeight + 2 : 0
                                    readonly property real barY: detailY + detailH + (barred ? 2 : 0)
                                    height: headH + detailH + (barred ? Theme.s2 + 2 : 0) + (askLine.visible ? askLine.implicitHeight + Theme.s1 : 0)
                                    Label {
                                        id: detailLbl
                                        visible: fanRow.hasDetail
                                        x: (fanRow.modelData.nested ? Theme.s4 : 0) + Theme.sp(14) + Theme.s1 + 2
                                        y: fanRow.detailY
                                        width: Math.max(Theme.sp(40), fanRow.width - x)
                                        text: fanRow.modelData.detail || ""
                                        size: Theme.tCaption
                                        color: Theme.textTertiary
                                        elide: Text.ElideRight
                                    }
                                    LevelBar {
                                        visible: fanRow.barred
                                        x: (fanRow.modelData.nested ? Theme.s4 : 0) + Theme.sp(14) + Theme.s1 + 2
                                        y: fanRow.barY
                                        width: Math.max(Theme.sp(40), parent.width - x)
                                        height: 4
                                        glide: false
                                        value: fanRow.modelData.bar || 0
                                        fillColor: fanRow.modelData.barTone || fanRow.modelData.tone
                                        trackColor: Theme.wash(2)
                                    }
                                    AskLine {
                                        id: askLine
                                        visible: !!fanRow.modelData.ask
                                        y: fanRow.headH
                                        x: (fanRow.modelData.nested ? Theme.s4 : 0) + Theme.sp(14) + Theme.s1 + 2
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
                                    Accessible.name: fanRow.modelData.title + (fanRow.modelData.state ? ", " + fanRow.modelData.state : "") + (fanRow.modelData.ask ? ", " + fanRow.modelData.ask.verb + " " + fanRow.modelData.ask.target : "")
                                    Accessible.onPressAction: hoverCard.choose(fanRow.modelData)
                                    Row {
                                        id: rowRight
                                        anchors.right: parent.right
                                        y: (fanRow.headH - height) / 2
                                        spacing: Theme.s1
                                        Rectangle {
                                            visible: !!fanRow.modelData.state && !fanRow.modelData.minTarget
                                            anchors.verticalCenter: parent.verticalCenter
                                            width: Theme.sp(6); height: width; radius: width / 2
                                            color: fanRow.modelData.tone
                                        }
                                        Label {
                                            visible: !!fanRow.modelData.state && !fanRow.modelData.minTarget
                                            anchors.verticalCenter: parent.verticalCenter
                                            text: fanRow.modelData.state || ""
                                            size: Theme.tFootnote
                                            weight: fanRow.modelData.loud ? Theme.wSemibold : Theme.wMedium
                                            color: fanRow.modelData.loud ? fanRow.modelData.tone : Theme.textSecondary
                                            tabular: true
                                        }
                                        Item {
                                            visible: !!fanRow.modelData.minTarget
                                            anchors.verticalCenter: parent.verticalCenter
                                            width: Theme.s5; height: Theme.s5
                                            Icon {
                                                anchors.centerIn: parent
                                                name: "x"; size: Theme.sp(Theme.tCaption)
                                                color: minCloseArea.containsMouse ? Theme.redText : Theme.textTertiary
                                            }
                                            MouseArea {
                                                id: minCloseArea
                                                anchors.fill: parent
                                                hoverEnabled: true
                                                cursorShape: Qt.PointingHandCursor
                                                onClicked: mouse => { mouse.accepted = true; split.closeMinimized(fanRow.modelData.minTarget); }
                                            }
                                            Accessible.role: Accessible.Button
                                            Accessible.name: "Close " + fanRow.modelData.title
                                            Accessible.onPressAction: split.closeMinimized(fanRow.modelData.minTarget)
                                        }
                                    }
                                    Rectangle {
                                        visible: !!fanRow.modelData.nested
                                        x: Theme.s1 + 2; y: 0
                                        width: 1; height: parent.height
                                        color: Theme.edge(0)
                                    }
                                    Row {
                                        id: rowLeft
                                        anchors { left: parent.left; leftMargin: fanRow.modelData.nested ? Theme.s4 : 0; right: rowRight.left; rightMargin: Theme.s2 }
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
                                                asynchronous: true; smooth: true; mipmap: true
                                            }
                                            Icon {
                                                visible: !rowBrand.visible && !fanRow.modelData.glyph
                                                anchors.centerIn: parent
                                                name: fanRow.modelData.icon || "robot"
                                                size: Theme.sp(12)
                                                color: fanRow.modelData.loud ? fanRow.modelData.tone : Theme.textSecondary
                                            }
                                            Text {
                                                visible: !rowBrand.visible && !!fanRow.modelData.glyph
                                                anchors.centerIn: parent
                                                textFormat: Text.PlainText
                                                text: fanRow.modelData.glyph || ""
                                                font.family: Theme.fontGlyph; font.pixelSize: Theme.sp(12)
                                                color: fanRow.modelData.loud ? fanRow.modelData.tone : Theme.textSecondary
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
                            }
                        }
                        ScrollFade { flickable: rowsFlick }
                        ScrollHint { flickable: rowsFlick; inside: true }
                    }
                    Item {
                        visible: hoverCard.footerLabel !== "" || hoverCard.footerAltLabel !== "" || (hoverCard.isMusic && !!split.player)
                        width: parent.width
                        height: visible ? Theme.sp(30) : 0
                        Rectangle {
                            anchors { left: parent.left; right: parent.right; top: parent.top }
                            height: 1; color: Theme.edge(0)
                        }
                        Row {
                            anchors { left: parent.left; bottom: parent.bottom }
                            spacing: Theme.s2
                            Button {
                                visible: hoverCard.footerLabel !== ""
                                kind: "quiet"
                                height: Theme.sp(26)
                                size: Theme.tFootnote
                                text: hoverCard.footerLabel
                                onClicked: hoverCard.runFooter()
                            }
                            Button {
                                visible: hoverCard.footerAltLabel !== ""
                                kind: "quiet"
                                height: Theme.sp(26)
                                size: Theme.tFootnote
                                text: hoverCard.footerAltLabel
                                onClicked: hoverCard.runFooterAlt()
                            }
                        }
                        Row {
                            visible: hoverCard.isMusic && !!split.player
                            anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.bottom }
                            spacing: Theme.s2
                            Repeater {
                                model: split.player ? [
                                    { icon: "skip-back", label: "Previous track", ok: split.player.canGoPrevious, run: () => split.player.previous() },
                                    { icon: Media.playing ? "pause" : "play", label: Media.playing ? "Pause" : "Play", ok: split.player.canTogglePlaying, big: true, run: () => split.player.togglePlaying() },
                                    { icon: "skip-forward", label: "Next track", ok: split.player.canGoNext, run: () => split.player.next() }
                                ] : []
                                Button {
                                    required property var modelData
                                    kind: "quiet"
                                    height: Theme.sp(26)
                                    width: height
                                    size: modelData.big ? Theme.tTitle3 : Theme.tCallout
                                    icon: modelData.icon
                                    iconStyle: "fill"
                                    tone: Theme.textPrimary
                                    label: modelData.label
                                    enabled: modelData.ok
                                    onClicked: modelData.run()
                                }
                            }
                        }
                        KeyCap {
                            visible: hoverCard.isMin
                            anchors { right: parent.right; verticalCenter: parent.verticalCenter; verticalCenterOffset: 2 }
                            text: "Super+Alt+O"
                        }
                    }
                    KeyHints {
                        visible: split.railKeys
                        topPadding: Theme.s1
                        hints: [["← →", "Capsules"], ["↑↓", "Choose"], ["↵", "Open"], ["M", "Menu"], ["Esc", "Done"]]
                    }
                }
            }
        }
    }

}
