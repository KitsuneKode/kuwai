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
// projects), calm; a used-up limit. Music keeps a place of its own, nearest
// the notch. Two a side at most: a full side stacks its outer slot, the real capsule in front and the rest peeking behind,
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
    readonly property bool musicLive: !!player && Settings.restMedia && !musicMasked && !Media.dismissed && Island.rehearseHiddenMarks.indexOf("music") < 0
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
    readonly property color agentsDotColor: agentsStatus === "needs" ? Theme.activityWarning
        : agentsStatus === "error" ? Theme.activityCritical
        : agentsStatus === "working" ? Theme.activityWorking
        : agentsStatus === "done" ? Theme.activityDone
        : Theme.textSecondary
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
    readonly property string shelfKey: Island.shelfFiles.join("\n")
    property string shelfHiddenKey: ""
    readonly property bool shelfPresent: Island.shelfFiles.length > 0 && Island.shelfOpenOn !== split.bar.screenName
    onShelfPresentChanged: if (!shelfPresent) shelfHiddenKey = ""
    readonly property bool shelfMasked: (shelfHiddenKey !== "" && shelfKey === shelfHiddenKey) || Island.rehearseHiddenMarks.indexOf("shelf") >= 0
    readonly property bool shelfLive: shelfPresent && !shelfMasked
    Connections {
        target: Caffeine
        function onModeChanged() { split.resetCaffeine(); }
        function onJobActiveChanged() { if (Caffeine.jobActive) split.resetCaffeine(); }
    }
    function resetCaffeine() { caffeineHidden = false; caffeineDismissed = false; if (Caffeine.on) caffeineFold.restart(); }
    Timer { id: caffeineFold; interval: 8000; onTriggered: split.caffeineHidden = true }
    readonly property int hiddenLeft: ((agentsMasked && agentsPresent) || Island.rehearseHiddenMarks.indexOf("agents") >= 0 || Island.rehearseHiddenMarks.indexOf("ask") >= 0 ? 1 : 0)
        + ((musicMasked && !!player) || Island.rehearseHiddenMarks.indexOf("music") >= 0 ? 1 : 0)
        + ((shelfMasked && shelfPresent) || Island.rehearseHiddenMarks.indexOf("shelf") >= 0 ? 1 : 0)
    readonly property int hiddenRight: ((limitsMasked && limitList.length > 0) || Island.rehearseHiddenMarks.indexOf("limits") >= 0 ? 1 : 0)
        + ((sysMasked && sysPresent) || Island.rehearseHiddenMarks.indexOf("sys") >= 0 ? 1 : 0)
        + ((updatesMasked && updatesPresent) || Island.rehearseHiddenMarks.indexOf("updates") >= 0 ? 1 : 0)
        + ((caffeineDismissed && Caffeine.on) || Island.rehearseHiddenMarks.indexOf("caffeine") >= 0 ? 1 : 0)
    readonly property int hiddenCount: (limitsMasked && limitList.length > 0 ? 1 : 0)
        + (sysMasked && sysPresent ? 1 : 0)
        + (updatesMasked && updatesPresent ? 1 : 0)
        + (agentsMasked && agentsPresent ? 1 : 0)
        + (musicMasked && !!player ? 1 : 0)
        + (shelfMasked && shelfPresent ? 1 : 0)
        + (caffeineDismissed && Caffeine.on ? 1 : 0)
    readonly property bool hasHidden: hiddenCount > 0 || Island.rehearseHiddenMarks.length > 0
    function restoreOne(k) {
        if (!k) return false;
        let had = false;
        if (k === "agents" || k === "ask") { had = agentsMasked; agentsHiddenKey = ""; }
        else if (k === "music") { had = musicMasked; musicHiddenKey = ""; }
        else if (k === "shelf") { had = shelfMasked; shelfHiddenKey = ""; }
        else if (k === "limits") { had = limitsMasked; limitsHidden = ""; }
        else if (k === "sys") { had = sysMasked; sysHidden = ""; }
        else if (k === "updates") { had = updatesMasked; updatesHidden = ""; }
        else if (k === "caffeine") { had = caffeineDismissed || caffeineHidden; caffeineDismissed = false; caffeineHidden = false; if (Caffeine.on) caffeineFold.restart(); }
        if (Island.rehearseHiddenMarks.indexOf(k) >= 0) {
            had = true;
            Island.rehearseHiddenMarks = Island.rehearseHiddenMarks.filter(x => x !== k);
        }
        if ((k === "agents" || k === "ask") && Island.rehearseHiddenMarks.some(x => x === "agents" || x === "ask")) {
            had = true;
            Island.rehearseHiddenMarks = Island.rehearseHiddenMarks.filter(x => x !== "agents" && x !== "ask");
        }
        if (had) {
            const name = k === "ask" ? "agents" : k;
            const group = stackOf(name);
            if (group && !urgentKeys.includes(group.front)) stackFronts = Object.assign({}, stackFronts, { [group.side]: name });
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
        shelfHiddenKey = "";
        if (caffeineDismissed) { caffeineDismissed = false; caffeineHidden = false; if (Caffeine.on) caffeineFold.restart(); }
        if (Island.rehearseHiddenMarks.length) Island.rehearseHiddenMarks = [];
        return had;
    }
    function restoreSide(side) {
        if (side < 0) {
            const had = hiddenLeft > 0;
            agentsHiddenKey = "";
            musicHiddenKey = "";
            shelfHiddenKey = "";
            if (Island.rehearseHiddenMarks.length)
                Island.rehearseHiddenMarks = Island.rehearseHiddenMarks.filter(k => k !== "agents" && k !== "ask" && k !== "music" && k !== "shelf");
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
        return ({ agents: "robot", music: "music-notes", sys: "warning-circle", updates: "arrow-circle-up", limits: "timer", custom: "sparkle", caffeine: Caffeine.icon, calc: "calculator", shelf: "tray", min: "app-window" })[k] || "eye";
    }
    function hiddenNameFor(k) {
        if (k === "agents" || k === "ask") return "Agents";
        if (k === "music") return player ? (Media.title(player) || player.identity || "Now Playing") : "Now Playing";
        if (k === "shelf") return Island.shelfFiles.length > 0 ? titleFor("shelf") : "Kept files";
        if (k === "limits") return "Usage limits";
        if (k === "sys") return Alerts.active.length ? Alerts.active[0].title : "System warnings";
        if (k === "updates") return Updates.running ? "Updating" : Updates.fresh ? "Updates" : Sweep.fresh ? "Cleanup" : Updates.restartPending ? (Updates.restartReview ? "Review update" : "Restart ready") : "Updates";
        if (k === "caffeine") return Caffeine.label || "Caffeine";
        return titleFor(k);
    }
    function hiddenItemsFor(side) {
        const keys = [];
        if (side <= 0) {
            if ((agentsMasked && agentsPresent) || Island.rehearseHiddenMarks.indexOf("agents") >= 0 || Island.rehearseHiddenMarks.indexOf("ask") >= 0) keys.push("agents");
            if ((musicMasked && !!player) || Island.rehearseHiddenMarks.indexOf("music") >= 0) keys.push("music");
            if ((shelfMasked && shelfPresent) || Island.rehearseHiddenMarks.indexOf("shelf") >= 0) keys.push("shelf");
        }
        if (side >= 0) {
            if ((limitsMasked && limitList.length > 0) || Island.rehearseHiddenMarks.indexOf("limits") >= 0) keys.push("limits");
            if ((sysMasked && sysPresent) || Island.rehearseHiddenMarks.indexOf("sys") >= 0) keys.push("sys");
            if ((updatesMasked && updatesPresent) || Island.rehearseHiddenMarks.indexOf("updates") >= 0) keys.push("updates");
            if ((caffeineDismissed && Caffeine.on) || Island.rehearseHiddenMarks.indexOf("caffeine") >= 0) keys.push("caffeine");
        }
        return keys.map(k => ({
            key: k,
            title: titleFor(k),
            name: hiddenNameFor(k),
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
    readonly property color limitTint: limitActive && limitActive.tone === "out" ? Theme.activityCritical : Theme.activityWarning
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
        : calcPill.shown && calcPill.hovered && !!Island.calcPin ? "calc"
        : shelfPill.shown && shelfPill.hovered && Island.shelfFiles.length > 0 ? "shelf"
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
    function pinHoverCard(kind) {
        if (kind !== pinnedHoverKind) rotation.reveal(kind);
        hoverEvent("pin", kind);
    }
    function closeHoverCard() { hoverEvent("close"); }
    readonly property bool railKeys: Island.railScreen !== "" && Island.railScreen === bar.screenName && pinnedHoverKind !== ""
    function railKindsNow() {
        const live = ["agents", "music", "calc", "shelf", "min", "limits", "caffeine", "sys", "updates", "custom", "hidden-left", "hidden-right"].filter(k => hoverKindValid(k) || !!stackOf(k));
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
        if (k === "calc") return calcPill.shown && !!Island.calcPin;
        if (k === "shelf") return shelfPill.shown && Island.shelfFiles.length > 0;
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
        caffeine: on && Caffeine.on && (Caffeine.holdsUnlocked ? !caffeineDismissed : !caffeineHidden),
        calc: on && !!Island.calcPin,
        shelf: on && shelfLive
    })

    // ── Who sits where ──
    // Fixed lanes, nearest the notch first: left is what you run, right is
    // what the system tells you. A lane never depends on what came first.
    readonly property var order: ["music", "agents", "calc", "shelf", "sys", "updates", "limits", "custom", "caffeine", "min"]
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
    readonly property bool quiet: Settings.quietPills
    readonly property int marks: Island.rehearseHover === "held" ? 8 : quiet ? 2 : 4
    readonly property int perSide: Math.max(1, Math.floor(marks / 2))
    readonly property var activeKeys: order.filter(k => demand[k])
    readonly property var urgentKeys: {
        const urgent = [];
        if (Alerts.active.some(a => !quiet || a.level === "crit")) urgent.push("sys");
        if (agentsStatus === "needs" || agentsStatus === "error") urgent.push("agents");
        return urgent;
    }
    readonly property var priorityKeys: urgentKeys.filter(k => demand[k]).concat(activeKeys.filter(k => !urgentKeys.includes(k)))
    readonly property string criticalAlert: quiet ? Alerts.active.filter(a => a.level === "crit").map(a => a.id).join("|") : ""
    readonly property string agentRequest: quiet && urgentKeys.includes("agents") ? agentsKey : ""
    onCriticalAlertChanged: if (criticalAlert && Object.keys(stackFronts).length) Qt.callLater(split.showCriticalAlert)
    function showCriticalAlert() { promoteUrgent("sys"); }
    onAgentRequestChanged: if (agentRequest && Object.keys(stackFronts).length) Qt.callLater(split.showAgentRequest)
    function showAgentRequest() { promoteUrgent("agents"); }
    function promoteUrgent(key) {
        if (!quiet || !urgentKeys.includes(key) || !Object.keys(stackFronts).length) return;
        const next = Object.assign({}, stackFronts);
        const side = sideOf[key];
        delete next[side];
        if (!(side > 0 ? rightSlots : leftSlots)) delete next[-side];
        stackFronts = next;
    }
    property var engagedFront: ({})
    readonly property var engagedPill: pills.find(p => p.enabled && (p.hovered || p.activeFocus || p.interacting)) || null
    onEngagedPillChanged: Qt.callLater(rememberEngagement)
    function rememberEngagement() {
        const held = {};
        if (engagedPill) held[engagedPill.lane] = engagedPill.name;
        engagedFront = held;
    }
    onQuietChanged: if (Object.keys(stackFronts).length) stackFronts = ({})
    readonly property real leftRoom: Math.max(0, leftEdge - Theme.s2)
    readonly property real rightRoom: Math.max(0, width - rightEdge - Theme.s2)
    readonly property int leftSlots: Math.floor(leftRoom / (minimumTarget + gap))
    readonly property int rightSlots: Math.floor(rightRoom / (minimumTarget + gap))
    property var stackFronts: ({})
    readonly property var arrangement: IslandCarousel.arrangeStacks(priorityKeys, sideOf, leftSlots, rightSlots, perSide, Object.assign({}, stackFronts, engagedFront), quiet, ["music"])
    function stackOf(k) { return IslandCarousel.stackOf(arrangement, k); }
    property var seenKeys: []
    onArrangementChanged: Qt.callLater(frontNewcomers)
    function frontNewcomers() {
        const fresh = priorityKeys.filter(k => seenKeys.indexOf(k) < 0);
        seenKeys = activeKeys.slice();
        if (quiet) {
            const kept = {};
            for (const side of Object.keys(stackFronts)) {
                const st = arrangement.stacks[side];
                if (st && st.members.includes(stackFronts[side])) kept[side] = stackFronts[side];
            }
            if (Object.keys(kept).length !== Object.keys(stackFronts).length) stackFronts = kept;
            return;
        }
        let fronts = null;
        const handled = new Set();
        for (const k of fresh) {
            const st = stackOf(k);
            if (!st || handled.has(st.side)) continue;
            handled.add(st.side);
            if (st.front === k || urgentKeys.includes(st.front)) continue;
            if (!fronts) { fronts = {}; for (const f of Object.keys(stackFronts)) fronts[f] = stackFronts[f]; }
            fronts[st.side] = k;
        }
        if (fronts) stackFronts = fronts;
    }
    function stepStack(side, delta) {
        const st = arrangement.stacks[side];
        if (!st || st.members.length < 2) return false;
        rotation.chosen(side);
        const fronts = {};
        for (const k of Object.keys(stackFronts)) fronts[k] = stackFronts[k];
        fronts[side] = IslandCarousel.nextFront(st.members, st.front, delta);
        stackFronts = fronts;
        engagedFront = ({});
        return true;
    }
    readonly property alias stackTimer: rotation
    StackRotation {
        id: rotation
        host: split
        available: IslandCarousel.stackTurns({ on: split.on, atRest: split.atRest,
            hovered: split.hovered || !!split.engagedPill || split.bar.near || split.bar.hovered,
            card: split.hoverCardOut || split.railKeys || split.pinnedHoverKind !== "",
            locked: Saver.locked, off: Saver.screensOff, saver: Saver.showing,
            reduceMotion: Theme.reduceMotion, rehearsing: Island.rehearseHover !== "" })
    }
    function placement(k) {
        const lane = arrangement.sides[k];
        if (lane !== undefined) return lane;
        const st = stackOf(k);
        if (st) return pillOf(k).out ? st.side : undefined;
        // A departing activity can animate in its old lane only while a
        // complete target still fits there. New activity owns the space.
        const previous = sideOf[k];
        if (demand[k] || !previous || !pillOf(k).out) return undefined;
        const capacity = Math.min(perSide + (quiet && previous === sideOf.music && musicLive ? 1 : 0), previous < 0 ? leftSlots : rightSlots);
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
        return ({ask: "Needs you", fail: "Failed agent", music: "Now Playing", sys: "System status", updates: "Updates", limits: "Usage limits", custom: "Status", caffeine: Caffeine.label, calc: "Pinned result", shelf: "Kept files", min: "Restore minimized window"})[k] || k;
    }
    function glyphFor(k) {
        if (k === "sys" && Alerts.active.length) return Alerts.active[0].glyph;
        if (k === "updates" && !Updates.fresh && !Updates.running && Sweep.fresh) return "\u{f00e2}";
        if (k === "updates" && !Updates.fresh && !Updates.running && !Sweep.fresh && Updates.restartPending) return "\u{f0709}";
        return ({ask: "\u{f0026}", fail: "\u{f0029}", music: "\u{f0387}", agents: "\u{f06a9}", sys: "\u{f0026}", updates: "\u{f06b0}", limits: "\u{f0873}", custom: UserCapsules.latest && UserCapsules.latest.glyph ? UserCapsules.latest.glyph : "\u{f0765}", caffeine: Caffeine.holdsUnlocked ? "\u{f0599}" : "\u{f0176}", calc: "\u{f00ec}", shelf: "\u{f0757}", min: "\u{f05b6}"})[k] || "";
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

    readonly property alias agentsPill: capsules.agents
    readonly property alias musicPill: capsules.music
    readonly property alias calcPill: capsules.calc
    readonly property alias shelfPill: capsules.shelf
    readonly property alias sysPill: capsules.sys
    readonly property alias updatesPill: capsules.updates
    readonly property alias limitsPill: capsules.limits
    readonly property alias customPill: capsules.custom
    readonly property alias caffeinePill: capsules.caffeine
    readonly property alias minPill: capsules.min
    readonly property alias sysMarks: capsules.sysWarnings
    readonly property alias updatesMarks: capsules.updateNews
    readonly property alias askSlide: askSlideX
    readonly property alias limitSlide: limitSlideX
    readonly property alias leftBudItem: leftBud
    readonly property alias rightBudItem: rightBud
    function stopLinger(k) { ({ agents: agentsLinger, sys: sysLinger, updates: updatesLinger, limits: limitsLinger, caffeine: caffeineFold })[k].stop(); }
    SplitCapsules {
        id: capsules
        anchors.fill: parent
        split: split
        Keys.onReturnPressed: e => { const p = capsules.focusedPill(); if (p) p.activate("key"); else e.accepted = false; }
        Keys.onEnterPressed: e => { const p = capsules.focusedPill(); if (p) p.activate("key"); else e.accepted = false; }
        Keys.onSpacePressed: e => { const p = capsules.focusedPill(); if (p) p.activate("key"); else e.accepted = false; }
        Keys.onLeftPressed: e => { const p = capsules.focusedPill(); e.accepted = !!p && p.cycles; if (e.accepted) p.step(-1); }
        Keys.onRightPressed: e => { const p = capsules.focusedPill(); e.accepted = !!p && p.cycles; if (e.accepted) p.step(1); }
    }

    Spring { id: askSlideX; tier: Theme.springFast; target: 0; epsilon: 0.2 }
    Spring { id: limitSlideX; tier: Theme.springFast; target: 0; epsilon: 0.2 }

    function copyCalc() {
        const pin = Island.calcPin;
        if (!pin) return;
        Clipboard.copyText(String(pin.value).replace(/,(?=\d{3})/g, ""));
        Moments.show({ kind: "copied", glyph: "copy", label: "Copied", value: String(pin.value), ring: -1, tone: Theme.textPrimary }, Theme.copiedMs);
    }

    function stateFor(k) {
        if (k === "agents") { const a = agentsSummary; return a.status === "needs" ? (a.needs > 1 ? a.needs + " need you" : "Needs you") : a.status === "error" ? "Failed" : a.status === "working" ? "Working" : a.status === "done" ? "Done" : ""; }
        if (k === "music") return Media.playing ? "Playing" : "Paused";
        if (k === "sys") return Alerts.active.length ? (Alerts.active[0].level === "crit" ? "Critical" : "Warning") : "";
        if (k === "updates") return Updates.running ? "Updating" : Updates.fresh ? (Updates.total > 99 ? "99+" : String(Updates.total)) + " waiting" : Sweep.fresh ? Sweep.compact : Updates.restartPending ? (Updates.restartReview ? "Review update" : "Restart ready") : "";
        if (k === "limits") return limitActive ? limitActive.label : "";
        if (k === "custom") return UserCapsules.latest ? UserCapsules.latest.text : "";
        if (k === "caffeine") return Caffeine.endsText;
        if (k === "calc") return Island.calcPin ? String(Island.calcPin.value || "") : "";
        if (k === "shelf") return Island.shelfFiles.length + (Island.shelfFiles.length === 1 ? " file" : " files");
        if (k === "min") return minimized.length + (minimized.length === 1 ? " window" : " windows");
        return "";
    }
    function titleFor(k) {
        if (k === "music" && player) return Media.title(player) || player.identity || "Now Playing";
        if (k === "sys" && Alerts.active.length) return Alerts.active[0].title;
        if (k === "agents") return "Agents · " + agentsSummary.total;
        if (k === "calc" && Island.calcPin) return Island.calcPin.expr || "Pinned result";
        if (k === "shelf") return Island.shelfFiles.length === 1 ? "1 kept file" : Island.shelfFiles.length + " kept files";
        return labelFor(k);
    }
    function sourceFor(k) {
        if (k === "music" && player) return Media.cover || MediaFrame.url;
        if (k === "agents" && agentsSummary.avatars.length) return AgentArt.mark(agentsSummary.avatars[0].agent);
        if (k === "limits" && limitActive) return limitActive.brand || "";
        return "";
    }

    Loader {
        id: hoverDetailLoader
        anchors.fill: parent
        z: 20
        active: split.hoverCardOut
        sourceComponent: Item {
            id: cardHost
            readonly property Item island: split
            anchors.fill: parent
            opacity: split.hoverFade
            readonly property Item card: hoverCard
            readonly property bool hovered: hoverCard.hovered
            SplitHoverCard {
                id: hoverCard
                split: cardHost.island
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
            }
        }
    }
}
