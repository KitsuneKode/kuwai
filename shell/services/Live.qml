pragma Singleton

import QtQuick
import Quickshell
import qs.config
import "agents.mjs" as AgentLogic
import "dictationLive.mjs" as D
import "liveThings.mjs" as L

Singleton {
    id: root

    property var staged: null
    property bool up: false
    property var row: ({ keys: [], at: "", ended: false })
    property var known: ({})
    property string leaving: ""
    property real turn: 0
    property bool ring: false
    property real seen: 0
    property real cardW: Theme.panelS
    property string screen: ""
    property bool byKey: false
    property bool over: false
    property bool pressing: false
    property bool keyDown: false
    property real downAt: 0
    property real openedAt: 0
    property real movedAt: 0
    property bool acted: false
    property var rung: ({})
    property var did: null
    property var tried: null
    property bool late: false
    readonly property string outcome: tried ? L.outcomeOf(tried, collect().find(t => t.id === tried.id) || null) : ""
    readonly property string failed: late && outcome === "same" ? L.unanswered(tried.kind) : ""
    onOutcomeChanged: if (outcome === "done") Qt.callLater(forgetDone)
    onFailedChanged: if (failed !== "") Qt.callLater(tellFailed)
    property string asked: ""
    property var ticked: ({})
    property bool fading: false
    property string turned: ""
    readonly property string focus: "timer:focus"
    readonly property var ending: row.ended && current ? endOf(current) : turned !== "" && row.at === focus ? L.endingOf("timer", { rang: true }) : null

    readonly property bool showing: up && Island.panel === "live"
    readonly property bool hidden: Notifs.sharing
    readonly property var keys: row.keys
    readonly property int count: keys.length
    readonly property int index: Math.max(0, keys.indexOf(row.at))
    readonly property var current: thing(row.at)
    readonly property var things: up ? collect() : []
    signal shifted(int by)
    signal bumped(int dir)
    signal reaching(string screenName)

    function thing(id) { return known[id] || null; }
    function mark(kind, extra) {
        return Object.assign({ id: kind, kind: kind, tier: L.KINDS[kind].tier, at: 0, title: L.nameOf(kind), detail: "", tone: "", icon: L.iconOf(kind), source: "", act: null, ask: null, open: L.KINDS[kind].open }, extra || {});
    }
    readonly property string kept: "Hidden while sharing your screen"

    function askOf(s) {
        const own = AgentAnswers.askFor(s);
        if (own) return { what: own.what, tool: own.tool, kind: own.kind, src: "own", key: own.id, id: own.id, until: own.until * 1000, canAllow: !own.cut, exact: true };
        const raw = s.pane && s.pane.raw ? s.pane.raw : null, req = s.t3 && s.t3.request ? s.t3.request : null;
        const kitty = !!raw && Kittymux.canAnswer(raw), hook = kitty ? Kittymux.askFor(raw) : null;
        if (!kitty && !req) return null;
        const what = String(hook ? hook.what : kitty ? raw.question : req.prompt || "");
        return { what: what, tool: hook ? String(hook.tool || "") : "", kind: kitty ? "" : String(req.kind || ""), src: kitty ? "kitty" : "t3",
                 key: kitty ? String(raw.key) : String(req.id || ""), id: hook ? String(hook.id || hook.until || "") : kitty ? "" : String(req.id || ""),
                 until: hook && hook.until ? hook.until * 1000 : 0, canAllow: what.trim() !== "" && what.length < 2000 };
    }
    function agentThings(out) {
        const all = Agents.sessions, needs = all.filter(s => s.state === "needs");
        for (const s of needs) {
            const ask = hidden ? null : askOf(s);
            out.push(mark("ask", { id: "ask:" + s.key, at: s.t || 0, tone: "needs", session: s, source: AgentArt.mark(s.agent), ask: ask,
                title: hidden ? "An agent needs you" : String(s.title || "") || L.nameOf("ask"),
                detail: hidden ? kept : ask ? L.nameOf("ask") : String(s.question || "") || L.nameOf("ask") }));
        }
        const failed = all.filter(s => s.state === "error").length, working = all.filter(s => s.state === "working"), done = Math.max(0, Agents.finished - failed);
        if (!failed && !working.length && !done) return;
        const one = working.length === 1 && !failed ? working[0] : null;
        const lead = one || all.find(s => s.state === "error") || working[0] || all.find(s => s.state === "done") || null;
        const words = [failed ? failed + " failed" : "", working.length ? working.length + " working" : "", done ? done + " done" : ""].filter(x => x);
        out.push(mark("agents", { tier: failed ? L.NEEDS : working.length ? L.RUNNING : L.AMBIENT, tone: failed ? "bad" : working.length ? "" : "done",
            source: lead ? AgentArt.mark(lead.agent) : "", session: failed ? Agents.nextError : null,
            title: one && !hidden && one.title ? String(one.title) : L.nameOf("agents"), detail: words.join(" · "),
            act: failed ? { word: "Go to it", icon: "arrow-square-out" } : null }));
    }
    function collect() {
        if (staged) return L.byNeed((staged.things || []).map(t => mark(t.kind, t)).filter(t => !up || t.id !== staged.gone));
        const out = [], hide = hidden, V = DictationLive;
        if (Island.authPending !== "") out.push(mark("auth", { tone: "needs", detail: "An app is waiting for your password" }));
        agentThings(out);
        if (Alerts.active.length) {
            const a = Alerts.active.find(x => x.level === "crit") || Alerts.active[0], crit = a.level === "crit";
            out.push(mark("sys", { tier: crit ? L.NEEDS : L.AMBIENT, tone: crit ? "bad" : "needs", title: String(a.title || L.nameOf("sys")),
                detail: [String(a.detail || ""), Alerts.active.length > 1 ? (Alerts.active.length - 1) + " more" : ""].filter(x => x).join(" · "), panel: a.panel || "system" }));
        }
        if (V.live || V.writing || V.commanding || V.asking)
            out.push(mark("vox", { tier: V.asking ? L.NEEDS : L.RUNNING, tone: V.asking ? "needs" : "vox", title: V.said || L.nameOf("vox"),
                detail: hide ? kept : V.app ? L.nameOf("vox") + " · " + V.app : L.nameOf("vox"), act: V.live ? { word: "Finish", icon: "check" } : null }));
        if (Clipboard.recSince > 0)
            out.push(mark("rec", { tone: "rec", title: Clipboard.recStopping ? "Saving the recording" : Clipboard.recPaused ? "Recording paused" : L.nameOf("rec"),
                detail: Clipboard.recKnown ? Clipboard.recordedOn.join(" and ") : "Screen", act: Clipboard.recStopping ? null : { word: "Stop", icon: "stop" } }));
        if (Meeting.active)
            out.push(mark("meet", { tone: "rec", title: !hide && Meeting.title ? Meeting.title : L.nameOf("meet"), detail: Meeting.paused ? "Paused" : "Recording the meeting",
                act: { word: Meeting.paused ? "Resume" : "Pause", icon: Meeting.paused ? "play" : "pause" } }));
        if (Notifs.shareKnown && Notifs.dndMute && !(Clipboard.recSince > 0)) out.push(mark("share", { tone: "needs", detail: "Notifications are held" }));
        for (const t of Timers.timers)
            out.push(mark("timer", { id: t.pomo ? focus : "timer:" + t.id, timer: t.id, at: t.end, tone: "timer", title: hide && !t.pomo ? L.nameOf("timer") : t.pomo ? turned || Timers.phaseName(t.pomo) : t.label || L.nameOf("timer"),
                detail: t.pausedAt ? "left, paused" : "left", act: { word: t.pausedAt ? "Resume" : "Pause", icon: t.pausedAt ? "play" : "pause" } }));
        if (Media.active && Settings.restMedia)
            out.push(mark("music", { tier: Media.playing ? L.RUNNING : L.AMBIENT, source: hide ? "" : Media.cover || "", title: hide ? L.nameOf("music") : Media.title(Media.active) || Media.active.identity || L.nameOf("music"),
                detail: hide ? kept : Media.playing ? Media.byline(Media.active) : ["Paused", Media.byline(Media.active)].filter(x => x).join(" · "),
                act: { word: Media.playing ? "Pause" : "Play", icon: Media.playing ? "pause" : "play" } }));
        if (Activities.shazamListening || Activities.shazamFound)
            out.push(mark("shazam", { title: Activities.shazamFound ? String(Activities.shazamFound.title || L.nameOf("shazam")) : "Listening for a song",
                detail: L.nameOf("shazam"), act: Activities.shazamListening ? { word: "Stop", icon: "stop" } : null }));
        if (Updates.running) out.push(mark("updates", { tier: L.RUNNING, title: "Updating", detail: Updates.phaseLabel || "" }));
        else if (Updates.fresh) {
            const missed = Updates.checkMissed && !Updates.checking;
            out.push(mark("updates", { title: Updates.total === 1 ? "1 update" : Updates.total + " updates",
                detail: missed ? (Updates.cutOff ? Updates.cutOff.title : "The latest check didn’t finish") : "Ready to install",
                act: Updates.checking ? { word: "Checking", icon: "arrow-clockwise", busy: true } : { word: missed ? "Try again" : "Check again", icon: "arrow-clockwise" } }));
        }
        else if (Sweep.fresh) out.push(mark("updates", { title: "Reclaimable build files", icon: "broom", detail: Sweep.tip || Sweep.compact, panel: "sweep" }));
        else if (Updates.restartPending) out.push(mark("updates", { title: Updates.restartReview ? "Review update" : "Restart when ready", detail: Updates.restartSummary || "" }));
        const lim = Settings.limitAlerts ? Limits.carouselWith(Agents.extraLimited) : [];
        if (lim.length) {
            const p = lim[0];
            out.push(mark("limits", { tone: p.tone === "out" ? "bad" : "needs", source: p.brand || "", limit: p.id || "", title: [String(p.name || L.nameOf("limits")), p.windowLabel || ""].filter(x => x).join(" · "),
                detail: [p.tone === "near" ? (p.usedPct ? p.usedPct + "% used" : "Almost out") : p.resetsAt > Limits.now ? "Back in " + p.label : "Out", lim.length > 1 ? (lim.length - 1) + " more" : ""].filter(x => x).join(" · "),
                act: Limits.refreshing ? { word: "Refreshing", icon: "arrow-clockwise", busy: true } : { word: "Refresh", icon: "arrow-clockwise" } }));
        }
        if (Island.calcPin) out.push(mark("calc", { title: hide ? L.nameOf("calc") : String(Island.calcPin.value), detail: hide ? kept : String(Island.calcPin.expr || ""), act: { word: "Copy", icon: "copy" } }));
        if (Island.shelfFiles.length) {
            const n = Island.shelfFiles.length;
            out.push(mark("shelf", { title: n === 1 ? "1 kept file" : n + " kept files", detail: hide ? kept : Island.shelfFiles.slice(0, 3).map(p => String(p).replace(/\/+$/, "").split("/").pop()).join(", ") }));
        }
        for (const u of UserCapsules.items)
            out.push(mark("custom", { id: "custom:" + u.name, name: u.name, tone: ({ green: "done", orange: "needs", red: "bad" })[u.tone] || "", title: hide ? L.nameOf("custom") : String(u.text || u.name), detail: hide ? kept : String(u.detail || "") }));
        if (Caffeine.on) out.push(mark("caffeine", { title: Caffeine.label, icon: Caffeine.icon, tone: "awake", detail: Caffeine.endsText || "On", act: { word: "Turn off", icon: "x" } }));
        const mins = Switcher.minimized;
        if (mins.length) out.push(mark("min", { title: mins.length === 1 ? "1 minimized window" : mins.length + " minimized windows", detail: hide ? kept : mins.slice(0, 3).map(w => String(w.title || Switcher.classOf(w))).join(", "),
            act: { word: "Bring back", icon: "arrow-u-up-left" } }));
        return L.byNeed(out);
    }
    function timeOf(t, now) {
        if (!t) return "";
        if (staged) return String(t.time || "");
        if (t.kind === "timer") { const x = Timers.timers.find(y => y.id === t.timer); return x ? Timers.clock(Timers.remaining(x)) : ""; }
        if (t.kind === "rec") return Clipboard.recSince > 0 ? Clipboard.recClock(Clipboard.recElapsed) : "";
        if (t.kind === "meet") return Meeting.active ? Meeting.clock(now) : "";
        if (t.kind === "vox") return DictationLive.live ? DictationLive.clock : "";
        if (t.kind === "updates") return Updates.running ? Math.round(Updates.progress * 100) + "%" : "";
        if (t.kind === "ask") return t.at ? AgentLogic.until(now, t.at) : "";
        return "";
    }
    function answerOf(t) {
        if (!t || !t.ask) return null;
        return ({ t3: T3Code, own: AgentAnswers }[t.ask.src] || Kittymux).answers[t.ask.key] || null;
    }

    function endOf(t) { return L.endingOf(t.kind, staged ? staged.facts || {} : factsOf(t)); }
    function factsOf(t) {
        const k = t.kind, U = Updates, a = k === "ask" ? answerOf(t) : null;
        if (k === "timer") return { rang: !!rung[t.id] };
        if (k === "rec") return { saved: !!Clipboard.recSaved };
        if (k === "ask") return { answer: a ? String(a.done || "") : "" };
        if (k === "vox") return DictationLive.onStage && !hidden ? { said: DictationLive.said, tone: D.tone(DictationLive.phase) } : {};
        if (k === "updates") return { ran: t.tier === L.RUNNING, ok: !!U.result && U.result.ok !== false && !U.runError, none: U.total === 0 && !U.checkMissed };
        return {};
    }
    function answered(kind, word) {
        if (!up) return;
        did = { kind: kind, word: word };
        didFor.restart();
    }
    Timer { id: didFor; interval: Theme.copiedMs; onTriggered: root.did = null }
    Timer { id: answerBy; interval: Theme.answerMs; onTriggered: root.late = true }
    function expectAnswer(kind, t) {
        const on = L.unanswered(kind) ? t || collect().find(x => x.kind === kind) : null;
        forget();
        if (!on || !on.act || on.act.busy) return;
        tried = { id: on.id, kind: kind, word: on.act.word };
        answerBy.restart();
    }
    function forget() { answerBy.stop(); late = false; tried = null; }
    function forgetDone() { if (outcome === "done") forget(); }
    function tellFailed() {
        if (failed === "") return;
        if (up) { touch(); return; }
        Moments.show({ kind: "unanswered", glyph: L.iconOf(tried.kind), label: failed, value: "", ring: -1, tone: Theme.orange }, Theme.undoMs);
        forget();
    }
    Connections {
        target: Timers
        function onFinished(t) {
            if (!root.up) return;
            if (!t.pomo) { root.rung = Object.assign({}, root.rung, { ["timer:" + t.id]: true }); return; }
            root.turned = Timers.phaseName(t.pomo);
            turnedFor.restart();
        }
    }
    Timer { id: turnedFor; interval: Theme.copiedMs; onTriggered: root.turned = "" }
    Timer { id: tickedFor; interval: Theme.copiedMs; onTriggered: { root.fading = true; fadedFor.restart(); } }
    Timer { id: fadedFor; interval: Theme.exitMs; onTriggered: root.untick() }
    function untick() {
        tickedFor.stop();
        fadedFor.stop();
        fading = false;
        if (!Object.keys(ticked).length) return;
        ticked = {};
        const r = L.sync(row, things.map(t => t.id), leaving);
        settle(r);
    }
    Connections {
        target: Updates
        function onCheckingChanged() {
            if (Updates.checking || root.asked !== "updates") return;
            root.asked = "";
            Qt.callLater(() => { if (!Updates.checkMissed) root.answered("updates", "Checked"); });
        }
    }
    Connections {
        target: Limits
        function onRefreshed() { if (root.asked === "limits") { root.asked = ""; if (root.tried && root.tried.kind === "limits") root.forget(); root.answered("limits", "Refreshed"); } }
    }

    function take() {
        if (!up) return;
        const now = things.map(t => t.id), next = Object.assign({}, known);
        for (const t of things) next[t.id] = t;
        const ends = L.ticks(ticked, row, now, leaving, id => known[id] ? endOf(known[id]) : null);
        if (Object.keys(ends).some(id => !ticked[id])) { fading = false; fadedFor.stop(); if (!(staged && staged.gone)) tickedFor.restart(); }
        ticked = ends;
        known = next;
        const r = L.sync(row, now, leaving, Object.keys(ends));
        settle(r);
        if (r.ended) { if (!goodbye.running && !(staged && staged.gone)) { goodbye.restart(); touch(); } } else goodbye.stop();
        if (!r.keys.length) cancel();
    }
    function settle(r) {
        const was = row.keys.indexOf(row.at), is = r.keys.indexOf(r.at), left = {};
        for (const id of r.keys) if (known[id]) left[id] = known[id];
        known = left;
        row = r;
        if (was >= 0 && is >= 0 && is !== was) shift(is - was);
    }
    function shift(by) {
        turn += by;
        if (dragging) { raw += by; from += by; }
        shifted(by);
    }
    onThingsChanged: if (up) Qt.callLater(take)
    Timer {
        id: goodbye
        interval: root.answerOf(root.current) || root.ending && root.ending.stays ? Theme.copiedMs : Theme.stepMs
        onTriggered: {
            if (!root.up || !root.row.ended) return;
            if (root.dragging) { restart(); return; }
            const now = root.things.map(t => t.id), to = L.neighbour(root.row.keys, now, root.row.at);
            if (to === "") { root.cancel(); return; }
            root.go(to);
        }
    }
    function landed() {
        if (dragging) return;
        if (ring) {
            const by = index - turn;
            ring = false;
            if (by) { turn = index; shifted(by); }
        }
        if (leaving !== "") { leaving = ""; take(); }
    }

    function start(id) {
        const list = collect();
        if (!list.length) return false;
        const m = {};
        for (const t of list) m[t.id] = t;
        known = m;
        leaving = "";
        ring = false;
        dragging = false;
        acted = false;
        rung = {};
        did = null;
        asked = "";
        turned = "";
        ticked = {};
        fading = false;
        const ids = list.map(t => t.id), at = id === "last" ? ids[ids.length - 1] : ids.includes(id) ? id : (list.find(t => t.kind === id) || list[0]).id;
        row = { keys: ids, at: at, ended: false };
        turn = ids.indexOf(at);
        seen = turn;
        openedAt = Date.now();
        movedAt = 0;
        up = true;
        touch();
        return true;
    }
    function show(id, screenName) {
        if (!start(id || "")) return false;
        byKey = true;
        screen = screenName || Screens.focusedName;
        Island.open("live", screenName || "", "key");
        return true;
    }
    function peek(kind, screenName) {
        if (up) return true;
        if (Island.panel !== "" || Island.authShowing || !start(kind || "")) return false;
        byKey = false;
        screen = screenName;
        reaching(screenName);
        Island.preview("live", screenName);
        return true;
    }
    function nothing() {
        Moments.show({ kind: "live", glyph: "moon", label: "Nothing live", value: "", ring: -1, tone: Theme.textPrimary }, Theme.copiedMs);
    }
    function press(dir) {
        if (!keyDown) { keyDown = true; downAt = Date.now(); acted = false; }
        if (up) {
            if (Island.previewing && Island.panel === "live") Island.open("live", screen, "key");
            byKey = true;
            if (count < 2) cancel();
            else move(dir, true);
        } else if (!show(dir < 0 ? "last" : "", "")) nothing();
    }
    function letGo() {
        const did = L.letGo({ open: up, heldMs: Date.now() - downAt, acted: acted || !keyDown, canOpen: !!current && current.open !== "" && !row.ended });
        keyDown = false;
        if (did === "open") openCurrent("key");
        else if (did === "close") cancel();
        else if (up) touch();
    }
    function move(dir, round) {
        if (!up) return;
        touch();
        const s = L.step(round ? turn : index, count, dir, round);
        if (s.bump) { bumped(s.bump); return; }
        if (round) {
            if (s.turn < 0 || s.turn > count - 1) ring = true;
            turn = s.turn;
            settleOn(L.wrap(s.turn, count));
        } else go(keys[s.turn]);
    }
    function go(id) {
        const i = keys.indexOf(id);
        if (i < 0) return;
        touch();
        if (ring) { const by = index - turn; ring = false; turn = index; shifted(by); }
        turn = i;
        settleOn(i);
    }
    function settleOn(i) {
        const id = keys[i];
        if (id === undefined || id === row.at) return;
        movedAt = Date.now();
        if (row.ended) { leaving = row.at; goodbye.stop(); }
        row = { keys: keys, at: id, ended: !things.some(t => t.id === id) };
        if (row.ended && !(staged && staged.gone)) goodbye.restart();
    }
    function nth(n) { const id = L.nth(keys, n); if (id === "") { touch(); bumped(1); } else go(id); }
    function edge(dir) { if (count) go(keys[dir < 0 ? 0 : count - 1]); }

    property bool dragging: false
    property real from: 0
    property real raw: 0
    property var samples: []
    readonly property real finger: L.band(raw, count)
    function drag(left) {
        if (!up || count < 2) return;
        if (!dragging) {
            if (ring) landed();
            from = seen;
            raw = seen;
            samples = [];
            dragging = true;
        }
        raw += left / Math.max(1, cardW);
        const now = Date.now();
        samples = samples.filter(s => now - s.t <= 100).concat([{ t: now, x: raw }]);
        settleOn(L.clamp(Math.round(raw), count));
        touch();
        lift.restart();
    }
    readonly property real speed: {
        const a = samples[0], b = samples[samples.length - 1];
        return a && b && b.t > a.t ? (b.x - a.x) / (b.t - a.t) * 1000 : 0;
    }
    function drop() {
        lift.stop();
        if (!dragging) return;
        const last = samples[samples.length - 1], v = last && Date.now() - last.t <= 100 ? speed : 0;
        const to = L.release({ from: Math.round(from), pos: finger, v: v, n: count, far: Theme.swipeThreshold / Math.max(1, cardW), flick: Theme.swipeFlick * 1000 / Math.max(1, cardW) });
        flung = v;
        turn = to;
        dragging = false;
        settleOn(to);
    }
    property real flung: 0
    Timer { id: lift; interval: 120; onTriggered: root.drop() }
    function scroll(left, kind, screenName) {
        if (!up && !(left !== 0 && canCycle() && peek(kind, screenName))) return false;
        drag(left);
        return true;
    }
    function notch(dir, kind, screenName) {
        if (!up) return canCycle() && peek(kind, screenName);
        move(dir, false);
        return true;
    }
    function swipe(dx, vx, kind, screenName) {
        const dir = Math.abs(vx) >= Theme.swipeFlick * 600 ? -Math.sign(vx) : Math.abs(dx) >= Theme.swipeThreshold * 0.65 ? -Math.sign(dx) : 0;
        if (!dir || up || !canCycle() || !peek(kind, screenName)) return false;
        move(dir, false);
        return true;
    }
    function canCycle() { return collect().length > 1; }

    function openCurrent(how) {
        const t = current, on = Island.screen || screen;
        if (!t || row.ended) return;
        if (t.open === "") { act(); return; }
        const via = how || "pointer";
        cancel();
        if (staged) return;
        openThing(t, on, via);
    }
    function openThing(t, on, via) {
        const k = t.kind;
        if (k === "auth") Island.summonAuth(on);
        else if (k === "ask") Agents.go(t.session);
        else if (k === "vox") DictationLive.open(on);
        else if (k === "meet") Meeting.openOn(on);
        else if (k === "share" || k === "caffeine") Notifs.openControls("", via, on);
        else if (k === "shazam") Activities.shazamOpen(on);
        else if (k === "shelf") Island.shelfShow(on);
        else if (k === "custom") UserCapsules.activate(t.name);
        else if (k === "calc") { Island.prefill = "= " + (Island.calcPin ? Island.calcPin.expr : ""); Island.open("launcher", on, via); }
        else if (k === "limits") { if (t.limit) Limits.usageTab = t.limit; Island.open("usage", on, via); }
        else if (k === "min") { if (Switcher.minimizedCount === 1) Switcher.restoreAddress(Switcher.minimized[0].address); else Switcher.beginMinimized(); }
        else if (k === "timer") { Timers.chosen = t.timer || 0; Island.open("timer", on, via); }
        else Island.open(t.panel || ({ music: "media", agents: "agents", updates: "updates", sys: "system" })[k], on, via);
    }
    function act() {
        const t = current;
        if (!t || !t.act || t.act.busy || ending) return;
        acted = true;
        touch();
        if (!staged) actOn(t.kind, t);
    }
    function actOn(kind, t) {
        expectAnswer(kind, t);
        if (kind === "music") { if (Media.active) Media.active.togglePlaying(); }
        else if (kind === "timer") { const id = t ? t.timer : Timers.next ? Timers.next.id : 0; if (id) Timers.toggle(id); }
        else if (kind === "rec") { if (Clipboard.recSince > 0) Clipboard.stopRecording(); }
        else if (kind === "meet") Meeting.togglePause();
        else if (kind === "vox") DictationLive.finish();
        else if (kind === "shazam") Activities.shazamStop();
        else if (kind === "updates") { if (Updates.running || !Updates.fresh) return false; asked = "updates"; Updates.check(); }
        else if (kind === "limits") { asked = "limits"; Limits.refresh(); }
        else if (kind === "caffeine") Caffeine.stop();
        else if (kind === "calc") copyCalc();
        else if (kind === "agents") { cancel(); Agents.goError(); }
        else if (kind === "min") { const w = Switcher.minimized[0]; cancel(); if (w) Switcher.restoreAddress(w.address); }
        else return false;
        return true;
    }
    function copyCalc() {
        const pin = Island.calcPin;
        if (!pin) return;
        Clipboard.copyText(String(pin.value).replace(/,(?=\d{3})/g, ""));
        if (showing) { answered("calc", "Copied"); return; }
        Moments.show({ kind: "copied", glyph: "copy", label: "Copied", value: String(pin.value), ring: -1, tone: Theme.textPrimary }, Theme.copiedMs);
    }
    function answer(choice) {
        const t = current;
        if (!t || !t.ask || row.ended) return;
        acted = true;
        touch();
        if (staged || !t.session) return;
        if (t.ask.src === "own") AgentAnswers.answer(t.ask.key, choice, t.ask.what);
        else if (t.ask.src === "kitty") Kittymux.answer(t.session.pane.raw, choice);
        else T3Code.answer(t.session.thread, t.ask.key, choice === "allow" ? "accept" : "decline");
    }
    function space(repeat, readable) {
        const t = current, now = Date.now();
        return !t || ending ? "" : L.spaceDoes({ repeat: repeat, sinceOpenMs: now - openedAt, sinceMoveMs: now - movedAt, ask: !!t.ask, canAllow: readable, word: t.act && !t.act.busy ? t.act.word : "" });
    }

    property int touches: 0
    function touch() { touches++; if (idle.running) idle.restart(); }
    Timer {
        id: idle
        interval: root.current && root.current.tier === L.NEEDS ? Theme.undoMs * 2 : Theme.undoMs
        running: root.showing && !root.keyDown && !root.over && !root.dragging && !root.pressing && !root.staged
        onTriggered: root.cancel()
    }
    function cancel() {
        if (!up) return;
        finish();
        if (Island.panel === "live") Island.close();
    }
    function finish() {
        up = false;
        if (failed !== "") forget();
        over = false;
        pressing = false;
        dragging = false;
        ring = false;
        leaving = "";
        turned = "";
        ticked = {};
        fading = false;
        turnedFor.stop();
        tickedFor.stop();
        fadedFor.stop();
        goodbye.stop();
        lift.stop();
    }
    onStagedChanged: {
        if (!staged) { finish(); return; }
        start(staged.at || "");
        byKey = staged.key !== false;
    }
    Connections {
        target: Island
        function onPanelChanged() {
            if (Island.panel === "live") { if (!root.up && !root.start("")) Qt.callLater(Island.close); }
            else if (root.up && !root.staged) root.finish();
        }
    }
}
