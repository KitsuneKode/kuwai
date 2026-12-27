// Test hook (docs/ROADMAP.md, Phase 1): put the island and its services in
// any state without the hardware or the event, for screenshots and checks.
//
//   qs ipc -p <shell> call test moment   KIND LABEL VALUE   (a moment for 4 s)
//   qs ipc -p <shell> call test alert    warn|crit TITLE    (a warning, until clear)
//   qs ipc -p <shell> call test agents   N WAITING          (N agents working, WAITING of them waiting)
//   qs ipc -p <shell> call test timer    SECONDS LABEL
//   qs ipc -p <shell> call test card     alarm|reminder|timer TITLE   (the island's card, silent)
//   qs ipc -p <shell> call test clear                       (back to the real state)
//   qs ipc -p <shell> call test collect                     (run the JS garbage collector)
//   qs ipc -p <shell> call test gallery  [on|off]           (the design system on one sheet; no keyboard)
//   qs ipc -p <shell> call test settings N                  (the Settings panel on page N, no keyboard; -1 closes)
//   qs ipc -p <shell> call test compile  modules/x/Y.qml    (compiles it, makes nothing: "ok" or the error)
//   qs ipc -p <shell> call test peek     SCREEN short|long [expanded]   (a sample notification in that
//                                                          screen's notch; no pointer, no keyboard, no D-Bus)
// (Notification bursts: bin/kuwai-fixture, through the real D-Bus path.)
//
// Same reach as every other `qs ipc` call: your own user only.
import QtQuick
import Quickshell
import Quickshell.Io
import qs.components
import qs.config
import qs.services
import "../services/outputs.mjs" as OutputsLogic
import "../services/companionReactions.mjs" as CompanionLogic

