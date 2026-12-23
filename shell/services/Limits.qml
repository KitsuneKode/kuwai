pragma Singleton

// Usage limits, the way T3 Code shows them: providers, each with every
// signed-in account, each with its windows. Read-only, from T3 Code itself
// (bin/kuwai-usage --watch holds its config subscription: T3 Code pushes
// changes, nothing polls), or from kittymux when T3 Code isn't there.
//
//   providers: [{ driver, label, color, accounts: [{ key, name, email, plan,
//                note, credits, windows: [{ id, kind, label, used, resetsAt,
//                durationMins }] }] }]
//
// Connected while T3 Code or kittymux is there; with neither, nothing runs. If kuwai-usage
// dies the last state stays and it comes back with a backoff (2 s → 5 min);
// `down` says it isn't running, for the Usage panel's error and Retry.
//
// Limit alerts (Settings.limitAlerts, threshold Settings.limitThreshold):
//   approaching (≥ threshold)  one Moment per window per reset period
//   exhausted (100 %)          one Moment, then a mark on the notch
//                              (IslandRest) until it resets
//   reset                      a quiet Moment, the mark goes
// What was said is kept in ~/.local/state/kuwai/limits-told.json, so a
// restart doesn't say it again.
// (The pragma sits above this comment: Quickshell's scanner stops at the
// first brace, comments included.)
import QtQuick
import Quickshell
import qs.config
import Quickshell.Io
import "limits.mjs" as L
import "usage.mjs" as U
import "moments.mjs" as MomentsLogic
import "../config/agentRegistry.mjs" as R