Scope {
    id: hook
    property bool testing: false
    property var realFeed: null
    property var demoTimers: []
    property var voxWas: null
    property int beatAgents: 0
    property var churned: ({ feed: 0, running: 0, sessions: 0, items: 0, tally: 0 })
    Connections { target: Kittymux; function onFeedChanged() { hook.churned.feed++; } function onRunningChanged() { hook.churned.running++; } }
    Connections { target: Agents; function onSessionsChanged() { hook.churned.sessions++; } function onItemsChanged() { hook.churned.items++; } function onTallyChanged() { hook.churned.tally++; } }
    Timer {
        interval: 1000
        repeat: true
        running: hook.beatAgents > 0
        onTriggered: {
            const t = Date.now() / 1000, names = ["claude", "codex", "agy", "opencode", "gemini"], agents = [];
            for (let i = 0; i < hook.beatAgents; i++)
                agents.push({ key: "beat" + i, agent: names[i % names.length], brand: names[i % names.length], title: "Test task " + (i + 1),
                              tab_title: "test", cwd: "~/Projects/test", state: i === 0 ? "waiting" : "working", since: 1796000000,
                              question: i === 0 ? "Allow Bash: npm test?" : "", progress: null, account: "",
                              action: { op: "jump", pid: 4000 + i, w: String(i) }, published_at: t });
            Kittymux.load(JSON.stringify({ version: 1, t: t, agents: agents, needs_you: 1 }));
        }
    }
    LazyLoader { id: galleryLoader; active: false; Gallery {} }
    property int settingsPage: 0
    property string settingsQuery: ""
    LazyLoader { id: settingsLoader; active: false; SettingsPreview { page: hook.settingsPage; query: hook.settingsQuery } }
    IpcHandler {
        target: "test"
        function fox(pose: string): string {
            if (pose === "off") { Fox.drop(); return "gone"; }
            if (pose === "why") return JSON.stringify({ why: Fox.why, barred: Fox.barred, cue: Fox.cue, on: Fox.on });
            Fox.show({ pose: ({ finish: "done", turn: "look" })[pose] || pose, act: pose === "finish" ? "finish" : "", hold: 0, rank: 9 }, "");
            return Fox.screen;
        }
        function companion(action: string, arg: string): string {
            if (action === "off") { Companion.clearStage(); return "gone"; }
            if (action === "list") return JSON.stringify(CompanionLogic.REACTIONS);
            if (action === "stats") return JSON.stringify(Companion.stats());
            if (action === "fire") {
                const ok = Companion.hear({ kind: arg || "agent_waiting", key: "test:" + Date.now(), seconds: 600, verified: true }, "");
                return JSON.stringify({ ok: ok, why: Companion.why, reaction: Companion.cue ? Companion.cue.reaction : "" });
            }
            if (action === "stage" || action === "play") {
                let opts = { place: "under", hold: 0 };
                let name = arg || "agent_waiting";
                if (name.startsWith("{")) {
                    try {
                        const d = JSON.parse(name);
                        name = String(d.reaction || "agent_waiting");
                        opts = Object.assign({ place: "", hold: 0 }, d);
                        if (opts.at !== undefined) {
                            if (typeof opts.at !== "number" || !Number.isFinite(opts.at)) delete opts.at;
                            else opts.at = Math.max(0, Math.min(CompanionLogic.MAX_POSE_S, opts.at));
                        }
                    } catch (e) { return "bad json"; }
                }
                return Companion.stage(name, opts) ? Companion.screen : "unknown";
            }
            return "unknown";
        }
        function moment(kind: string, label: string, value: string): void {
            const tone = { focus: Theme.focus, battery: Theme.red, timer: Theme.green, agent: Theme.orange }[kind] || Theme.textPrimary;
            Moments.show({ kind: kind, glyph: "headphones", label: label, value: value, ring: -1, tone: tone }, 4000);
        }
        function alert(level: string, title: string): void {
            Alerts.active = [{ id: "test", level: level === "crit" ? "crit" : "warn", glyph: "\u{f050f}", title: title, detail: "test" }];
        }
        function banner(level: string, title: string, detail: string): void { Alerts.say({ id: "test", level: level, glyph: "\u{f035b}", title: title, detail: detail }); }
        function failed(title: string, still: string, act: string): void { Moments.failed({ key: "test", label: title, still: still, act: act ? [act, () => {}] : undefined }); }
        function agents(n: int, waiting: int): void {
            // The agents.json shape (kittymux plan 014); the real feed comes back on clear.
            if (!hook.testing) { hook.realFeed = Kittymux.feed; hook.testing = true; Kittymux.feedPinned = true; }
            const names = ["claude", "codex", "agy", "opencode", "gemini"];
            const list = [];
            for (let i = 0; i < n; i++) {
                const name = names[i % names.length];
                list.push({ key: "test" + i, agent: name, brand: name, title: "Test task " + (i + 1),
                            tab_title: "test", cwd: "~/Projects/test", state: i < waiting ? "waiting" : "working",
                            question: i < waiting ? "Allow Bash: npm run build -- --watch in ~/Projects/test?" : "" });
            }
            Kittymux.feed = { version: 1, agents: list };
        }
        // A panel as a preview (no keyboard focus, so typing stays where it
        // is): `test preview agents DP-3`. `island close` puts it away.
        function preview(panel: string, screen: string): void { Island.preview(panel, screen); }
        function switcher(): string {
            return JSON.stringify({ active: Switcher.active, shown: Switcher.shown, scope: Switcher.scope, index: Switcher.index, list: Switcher.list.map(t => t.title || ""), mru: Switcher.mru.slice(0, 6) });
        }
        // The theme picker on one of its tabs (themes, wallpapers, live,
        // saver), as a preview: `test themes saver DP-3`.
        function themes(mode: string, screen: string): void { Island.themeMode = mode || "themes"; Island.preview("theme", screen); }
        // Agents in given states, comma-separated (working, waiting, done,
        // limited, error): `test agentStates "working,limited,error"`.
        function agentStates(states: string): void {
            if (!hook.testing) { hook.realFeed = Kittymux.feed; hook.testing = true; Kittymux.feedPinned = true; }
            const names = ["claude", "codex", "agy", "cursor", "gemini"];
            Kittymux.feed = { version: 1, agents: states.split(",").map((st, i) => ({
                key: "test" + i, agent: names[i % names.length], brand: names[i % names.length], title: "Test task " + (i + 1),
                tab_title: "test", cwd: "~/Projects/test", state: st.trim(),
                limit_reset: st.trim() === "limited" ? Math.round(Date.now() / 1000) + 5400 : undefined, account: st.trim() === "limited" ? "personal" : "", error: st.trim() === "error" ? "crashed" : undefined })) };
        }
        // Panels load on first open, so a broken one hides until then; this
        // compiles a file (types, imports, syntax) without creating it.
        function compile(file: string): string {
            const c = Qt.createComponent(Quickshell.shellDir + "/" + file, Component.PreferSynchronous);
            const r = c.status === Component.Ready ? "ok" : c.status === Component.Error ? c.errorString() : "status " + c.status;
            c.destroy();
            return r;
        }
        function idle(): string {
            return JSON.stringify({ enabled: Idle.enabled, caffeine: Caffeine.on, awake: Idle.awake, watching: Idle.watching,
                warning: Idle.warning, fading: Idle.fading, resting: Idle.lockResting, locked: Saver.locked, saver: Saver.showing, mediaKeyAt: Saver.mediaKeyAt, steps: Idle.steps });
        }
        function gallery(state: string): void { galleryLoader.active = state !== "off"; }
        function kura(state: string): void {
            if (state === "clear" || state === "") { Kura.pinned = false; Kura.peekEnd(); Kura.reset(); return; }
            try { Kura.stage(JSON.parse(state)); } catch (e) { console.warn("test kura: " + e); }
        }
        function dropFiles(paths: string): void { Island.stageShelf({ mode: "keep", paths: String(paths).split(/[,\n]/).map(p => p.trim()).filter(p => p.startsWith("/")) }); }
        function settings(page: int): void { hook.settingsPage = page; settingsLoader.active = page >= 0; }
        // The same, with words in its search: `test settingsSearch "hover delay"`.
        function settingsSearch(q: string): void { hook.settingsQuery = q; settingsLoader.active = true; }
        function dragOver(x: real, y: real, kind: string): void { Island.dragStage = kind ? { x: x, y: y, kind: kind } : null; }
        // An alarm / reminder / timer card (AlarmCard), silent; its buttons only close it.
        function card(kind: string, title: string): void {
            if (kind === "output") {
                const c = OutputsLogic.askCard({ name: "test-buds", kind: "bluetooth", title: title || "Sony WF-C510", glyph: "\u{f184f}" });
                c.key = "test-output";
                c.battery = 0.8;
                c.act = { secondary: ["Not now", () => {}], primary: ["Play", () => {}] };
                Moments.showCard(c, 12000);
                return;
            }
            const sub = { alarm: "07:30 · Alarm", reminder: "Reminder · now", timer: "Timer · 10 min done" }[kind] || "";
            const act = kind === "alarm" ? { secondary: ["Snooze", () => {}], primary: ["Stop", () => {}] }
                      : kind === "reminder" ? { secondary: ["Later", () => {}], primary: ["Done", () => {}] }
                      : { secondary: ["Repeat", () => {}], primary: ["Done", () => {}] };
            Moments.showCard({ key: "test-" + kind, kind: kind, id: Date.now(), title: title, sub: sub, act: act }, 12000);
        }
        function meeting(state: string, text: string): void {
            if (state === "offer") {
                Moments.showCard({ key: "test-meeting", kind: "meeting", id: Date.now(), title: text || "Weekly sync", sub: "Record this meeting?",
                                   act: { secondary: ["Not now", () => {}], primary: ["Record", () => {}] } }, 12000);
                return;
            }
            if (state === "both" && hook.voxWas === null) { hook.voxWas = Activities.voxState; Activities.voxState = "recording"; Activities.voxSince = Date.now(); }
            Meeting.stage(state === "both" ? "recording" : state, text);
        }
        function timer(seconds: int, label: string): void { Timers.start(seconds, label); }
        function live(step: string): string {
            if (step === "press" || step === "back") Live.press(step === "back" ? -1 : 1);
            else if (step === "let-go") Live.letGo();
            return JSON.stringify({ up: Live.up, showing: Live.showing, at: Live.row.at, ended: Live.row.ended, keys: Live.keys, turn: Live.turn, seen: Live.seen, byKey: Live.byKey, keyDown: Live.keyDown, failed: Live.failed, moment: Moments.now ? String(Moments.now.label || "") : "", act: Live.current && Live.current.act ? Live.current.act.word : "", now: Live.collect().map(t => t.id) });
        }
        function demoTimer(seconds: int, label: string): void {
            Timers.start(seconds, label);
            const t = Timers.timers.filter(x => x.label === label).sort((a, b) => b.id - a.id)[0];
            if (t) hook.demoTimers = hook.demoTimers.concat([t.id]);
        }
        function feed(json: string): string {
            let f = null;
            try { f = JSON.parse(json); } catch (e) { return "not JSON"; }
            if (!f || !Array.isArray(f.agents)) return "no agents list";
            if (!hook.testing) { hook.realFeed = Kittymux.feed; hook.testing = true; Kittymux.feedPinned = true; }
            Kittymux.feed = { version: 1, agents: f.agents };
            return "ok";
        }
        function quiet(state: string): void {
            Alerts.quiet = state !== "off";
            if (!Alerts.quiet) return;
            Welcome.announced = true;
            Moments.now = null;
        }
        function bluetooth(json: string): string {
            if (json === "off") { BluetoothState.testStage = null; return "ok"; }
            let st = null;
            try { st = JSON.parse(json); } catch (e) { return "not JSON"; }
            if (!st || !Array.isArray(st.devices)) return "no devices list";
            const stage = { adapter: st.adapter || { enabled: true, discovering: false }, devices: [] };
            stage.devices = st.devices.map(d => Object.assign({}, d, {
                connect: () => {},
                disconnect: () => {},
                pair: () => {},
                forget: () => {
                    const now = BluetoothState.testStage;
                    if (now) BluetoothState.testStage = Object.assign({}, now, { devices: now.devices.filter(x => x.address !== d.address) });
                }
            }));
            BluetoothState.testStage = stage;
            return "ok";
        }
        // Memory: run the JS garbage collector now (for measuring what it frees).
        function collect(): void { gc(); }
        function said(): string { const h = Announce.host(); return JSON.stringify({ log: Announce.log, locked: Announce.locked, hosts: Announce.hosts.length, host: h ? h.Accessible.name : "" }); }
        function mediaStats(): string {
            return JSON.stringify({ requests: MediaFrame.generation, pending: !!MediaFrame.claimant, stored: !!MediaFrame.still, observers: Media.watchers });
        }
        function peek(screen: string, size: string, expanded: string): void {
            const long = size === "long";
            const body = long
                ? "Summary by CodeRabbit\n\n• New Features\n  • An optional pixel tab bar for vertical layouts, with project-grouped tabs, status, hover highlights and close controls.\n  • Groups fold and expand; the bar scrolls when tabs don't fit.\n  • Busy tabs ask before closing.\n\n• Documentation\n  • Setup and customisation for the pixel bar.\n  • HiDPI, glass and several kitty windows.\n  • One more line, so it runs past the cap and scrolls."
                : "Your build finished in 3 m 12 s. 1,801 tests passed.";
            Notifs.peekHeld = true;
            Notifs.peek = { app: "Test", status: "Mentioned you", title: long ? "Pixel tab bar (opt-in): the bar drawn as a picture, Rex-style" : "Build finished",
                            body: body, full: long ? body : "", time: Date.now(), test: true, actions: [] };
            Notifs.peekOn = screen;
            if (expanded === "expanded") Notifs.expandPeek();
        }
        function heartbeat(n: int): void { hook.beatAgents = Math.max(0, n); }
        function churn(): string {
            const out = JSON.stringify(hook.churned);
            hook.churned = { feed: 0, running: 0, sessions: 0, items: 0, tally: 0 };
            return out;
        }
        function power(kind: string, pct: int): void {
            const state = { charging: "charging", plugged: "pending-charge", full: "full", battery: "discharging" }[kind] || "";
            Battery.stage = { present: state !== "", laptop: true, percentage: Math.max(0, Math.min(100, pct)) / 100, state: state, onBattery: kind === "battery", timeToFull: kind === "charging" ? 2400 : 0, timeToEmpty: kind === "battery" ? 12000 : 0 };
        }
        function telemetry(json: string, kind: string): string {
            try { PowerProbe.show(JSON.parse(json)); } catch (e) { return "bad frame: " + e; }
            if (kind === "cpu" || kind === "gpu" || kind === "battery") Island.systemTab = "detail:" + kind;
            return "ok";
        }
        function plug(plug: string): void {
            if (plug === "done") Moments.powerCard("done");
            else Moments.plugMoment(plug === "out" ? "out" : "in");
        }
        function controls(optionsJson: string): string {
            let opts = {};
            if (optionsJson) {
                try { opts = JSON.parse(optionsJson); } catch (e) { opts = {}; }
            }
            return JSON.stringify(Controls.snapshot(opts));
        }
        function clear(): void {
            hook.beatAgents = 0;
            Island.dragStage = null;
            Battery.stage = null;
            if (PowerProbe.staged) PowerProbe.clear();
            Alerts.active = [];
            if (Notifs.peek && Notifs.peek.test) { Notifs.peekHeld = false; Notifs.peek = null; }
            Moments.now = null;
            if (Moments.card && String(Moments.card.key).indexOf("test-") === 0) Moments.dropCard();
            if (hook.testing) { Kittymux.feedPinned = false; Kittymux.feed = hook.realFeed; hook.testing = false; }
            for (const t of Timers.timers.slice()) if (/^test/i.test(t.label) || hook.demoTimers.indexOf(t.id) >= 0) Timers.cancel(t.id);
            hook.demoTimers = [];
            if (Meeting.staged) Meeting.stage("off");
            if (hook.voxWas !== null) { Activities.voxState = hook.voxWas; hook.voxWas = null; }
            BluetoothState.testStage = null;
            Companion.clearStage();
            Alerts.quiet = false;
        }
    }
}