Singleton {
    id: root
    signal nudged(bool reset)

    readonly property bool watching: true       // always (callers read it)
    property bool loaded: false                 // the first snapshot has arrived
    property var providers: []
    property string source: ""                 // t3 | t3-cached (T3 Code closed: its last view) | kittymux | none
    property real now: Date.now()               // advanced on each read and each minute tick, not per frame
    property string error: ""                   // why T3 Code isn't the source, if it isn't
    property real checkedAt: 0                  // when the source last read the providers (ms); 0: not said

    // kuwai-usage itself: alive, or down (died, waiting to come back).
    property bool alive: false
    property int fails: 0
    readonly property bool down: !alive && fails > 0

    // Something is showing a countdown (the Usage panel, the center's Agents
    // tab): the minute tick runs for it.
    property bool panelShown: false
    property bool centerShown: false

    readonly property string bin: Paths.bin + "/kuwai-usage"
    readonly property string toldPath: Paths.stateHome + "/kuwai/limits-told.json"

    // Every window, flat: [{ key, provider, account, window, used (0–1),
    // name ("Claude weekly"), level: "" | "approaching" | "exhausted" }].
    readonly property real threshold: Math.max(0.5, Math.min(0.99, (Settings.limitThreshold || 80) / 100))
    readonly property var windows: {
        const out = [];
        for (const p of providers)
            for (const a of p.accounts || [])
                for (const w of a.windows || []) {
                    const used = U.usedPct(w.used) / 100;
                    const over = !!w.resetsAt && w.resetsAt <= now;   // its reset passed; the data hasn't caught up
                    out.push({ key: alertKey(p, a, w), provider: p, account: a, window: w, used: over ? 0 : used,
                               name: shortName(p, w),
                               level: over ? "" : used >= 0.995 ? "exhausted" : used >= threshold ? "approaching" : "" });
                }
        return out;
    }
    readonly property var headlineWindows: windows.filter(x => !x.account.direct || x.provider.driver !== "kiro" || x.window === U.accountWindows(x.account.windows)[0])
    function accountKey(p, a) { return a.key || a.email || accountLabel(p, a); }
    readonly property var accountsBy: {
        const by = {};
        for (const p of providers) {
            const pid = p.driver || p.label;
            by[pid] = (p.accounts || []).map(a => ({
                key: accountKey(p, a), label: accountLabel(p, a), windows: U.accountWindows(a.windows || []),
                provider: p, account: a
            }));
        }
        return by;
    }
    readonly property var firstUse: {
        const by = {};
        for (const pid of Object.keys(accountsBy)) by[pid] = U.useFirst(accountsBy[pid], now);
        return by;
    }
    readonly property var longLimits: {
        const out = [];
        for (const pid of Object.keys(accountsBy)) {
            for (const a of accountsBy[pid]) {
                const w = U.longOf(a.windows);
                if (!w) continue;
                const p = a.provider;
                out.push({ key: alertKey(p, a.account, w), pid, acct: pid + "|" + a.key, provider: p, account: a.account,
                           window: w, name: shortName(p, w), forecast: U.lapse(w, now, U.blockedFor(a.windows, now)) });
            }
        }
        return out;
    }
    readonly property var lapsing: {
        const seen = {}, out = [];
        for (const x of longLimits) {
            if (!x.forecast) continue;
            const k = x.pid === "kiro" ? x.key : x.name + "|" + Math.round(x.window.resetsAt / 600000);
            if (seen[k]) continue;
            seen[k] = true;
            out.push(x);
        }
        return out.sort((a, b) => a.window.resetsAt - b.window.resetsAt);
    }
    readonly property var agentsOut: {
        const seen = {};
        for (const x of exhausted) seen[Agents.providerId(x.provider.driver || x.provider.label) + "|" + (x.account.email || x.account.key || x.account.name || "")] = true;
        return Object.keys(seen);
    }
    // One per window: two accounts on one shared quota (Antigravity's
    // "Claude & GPT (shared)") reported it twice, so it was said twice.
    readonly property var exhausted: {
        const seen = {}, out = [];
        for (const x of headlineWindows) {
            if (x.level !== "exhausted") continue;
            const k = x.provider.driver === "kiro" ? x.key : x.name + "|" + Math.round((x.window.resetsAt || 0) / 600000);
            if (seen[k]) continue;
            seen[k] = true; out.push(x);
        }
        return out;
    }
    // The brands that are used up, one each, soonest reset first: the
    // notch's stacked logos ("which agent is out", not a bare gauge).
    readonly property var exhaustedBrands: {
        const by = {};
        for (const x of exhausted) {
            const b = brandFor(x.provider);
            const r = x.window.resetsAt || Infinity;
            if (!by[b] || r < by[b].resetsAt) by[b] = { brand: b, name: providerShort(x.provider), resetsAt: r };
        }
        return Object.values(by).sort((a, b) => a.resetsAt - b.resetsAt);
    }
    // A provider's brand mark (shell/assets/brands), "" for none.
    // The agent's colour (Theme.brandTint), the text colour when unknown.
    function tintFor(p) {
        return AgentArt.ink(p && (p.driver || p.label)) || Theme.textPrimary;
    }
    function brandFor(p) {
        return AgentArt.mark(R.agentId(p && (p.driver || p.label)));
    }
    // The soonest reset among exhausted windows (ms from now, -1 if none known).
    readonly property real soonestReset: {
        const t = exhausted.map(x => x.window.resetsAt).filter(r => r > now).sort((a, b) => a - b);
        return t.length ? t[0] - now : -1;
    }
    // Stages, so the notch says it only when it's worth a glance:
    //  fine / near / out: nothing at rest (the moment said it once; hover
    //    the notch for the stack: perAgent);
    //  back soon: an out agent resets within 15 min → its logo and a ring
    //    draining to the reset (backSoon);
    //  back: the reset moment (scan), the ring sweeps full in green.
    // Pools vs limits. Some agents meter model families apart (Cursor's
    // "Cursor Models" / "Other Models", Antigravity's "Gemini" and "Claude &
    // GPT"): one empty pool isn't the agent being out. A limit (Session,
    // Weekly, Overall) caps everything.
    function poolOf(w) { return U.poolOf(w); }
    // An agent's state from its windows ([{ window, level }]):
    //   { out, partial, near, pool }   pool: the empty pool's name when partial.
    function stateOf(list) {
        const gates = list.filter(x => !poolOf(x.window)), pools = list.filter(x => !!poolOf(x.window));
        const gateOut = gates.some(x => x.level === "exhausted");
        const poolsOut = pools.filter(x => x.level === "exhausted");
        const allPoolsOut = pools.length > 0
            && new Set(poolsOut.map(x => poolOf(x.window))).size === new Set(pools.map(x => poolOf(x.window))).size;
        const out = gateOut || (gates.length === 0 && allPoolsOut);
        return { out: out, partial: !out && poolsOut.length > 0, near: list.some(x => x.level === "approaching"),
                 pool: poolsOut.length ? poolOf(poolsOut[0].window) : "" };
    }
    readonly property int soonMs: 15 * 60000
    // The tab the Usage panel opens on (an agent's id), set by whoever opens
    // it; the panel takes it once.
    property string usageTab: ""
    readonly property var quotaExhausted: exhausted.map(x => ({
        key: x.key,
        id: String(x.provider.driver || x.provider.label || ""),
        brand: brandFor(x.provider),
        tint: String(tintFor(x.provider)),
        name: providerShort(x.provider),
        account: (x.provider.accounts || []).length > 1 ? accountLabel(x.provider, x.account) : "",
        resetsAt: x.window.resetsAt || 0,
        durationMins: x.window.durationMins || 0,
        kind: x.window.kind || "",
        windowLabel: windowLabel(x.window),
        usedPct: x.used * 100,
        source: "quota"
    }))
    readonly property var quotaApproaching: headlineWindows.filter(x => x.level === "approaching").map(x => ({
        key: x.key,
        id: String(x.provider.driver || x.provider.label || ""),
        brand: brandFor(x.provider),
        tint: String(tintFor(x.provider)),
        name: providerShort(x.provider),
        account: (x.provider.accounts || []).length > 1 ? accountLabel(x.provider, x.account) : "",
        resetsAt: x.window.resetsAt || 0,
        durationMins: x.window.durationMins || 0,
        kind: x.window.kind || "",
        windowLabel: windowLabel(x.window),
        usedPct: x.used * 100,
        source: "quota"
    }))
    readonly property var partitioned: L.partitionLimits(quotaExhausted, [], now, soonMs)
    readonly property var resettingSoon: partitioned.resettingSoon
    readonly property var exhaustedLater: partitioned.exhaustedLater
    readonly property var backSoon: resettingSoon.length ? ({
        at: resettingSoon[0].resetsAt,
        brand: resettingSoon[0].brand,
        tint: resettingSoon[0].tint || Theme.orange,
        name: resettingSoon[0].name
    }) : null
    function partitionWith(extra) { return L.partitionLimits(quotaExhausted, extra || [], now, soonMs); }
    function carouselWith(extra) { return L.carouselLimits(quotaExhausted, quotaApproaching, extra || [], now, soonMs, Math.round(threshold * 100)); }
    function summarize(part) { return L.summarizeLimits(part, now); }
    readonly property bool markShown: Settings.limitAlerts && backSoon !== null
    // One entry per account for the hover view's rings: the session window
    // (the shortest) and the weekly one (the longest), what each has left.
    // "Claude", "Claude 2"… so two accounts of one agent read apart; Claude
    // first, then the tightest.
    readonly property var perAccount: {
        const by = {}, count = {};
        for (const x of headlineWindows) {
            const pid = x.provider.driver || x.provider.label;
            const id = pid + "|" + (x.account.key || x.account.email || x.account.name || "");
            let e = by[id];
            if (!e) {
                count[pid] = (count[pid] || 0) + 1;
                e = by[id] = { id: id, pid: pid, n: count[pid], brand: brandFor(x.provider), tint: tintFor(x.provider),
                               name: providerShort(x.provider), p: x.provider, a: x.account, session: null, weekly: null };
            }
            const d = x.window.durationMins || 0;
            const w = { left: 1 - x.used, out: x.level === "exhausted", near: x.level === "approaching", window: x.window, label: windowLabel(x.window), d: d,
                        gate: !poolOf(x.window) };
            // The rings read an account's limits (Session/Weekly/Overall);
            // its pools only when it has no limit at all.
            const better = (cur, cand, shorter) => !cur || (cand.gate && !cur.gate) || (cand.gate === cur.gate && (shorter ? cand.d < cur.d : cand.d > cur.d));
            if (better(e.session, w, true)) e.session = w;
            if (better(e.weekly, w, false)) e.weekly = w;
        }
        const list = Object.values(by).map(e => {
            if (e.session === e.weekly) e.weekly = null;               // one window only
            e.label = count[e.pid] > 1 ? accountLabel(e.p, e.a) : e.name;
            e.worst = Math.min(e.session ? e.session.left : 1, e.weekly ? e.weekly.left : 1);
            return e;
        });
        return list.sort((a, b) => (/claude/i.test(b.pid) - /claude/i.test(a.pid)) || a.worst - b.worst);
    }
    // The hover view's rings: only accounts you can use right now. One whose
    // session or weekly limit is spent ("Limited") is left out; the Usage
    // panel still lists it, with when it's back.
    readonly property var usable: perAccount.filter(e => !(e.session && e.session.out) && !(e.weekly && e.weekly.out))
    readonly property var usageGlance: L.usageGlance(perAccount.map(e => ({
        id: String(e.pid || ""), brand: e.brand, name: e.label !== e.name ? e.name + " · " + e.label : e.name,
        windows: [e.session, e.weekly].filter(w => !!w).map(w => ({ label: w.label, used: 1 - w.left, resetsAt: w.window.resetsAt || 0, out: w.out, near: w.near }))
    })), now, 4)
    // One entry per agent for the hover view: its worst window, what's left.
    readonly property var perAgent: {
        const by = {};
        for (const x of headlineWindows) {
            const id = x.provider.driver || x.provider.label;
            const left = 1 - x.used;
            if (!by[id] || left < by[id].left)
                by[id] = { id: id, brand: brandFor(x.provider), tint: tintFor(x.provider), name: providerShort(x.provider),
                           left: left, out: x.level === "exhausted", near: x.level === "approaching", window: x.window };
        }
        return Object.values(by).sort((a, b) => (/claude/i.test(b.id) - /claude/i.test(a.id)) || a.left - b.left);
    }

    IpcHandler {
        target: "limits"
        function state(): string {
            return JSON.stringify({ alive: root.alive, fails: root.fails, source: root.source, error: root.error,
                                    exhausted: root.exhausted.map(x => x.name),
                                    providers: root.providers.map(p => p.label + ":" + p.accounts.length) });
        }
        function retry(): void { root.retry(); }
    }

    readonly property bool away: Saver.sessionAway
    readonly property bool readerActive: wanted && !away && (panelShown || centerShown || !loaded || Agents.tally.working > 0 || Agents.tally.needs > 0 || exhausted.length > 0)
    property bool parked: false
    property string lastProvidersJson: ""
    onAwayChanged: {
        if (!away) rescan();
        else lapseWake.stop();
        syncReader();
    }
    onReaderActiveChanged: syncReader()
    TickListener {
        every: "minute"
        running: !root.away && (root.exhausted.length > 0 || root.quotaApproaching.length > 0 || root.panelShown || root.centerShown)
        onTriggered: { root.now = Date.now(); root.scan(); }
    }
    Timer {
        id: readerPark
        interval: root.away ? 30000 : 120000
        onTriggered: {
            if (!root.readerActive && reader.running) {
                root.parked = true;
                reader.running = false;
            }
        }
    }
    function syncReader() {
        if (readerActive) {
            readerPark.stop();
            parked = false;
            maybeStart();
        } else if (reader.running) {
            readerPark.restart();
        }
    }
    onPanelShownChanged: if (panelShown) { now = Date.now(); syncReader(); if (!reader.running && !probe.running) probe.running = true; }
    onCenterShownChanged: if (centerShown) { now = Date.now(); syncReader(); }

    Process {
        id: reader
        // Under bun when it's there (~4 MB of its own against node's 11–29 MB,
        // measured; the same script, the token still read from its 0600 file
        // and sent only as a header), node otherwise.
        command: ["setpriv", "--pdeathsig", "KILL", "--", "sh", "-c",
                  'ionice -c 3 -p $$ 2>/dev/null; renice -n 10 -p $$ >/dev/null 2>&1; chrt --idle -p 0 $$ 2>/dev/null; command -v bun >/dev/null 2>&1 && exec bun "$1" --watch "$2"; exec node "$1" --watch "$2"', "kuwai-usage", root.bin, AgentPrefs.offArg]
        property real since: 0
        onStarted: { root.alive = true; root.parked = false; since = Date.now(); }
        onExited: {
            root.alive = false;
            if (root.parked) return;
            // A run that lasted a while was healthy: start the backoff over.
            if (Date.now() - since > 120000) root.fails = 0;
            root.fails += 1;
            backoff.interval = Math.min(300000, 2000 * Math.pow(2, Math.min(8, root.fails - 1)));
            backoff.start();
        }
        stdout: SplitParser {
            onRead: line => {
                let d;
                try { d = JSON.parse(line); } catch (e) { return; }
                const nextProviders = AgentPrefs.providers(d.providers || []);
                const nextJson = JSON.stringify(nextProviders);
                const providersChanged = nextJson !== root.lastProvidersJson;
                if (providersChanged || !root.away) root.now = Date.now();
                root.source = d.source || "";
                root.error = d.t3Error || "";
                root.checkedAt = d.checkedAt || d.cachedAt || 0;
                if (providersChanged) {
                    root.lastProvidersJson = nextJson;
                    root.providers = nextProviders;
                }
                root.loaded = true;
                if (root.refreshing) { root.refreshing = false; refreshLimit.stop(); root.refreshed(); }
                if (providersChanged || !root.away) root.scan();
                root.syncReader();
            }
        }
    }
    Timer { id: backoff; onTriggered: if (root.readerActive) reader.running = true }
    function retry() { backoff.stop(); readerPark.stop(); parked = false; fails = 0; if (!reader.running) reader.running = true; }
    Connections {
        target: AgentPrefs
        function onOffChanged() {
            const kept = AgentPrefs.providers(root.providers);
            if (kept !== root.providers) {
                const was = root.windows.map(x => x.key);
                root.providers = kept;
                root.lastProvidersJson = "";
                const is = root.windows.map(x => x.key);
                root.told = L.forgetTold(root.told, was.filter(k => is.indexOf(k) < 0));
                root.saveTold();
            }
            if (reader.running) root.refresh();
        }
    }
    property bool refreshing: false
    signal refreshed()
    Timer { id: refreshLimit; interval: 20000; onTriggered: root.refreshing = false }
    function refresh() { refreshing = true; refreshLimit.restart(); now = Date.now(); rescan(); if (reader.running) reader.running = false; retry(); }

    property bool t3Home: false
    readonly property bool wanted: t3Home || Kittymux.available || panelShown || centerShown
    function maybeStart() {
        if (readerActive) { readerPark.stop(); parked = false; if (!reader.running && !backoff.running) reader.running = true; }
        else if (!wanted && !reader.running) loaded = true;
    }
    Process {
        id: probe
        command: ["sh", "-c", '[ -d "${T3CODE_HOME:-$HOME/.t3}" ]']
        onExited: code => { root.t3Home = code === 0; root.maybeStart(); }
    }
    Connections { target: Kittymux; function onAvailableChanged() { root.maybeStart(); } }
    Component.onCompleted: probe.running = true

    // ── Alerts ────────────────────────────────────────────────────────────
    // told: { key: { resetsAt, name, approach, exhausted } }, one entry per
    // window while its period lasts.
    property var told: ({})
    property bool toldLoaded: false
    FileView {
        id: toldFile
        path: root.toldPath
        printErrors: false
        onLoaded: { try { root.told = JSON.parse(text()) || {}; } catch (e) { root.told = {}; } root.toldLoaded = true; root.scan(); }
        onLoadFailed: { root.toldLoaded = true; root.scan(); }
    }
    function saveTold() {
        if (!toldLoaded) return;
        toldDir.running = true;
    }
    Process { id: toldDir; command: ["mkdir", "-p", root.toldPath.replace(/\/[^/]*$/, "")]; onExited: toldFile.setText(JSON.stringify(root.told)) }

    // Moments only once they're armed (a startup snapshot isn't news yet:
    // it's said a few seconds later), and not under Focus or while sharing
    // (the mark still shows: it's the memory).
    Connections { target: Moments; function onArmedChanged() { if (Moments.armed) root.rescan(); } }
    Connections {
        target: Settings
        function onLimitAlertsChanged() { root.rescan(); }
        function onLimitLapseHintsChanged() { root.rescan(); }
        function onSleepAtChanged() { root.rescan(); }
    }
    Connections { target: Notifs; function onMutedChanged() { if (!Notifs.muted) root.rescan(); } }
    function rescan() { now = Date.now(); scan(); }
    Timer { id: lapseWake; onTriggered: root.rescan() }
    function scheduleLapse() {
        lapseWake.stop();
        if (away || !Settings.limitAlerts || !Settings.limitLapseHints) return;
        let next = Infinity;
        for (const x of longLimits) {
            const w = x.window;
            if (!w.resetsAt || U.unstarted(w, now)) continue;
            const wait = w.resetsAt - now - U.horizon(w);
            if (wait > 0) next = Math.min(next, wait);
        }
        if (!Number.isFinite(next)) return;
        lapseWake.interval = Math.min(6 * 3600000, Math.max(1000, next));
        lapseWake.start();
    }
    function pastSleepAt(d) {
        const parts = Settings.sleepAt.split(":");
        const at = Number(parts[0]) * 60 + Number(parts[1]);
        const m = d.getHours() * 60 + d.getMinutes();
        return at <= 300 ? m >= at && m < 300 : m >= at || m < 300;
    }
    function trackLapses(t) {
        let changed = false;
        for (const k of Object.keys(t)) {
            if (!k.startsWith("lapse:")) continue;
            const prev = t[k];
            if (prev.resetsAt > now) continue;
            const ignored = "lapse-ignored:" + prev.acct;
            if (!prev.responded) t[ignored] = { n: ((t[ignored] || {}).n || 0) + 1 };
            delete t[k];
            changed = true;
        }
        for (const x of longLimits) {
            const w = x.window;
            if (!w.resetsAt || w.resetsAt <= now) continue;
            const k = "lapse:" + x.key, ignored = "lapse-ignored:" + x.acct;
            const watch = "lapse-watch:" + x.acct;
            const prev = t[k] || (t[watch] && t[watch].resetsAt > now ? t[watch] : null);
            if (!prev) {
                if (t[ignored] && t[ignored].n) {
                    t[watch] = { used: w.used, resetsAt: w.resetsAt };
                    changed = true;
                }
                continue;
            }
            if (prev.responded || Math.abs(prev.resetsAt - w.resetsAt) > 3600000 || w.used - prev.used < 5) continue;
            if (t[k]) t[k] = Object.assign({}, prev, { responded: true });
            delete t[watch];
            t[ignored] = { n: 0 };
            changed = true;
        }
        return changed;
    }
    function hintLapse(t) {
        const d = new Date(now);
        if (!Settings.limitLapseHints || Notifs.muted || Notifs.fullscreenNow || away || pastSleepAt(d)) return false;
        const day = d.toDateString();
        for (const x of lapsing) {
            const k = "lapse:" + x.key, budget = "lapse-day:" + x.pid;
            if (t[k] || (t[budget] || {}).day === day || (t["lapse-ignored:" + x.acct] || {}).n >= 2) continue;
            if (!x.account.direct && U.freshness(checkedAt, now, source).old) continue;
            if (U.freshness(x.account.checkedAt, now, x.account.direct ? "direct" : source).old) continue;
            const w = x.window, left = x.forecast.left;
            const bonus = U.isBonus(w.id);
            const label = x.pid === "kiro" ? (x.account.name || "Kiro") + " " + (bonus ? w.label : "monthly") : providerShort(x.provider) + " " + U.period(w);
            const m = { kind: k, image: brandFor(x.provider), glyph: "gauge", label,
                        value: Math.round(left) + (bonus ? "% left · expires " : "% left · resets ") + (w.resetsAt - now >= 86400000 ? Dates.weekdayTime(w.resetsAt) : Dates.time(w.resetsAt)),
                        ring: left / 100, tone: Theme.textSecondary };
            Moments.show(m, Theme.markNewsMs);
            t[k] = { acct: x.acct, resetsAt: w.resetsAt, used: w.used };
            t[budget] = { day };
            delete t["lapse-watch:" + x.acct];
            return true;
        }
        return false;
    }

    function say(x, value, tone, ms) {
        if (Notifs.muted) return;
        // The agent's logo leads; its ring fills to how much is used (a reset:
        // a full green ring), the way the island shows any live gauge.
        // A reset says who's back ("Claude is back · weekly"), not "reset".
        const reset = value === "reset";
        if (MomentsLogic.limitGoesTo(Moments.splitOwnsNeeds) === "capsule") { root.nudged(reset); return; }
        Moments.show({ kind: "limit:" + x.key, image: brandFor(x.provider), glyph: "gauge",
                       label: reset ? providerShort(x.provider) + " is back" : x.name,
                       value: reset ? windowLabel(x.window).toLowerCase() : value,
                       ring: reset ? 1 : x.used, tone: reset ? Theme.green : tone,
                       go: () => Agents.goProvider(x.provider.driver || x.provider.label) }, ms);
    }

    function scan() {
        if (!loaded || !toldLoaded || !Moments.armed) return;
        scheduleLapse();
        if (!Settings.limitAlerts) return;
        const t = Object.assign({}, told);
        let changed = false;
        const seen = {};
        const said = {};                 // a shared window on two accounts: said once
        for (const x of windows) {
            seen[x.key] = true;
            const prev = t[x.key];
            const r = x.window.resetsAt || 0;
            // Reset: used dropped under the line or its reset time passed
            // (level ""), or it's reporting a later period than the one we
            // told about (the shell was off across the reset). Small drift in
            // resetsAt (kittymux recomputes it each read) isn't a new period.
            const later = prev && prev.resetsAt && r && r - prev.resetsAt > 3600000;
            const once = x.name + "|" + Math.round(r / 600000);
            if (prev && (x.level === "" || later)) {
                if (prev.exhausted && !said[once]) { said[once] = true; say(x, "reset", Theme.textSecondary, 2800); }
                delete t[x.key];
                changed = true;
            }
            if (x.level === "") continue;
            const cur = t[x.key] || { resetsAt: r, name: x.name, approach: false, exhausted: false };
            if (said[once]) {
                const ex = x.level === "exhausted" || cur.exhausted;
                if (!t[x.key] || cur.exhausted !== ex || !cur.approach) { t[x.key] = Object.assign(cur, { exhausted: ex, approach: true }); changed = true; }
                continue;
            }
            said[once] = true;
            if (x.level === "exhausted" && !cur.exhausted) {
                say(x, "used up" + (r ? " · resets in " + resetsIn(x.window) : ""), Theme.orange, 6000);
                cur.exhausted = true; cur.approach = true;
            } else if (!cur.approach) {
                say(x, Math.round(x.used * 100) + "%" + (r ? " · resets " + resetDay(r) : ""), Theme.orange, 5000);
                cur.approach = true;
            } else continue;
            cur.resetsAt = r || cur.resetsAt;
            t[x.key] = cur;
            changed = true;
        }
        if (trackLapses(t)) changed = true;
        if (hintLapse(t)) changed = true;
        // A window no longer reported: forgotten once its reset has passed.
        for (const k of Object.keys(t)) {
            if (seen[k] || !t[k].resetsAt || t[k].resetsAt > now) continue;
            if (R.agentOff(AgentPrefs.off, k.split(":")[0])) { delete t[k]; changed = true; continue; }
            if (t[k].exhausted && !Notifs.muted && MomentsLogic.limitGoesTo(Moments.splitOwnsNeeds) === "capsule") root.nudged(true);
            else if (t[k].exhausted && !Notifs.muted)
                Moments.show({ kind: "limit:" + k, glyph: "gauge", label: t[k].name, value: "reset", ring: 1, tone: Theme.green }, 2800);
            delete t[k];
            changed = true;
        }
        if (changed) { told = t; saveTold(); }
    }

    function alertKey(p, a, w) {
        return Agents.providerId(p.driver || p.label || "p") + ":" + (a.email || a.key || a.name || "") + ":" + windowLabel(w).toLowerCase().replace(/\s+/g, " ");
    }
    // "Claude Code" + "Weekly" → "Claude weekly"; "5 hour" → "5-hour".
    function providerShort(p) { return p.driver === "kiro" ? "Kiro" : String(p.label || p.driver || "Agent").replace(/\s+(Code|Build)$/, ""); }
    function windowLabel(w) {
        if (poolOf(w) === "Fable" && !/fable/i.test(w.label || "")) return "Fable · Weekly";
        return String(w.label || w.kind || "Quota").replace(/^(\d+)\s+hour/i, "$1-hour");
    }
    function shortName(p, w) { return providerShort(p) + " " + windowLabel(w).toLowerCase(); }
    // "Tue" a day or more away, else the time ("14:30").
    function resetDay(at) {
        const d = new Date(at);
        return at - now >= 86400000 ? Dates.weekday(d) : Dates.time(d);
    }
    // The mark's value: the largest unit only ("3d", "15h", "42m").
    function compact(ms) {
        if (ms < 0) return "";
        const d = Math.floor(ms / 86400000), h = Math.floor(ms / 3600000), m = Math.max(1, Math.ceil(ms / 60000));
        return d > 0 ? d + "d" : h > 0 ? h + "h" : m + "m";
    }

    // ── T3 Code's arithmetic (packages/shared/src/usageLimits.ts) ─────────
    function remaining(w) { return Math.round(U.leftPct(w)); }
    // Share of the window already elapsed, if its length and reset are known.
    function elapsed(w) {
        if (!w.resetsAt || !w.durationMins) return -1;
        const len = w.durationMins * 60000;
        return Math.max(0, Math.min(1, (len - (w.resetsAt - now)) / len));
    }
    // Bars show quota remaining, so even pace tracks time remaining.
    function paceLeft(w) { const e = elapsed(w); return e < 0 ? -1 : Math.round((1 - e) * 100); }
    function pace(w) {
        const e = elapsed(w);
        if (e < 0) return "";
        const gap = w.used - e * 100;
        return gap > 5 ? "ahead" : gap < -5 ? "under" : "on";
    }
    function duration(ms) {
        ms = Math.max(0, ms);
        const d = Math.floor(ms / 86400000), h = Math.floor(ms % 86400000 / 3600000), m = Math.floor(ms % 3600000 / 60000);
        return d > 0 ? `${d}d ${h}h` : h > 0 ? `${h}h ${m}m` : `${m}m`;
    }
    function resetsIn(w) {
        if (!w.resetsAt) return "";
        return w.resetsAt <= now ? "now" : duration(w.resetsAt - now);
    }

    // One row per window across a provider's accounts (by id, session
    // windows first), each with that window's account members.
    function pool(provider) {
        const order = { session: 0, weekly: 1, monthly: 2, other: 3 };
        const rows = [];
        for (const a of provider.accounts) {
            for (const w of a.windows) {
                let r = rows.find(x => x.id === w.id);
                if (!r) { r = { id: w.id, kind: w.kind, label: w.label, members: [] }; rows.push(r); }
                r.members.push({ account: a, window: w });
            }
        }
        for (const r of rows) {
            r.remaining = Math.round(r.members.reduce((s, m) => s + remaining(m.window), 0) / r.members.length);
            // The soonest reset among accounts still waiting on one.
            const resets = r.members.map(m => m.window).filter(w => w.resetsAt && remaining(w) < 100).sort((a, b) => a.resetsAt - b.resetsAt);
            r.resetsIn = resets.length ? resetsIn(resets[0]) : "";
            r.pace = r.members.length === 1 ? pace(r.members[0].window) : "";
        }
        return rows.sort((a, b) => (order[a.kind] ?? 3) - (order[b.kind] ?? 3));
    }

    // Account identity: its name, else its email's initials on a hue of its
    // own (T3 Code's AccountChip).
    function initials(a) {
        if (a.name) return a.name.replace(/[^A-Za-z0-9]/g, "").slice(0, 2).toUpperCase() || "?";
        const [local, domain] = (a.email || "").split("@");
        return ((local || "")[0] || "").toUpperCase() + ((domain || "")[0] || "").toUpperCase() || "?";
    }
    function hue(a) {
        const s = a.email || a.name || a.key || "";
        let h = 0;
        for (let i = 0; i < s.length; i++) h = (h * 31 + s.charCodeAt(i)) | 0;
        return Math.abs(h) % 360;
    }
    function label(a) {
        return a.name || (a.email ? a.email.split("@")[0] : "") || "Account";
    }
    // An account's name among its provider's, made unique the way T3 Code
    // names a second Claude ("Claude-2"): T3 names both Cursor accounts
    // "Cursor", and keyed by name the two read as one account with every
    // row twice. Never the email.
    function accountLabel(p, a) {
        const name = label(a);
        const same = (p.accounts || []).filter(b => label(b) === name);
        return same.length < 2 ? name : same.indexOf(a) < 1 ? name : name + "-" + (same.indexOf(a) + 1);
    }
}
