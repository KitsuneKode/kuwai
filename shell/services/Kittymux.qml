// kittymux, read through its public contract (its docs/inbox.md):
//
//   inbox-snapshot.json    watched; rewritten atomically on every inbox change
//   kittymux pick --json   what needs you, running agents, recent conversations,
//                          each row carrying a validated `action`
//   kittymux act JSON      runs one of those actions (jump, reopen), the same
//                          door kittymux's own palette uses
//   kittymux inbox ack ID  marks an event read
//   agent-usage.json       provider quotas (what kittymux's usage view reads)
//   agents.json            watched; the live agent feed (version 1): every running
//                          agent with its state, brand, question, progress and a
//                          jump action. With it, nothing parses menu text and the
//                          island needs no poll; without it (older kittymux) the
//                          20 s `pick` look below is the fallback.
//   tabs.json              watched; one kitty OS window per entry and its tabs
//                          (version 1). The tabs column reads `tabs`. Until the
//                          file exists, `tabs` is the running agents.
//
// Rows are refreshed when the inbox changes and every few seconds while the
// Agents tab is on screen; nothing polls while it's closed.
pragma Singleton

import QtQuick
import Qt.labs.folderlistmodel
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import qs.config
import "approvals.mjs" as Ap
import "kittyFeed.mjs" as FeedLogic

Singleton {
    id: root

    readonly property string stateDir: Paths.kittymuxState
    property string bin: ""
    // KITTYMUX_ROOT can still point at a checkout for its notification art.
    readonly property string muxRoot: Quickshell.env("KITTYMUX_ROOT") || ""
    readonly property string iconDir: muxRoot ? muxRoot + "/assets/notify" : ""
    function muxBin() { return bin || "kittymux"; }

    property bool available: false
    property bool watching: false              // set while the Agents tab is visible

    property var inbox: ({ unread: 0, needs_you: 0, events: [] })
    property var rows: []                      // kittymux pick --json
    property var feed: null                    // agents.json, when this kittymux publishes it
    readonly property bool live: !!feed && feed.version === 1 && Array.isArray(feed.agents)
    property bool feedPinned: false            // TestHook: fake agent states, the file's updates ignored
    property var tabsDoc: null                 // tabs.json, when this kittymux publishes it
    readonly property bool tabsLive: !!tabsDoc && tabsDoc.version === 1 && Array.isArray(tabsDoc.windows)
    property bool loaded: false                // first pick has answered

    // What needs you: unread inbox events, the ones blocking an agent first.
    readonly property var attention: {
        const rank = { "needs-you": 0, "warn": 1, "info": 2 };
        return (inbox.events || []).filter(e => e.status === "unread")
            .sort((a, b) => (rank[a.severity] ?? 3) - (rank[b.severity] ?? 3) || b.t - a.t);
    }
    readonly property int needsYou: inbox.needs_you || 0
    function eventById(id) { return id ? (inbox.events || []).find(e => e.id === id) || null : null; }
    // Dealt with: kittymux knows the event and it's no longer unread (you went
    // there, or swiped it away). An event the snapshot doesn't have yet (the
    // popup can beat the file) is not answered.
    function answered(id) { const e = eventById(id); return !!e && e.status !== "unread"; }
    // A row whose kitty stopped publishing is gone (kittymux PR #32: each
    // row's `published_at`, its kitty's last write, at least every 10 s).
    // Older than 30 s means that kitty's scanner is stuck or it went away:
    // its PID alive kept an agy from a closed window "working" for good. No
    // `published_at` is an older kittymux: kept, as it always was.
    readonly property real staleS: 30
    readonly property var beatBox: ({ beats: {}, sig: "" })
    function fresh(a) { return FeedLogic.fresh(a, beatBox.beats, Math.max(root.now, Date.now()), staleS); }
    property bool heartbeats: false
    readonly property var running: (live ? feed.agents.filter(fresh).map(fromFeed) : rows.filter(r => r.kind === "running").map(parse))
        .filter(r => !isQuiet(r))
    // A limit or an error you put away (× or a swipe in the Agents panel, a
    // right-click on the capsule's ⏳ or ⚠): gone until that pane's state
    // changes (a new `since`), so it never comes back for the same news.
    // An agent closed while limited could stay in the feed saying "resets in
    // 41m" with nothing to do about it. Kept with hiddenRecent.
    function quietKey(r) { return "q:" + r.key + "@" + (r.since || 0); }
    function isQuiet(r) { return (r.state === "limited" || r.state === "error") && hiddenRecent.indexOf(quietKey(r)) >= 0; }
    function quiet(r) {
        if (!r || !r.key || isQuiet(r)) return;
        hiddenRecent = trimHidden(hiddenRecent.concat([quietKey(r)]));
        hiddenFile.setText(JSON.stringify(hiddenRecent));
    }
    // Closed conversations, worth reopening: a title that's just the last
    // shell command (rm -f …, cc auth login) reads as the agent's session,
    // repeats fold into one, four at most. (It listed raw commands.)
    readonly property var recent: {
        const seen = {}, out = [];
        for (const r of rows.filter(x => x.kind === "closed").map(parse)) {
            // No real title (a command, a bare shell or agent name): nothing to
            // tell it apart from the others, so it isn't offered (it listed
            // "zsh", "zsh", "claude · resume" side by side).
            if (looksLikeCommand(r.title)) continue;
            const k = r.agent + "|" + r.title + "|" + r.where;
            if (seen[k] || hiddenRecent.indexOf(k) >= 0) continue;
            r.hideKey = k;
            seen[k] = true;
            out.push(r);
            if (out.length >= 3) break;
        }
        return out;
    }
    // Suggestions you said no to (× or a swipe in the Agents tab): kept
    // across restarts, the 200 newest; nothing else is stored.
    property var hiddenRecent: []
    function trimHidden(list) {
        return list.filter(k => !String(k).startsWith("q:")).slice(-200).concat(list.filter(k => String(k).startsWith("q:")).slice(-100));
    }
    readonly property string hiddenPath: Paths.stateHome + "/kuwai/agents-hidden.json"
    FileView {
        id: hiddenFile
        path: root.hiddenPath
        printErrors: false
        onLoaded: { try { const d = JSON.parse(text()); if (Array.isArray(d)) root.hiddenRecent = d; } catch (e) {} }
    }
    function hideRecent(r) {
        if (!r || !r.hideKey || hiddenRecent.indexOf(r.hideKey) >= 0) return;
        hiddenRecent = trimHidden(hiddenRecent.concat([r.hideKey]));
        hiddenFile.setText(JSON.stringify(hiddenRecent));
    }
    function looksLikeCommand(t) {
        const x = String(t || "").trim();
        // A bare shell or agent name ("zsh", "claude · resume") says nothing either.
        if (/^(zsh|bash|fish|sh|nu|kitty|claude|codex|agy|cursor|opencode|gemini|grok)(\s*[·:-]\s*(resume|continue|new))?$/i.test(x)) return true;
        return x === "" || /^(rm|cd|ls|git|sudo|cat|mv|cp|kill|pkill|cc|cdx|npm|bun|pnpm|yarn|make|python3?|node|ssh|exit|clear|vim|nvim)\b/.test(x)
            || /(^|\s)(-{1,2}[a-z]|~\/|\/[a-z])/i.test(x);
    }
    function agentLabel(a) {
        const n = String(a || "").replace(/-agent$/, "");
        return ({ claude: "Claude", codex: "Codex", cursor: "Cursor", agy: "Antigravity", antigravity: "Antigravity", gemini: "Gemini", opencode: "OpenCode", devin: "Devin", grok: "Grok", pi: "Pi", fx: "fx" })[n] || (n ? n.charAt(0).toUpperCase() + n.slice(1) : "Agent");
    }

    // OSC 9;4: a fraction from agents.json, or {state, pct} from tabs.json (pct is 0–100).
    function progressPct(p) {
        if (p == null) return null;
        if (typeof p === "number") return Math.max(0, Math.min(100, Math.round(p <= 1 ? p * 100 : p)));
        if (typeof p === "object" && p.state === "set" && typeof p.pct === "number")
            return Math.max(0, Math.min(100, Math.round(p.pct)));
        return null;
    }
    property real now: Date.now()
    readonly property bool away: Saver.sessionAway
    onAwayChanged: if (!away && available) {
        now = Date.now();
        inboxFile.reload();
        if (!feedPinned) agentsFile.reload();
        tabsFile.reload();
        if (!watching && !live && !pick.running) pick.running = true;
    }
    Timer { interval: root.heartbeats ? 15000 : 60000; repeat: true; running: !root.away && (root.live || root.tabsLive); onTriggered: root.now = Date.now() }
    // Caffeine still needs to see jobs finish while the screen is dark.
    Timer {
        interval: 15000; repeat: true
        running: root.away && root.available && !root.feedPinned && root.live
        onTriggered: { root.now = Date.now(); agentsFile.reload(); }
    }
    function ageFrom(since) {
        if (!since) return "";
        const s = Math.max(0, root.now / 1000 - since);
        if (s < 45) return "<1m";
        const m = Math.round(s / 60);
        if (m < 60) return m + "m";
        const h = Math.floor(m / 60);
        return h + "h";
    }
    function placeOf(t) {
        const sub = (t.subtitle || "").trim();
        if (sub) return sub;
        const bits = [t.project, t.branch].filter(s => s);
        if (bits.length) return bits.join(" · ");
        return t.cwd || "";
    }
    // One tab, whether it came from tabs.json or from an agents.json row.
    function normalizeTab(t, i) {
        const state = t.state || (t.needs_you ? "waiting" : "");
        return {
            key: String(t.tab_id != null ? t.tab_id : (t.key || i)),
            index: t.index || i + 1,
            active: !!t.active,
            title: clean(t.title) || t.tab_title || t.agent || "Terminal",
            place: placeOf(t),
            project: t.project || "",
            hue: typeof t.hue === "string" && /^#[0-9A-Fa-f]{6}$/.test(t.hue) ? t.hue : "",
            agent: t.agent || "",
            brand: t.brand || "",
            state: state,
            age: t.age || ageFrom(t.since),
            progress: progressPct(t.progress),
            needsYou: !!t.needs_you || state === "waiting",
            limitReset: t.limit_reset || t.limitReset || null,
            question: t.question || "",
            panes: t.panes || 1,
            action: t.action || null
        };
    }
    function normalizeWindow(w) {
        return {
            kittyPid: w.kitty_pid || w.kittyPid || 0,
            osWindowId: w.os_window_id || w.osWindowId || 0,
            wmClass: w.wm_class || w.wmClass || "kitty",
            focused: !!w.focused,
            session: w.session || "",
            tabs: (w.tabs || []).map(normalizeTab)
        };
    }
    // No tabs.json yet: the agents the island already shows, one group per kitty.
    function fallbackTabs() {
        const raw = (live && feed && Array.isArray(feed.agents)) ? feed.agents : null;
        const list = raw || (running || []).map(a => ({
            key: a.key,
            kitty_pid: a.action && a.action.pid,
            agent: a.agent,
            brand: a.brand || "",
            state: a.state || (a.working ? "working" : "idle"),
            title: a.title,
            cwd: a.where || "",
            question: a.question || "",
            progress: a.progress,
            needs_you: a.state === "waiting" || /needs you/i.test(a.status || ""),
            action: a.action
        }));
        const groups = {};
        const order = [];
        list.forEach((a, i) => {
            const pid = String(a.kitty_pid || 0);
            if (!groups[pid]) { groups[pid] = { session: a.session || "", tabs: [] }; order.push(pid); }
            if (a.session && !groups[pid].session) groups[pid].session = a.session;
            groups[pid].tabs.push(normalizeTab(a, i));
        });
        return order.map(pid => ({
            kittyPid: Number(pid) || 0,
            osWindowId: 0,
            wmClass: "kitty",
            focused: true,
            session: groups[pid].session,
            tabs: groups[pid].tabs
        }));
    }
    readonly property var tabs: tabsLive ? tabsDoc.windows.map(normalizeWindow) : fallbackTabs()

    // On screen: the pane ("pid:w") is in the tab kitty shows, in the kitty
    // window that has the keyboard, and you're here (not locked, screens
    // on). A sudo asking for its password in the terminal you're typing in,
    // or an agent finishing in front of you, is no news for the notch; it
    // still lands in the list. Hyprland must agree that kitty is focused
    // (kitty's own flag can lag a focus change).
    function onScreen(jump) {
        if (!jump || !tabsLive || Saver.away) return false;
        const [pid, w] = String(jump).split(":");
        const win = tabsDoc.windows.find(x => String(x.kitty_pid) === pid && x.focused);
        if (!win) return false;
        const top = Hyprland.activeToplevel;
        const cls = top && top.wayland ? String(top.wayland.appId || "") : "";
        if (cls !== String(win.wm_class || "kitty")) return false;
        return (win.tabs || []).some(t => t.active && (String((t.action || {}).w) === w || String(t.agent_window) === w));
    }

    // Tab titles carry the agent's status glyph (✳ ◐ ◑ …): drop it.
    function clean(t) {
        return (t || "").replace(/^[^A-Za-z0-9~/.\u00C0-\u024F\u0400-\u04FF\u0900-\u097F]+\s*/, "");
    }

    // One agents.json row in the shape the island and the Agents tab already use, plus the live fields.
    function fromFeed(a) {
        const words = { working: "working", waiting: "needs you", done: "done", idle: "idle",
                        limited: "hit a limit", error: "error" };
        // A limit whose reset has passed is over, whatever the file still says
        // (kittymux rewrites it on its next scan): it reads ready, not "resets
        // in 0m", and nothing lights amber for it.
        const state = a.state === "limited" && a.limit_reset && a.limit_reset * 1000 <= root.now ? "idle" : a.state;
        let status = state !== a.state ? "limit reset · ready" : words[a.state] || a.state || "";
        if (a.state === "error" && a.error) status = a.error;
        if (state === "limited" && a.limit_reset) {
            const mins = Math.max(0, Math.round((a.limit_reset - root.now / 1000) / 60));
            const h = Math.floor(mins / 60), m = mins % 60;
            status += " · resets in " + (h ? h + "h" + (m ? " " + m + "m" : "") : m + "m");
        }
        return {
            key: a.key,
            agent: a.agent,
            brand: a.brand || "",
            title: clean(a.title) || a.tab_title || a.agent,
            where: a.cwd || "",
            status: status,
            state: state,
            account: a.account || "",            // "" = the default config dir (kittymux)
            limitReset: a.limit_reset || 0,
            question: a.question || "",
            progress: a.progress,
            working: a.state === "working",
            needs: a.state === "waiting",
            since: a.since || 0,                 // unix s: when it entered this state
            project: a.project || "",
            pid: a.kitty_pid, w: String(a.window_id || ""),
            action: a.action
        };
    }

    // pick's text is laid out for a menu: "◐  claude  ◑ Title   ~/cwd   working".
    function parse(r) {
        const parts = r.text.split(/\s{2,}/).map(s => s.trim()).filter(s => s);
        const strip = clean;
        return {
            key: r.jkey || JSON.stringify(r.action),
            agent: r.agent,
            title: strip(parts[2]) || r.agent,
            where: parts[3] || "",
            status: parts.slice(4).join(" · "),
            working: r.tone === "active",
            action: r.action
        };
    }

    // The real brand mark (shell/assets/brands, tinted copies of kittymux's
    // assets/icons), else kittymux's own notification art.
    readonly property var brands: ({
        claude: "claude", "claude-code": "claudecode", codex: "openai", openai: "openai", cursor: "cursor",
        "cursor-agent": "cursor", gemini: "googlegemini", agy: "antigravity", antigravity: "antigravity",
        grok: "grok", devin: "devin", opencode: "opencode", amp: "amp", goose: "goose", kimi: "kimi",
        qwen: "qwen", vibe: "mistralvibe", junie: "junie", kilo: "kilo", auggie: "auggie", droid: "factorydroid",
        kiro: "kiro", "kiro-cli": "kiro", pi: "pi", fx: "fx", kittymux: "kittymux"
    })
    readonly property string brandDir: Qt.resolvedUrl("../assets/brands")
    function brand(agent) {
        const name = (agent || "").toLowerCase().replace(/[^a-z0-9-]/g, "");
        return brands[name] ? brandDir + "/" + brands[name] + ".svg" : "";
    }
    function tile(agent) {
        const name = (agent || "").toLowerCase().replace(/[^a-z0-9-]/g, "");
        return brands[name] ? brandDir + "/tiles/" + brands[name] + ".svg" : "";
    }
    function icon(agent) {
        const name = (agent || "").toLowerCase().replace(/[^a-z0-9-]/g, "");
        return brand(name) || (name && iconDir ? "file://" + iconDir + "/" + name + ".png" : "");
    }

    // ── Actions ──────────────────────────────────────────────────────────
    function act(action) {
        Island.closeSpecial();
        run([muxBin(), "act", JSON.stringify(action)]);
    }
    function jumpEvent(id) {
        Island.closeSpecial();
        run([muxBin(), "inbox", "jump", id]);
    }
    function ack(id) {
        run([muxBin(), "inbox", "ack", id]);
    }
    function ackAll() {
        run([muxBin(), "inbox", "ack", "--all"]);
    }
    function openPanel() {
        run([muxBin(), "panel", "toggle"]);
    }

    // ── Answer a permission prompt from the notch (owner said yes, 2026-11-13)
    // `kittymux answer KEY allow|deny --expect Q`: kittymux re-reads the pane
    // and types only if that exact prompt is still on screen; otherwise it
    // refuses (exit 3, why on stderr) and nothing is typed. Claude Code and
    // Codex only (their menus are known); a row waiting, with its question.
    // KUWAI_ANSWER_DRYRUN=1 adds --dry-run: every check, nothing typed.
    //   answers: { key: { busy, done: "allow"|"deny"|"", why } }
    property var answers: ({})
    readonly property bool answerDry: Quickshell.env("KUWAI_ANSWER_DRYRUN") === "1"
    function safeKey(k) { return /^[A-Za-z0-9._-]{1,128}$/.test(String(k || "")) && k !== "." && k !== ".."; }
    function promptPin(r) { return Ap.promptPin(r, (inbox && inbox.events) || []); }
    function canAnswer(r) {
        if (!r || !safeKey(r.key)) return false;
        if (asks[r.key]) return String(asks[r.key].what || "").trim() !== "";
        return !!r && !!r.key && r.needs === true && /^(claude|codex)$/.test(String(r.agent || "").toLowerCase()) && promptPin(r) !== "";
    }

    // ── Asked through the hook (kittymux bin/mux-ask) ───────────────────
    // Claude Code / Codex run a PermissionRequest hook before they show their
    // prompt; kittymux's publishes asks/<pane key>.json and waits for
    // asks/<pane key>.answer. Answering writes that file: the agent gets the
    // decision from its own hook, nothing is typed, nothing is read off the
    // screen. Without a request file, Allow/Deny falls back to `kittymux answer`.
    readonly property string asksDir: Paths.kittymuxState + "/asks"
    property var asks: ({})                     // pane key → { what, tool, agent, until }
    // The folder is watched only if it exists when the watch starts: make it
    // first (private: the requests name commands), then watch.
    property bool asksReady: false
    Process {
        running: true
        command: ["sh", "-c", "mkdir -p \"$1\" && chmod 700 \"$1\"", "sh", root.asksDir]
        onExited: code => root.asksReady = code === 0
    }
    readonly property bool answererLive: root.asksReady && (root.available || root.live || root.tabsLive) && !Saver.locked && !Saver.showing && !Saver.sessionAway
    property bool markerReady: false
    function heartbeat() {
        if (!answererLive || answererBeat.running || answererCreate.running || answererDrop.running) return;
        if (markerReady) answererBeat.running = true;
        else answererCreate.running = true;
    }
    Process {
        id: answererBeat
        command: ["touch", "-h", "--", root.asksDir + "/.answerer"]
        stderr: StdioCollector {}
        onExited: code => {
            if (root.answererLive && code !== 0) answererCreate.running = true;
            else if (!root.answererLive) answererDrop.running = true;
        }
    }
    Process {
        id: answererCreate
        command: ["sh", "-c", "umask 077; tmp=$(mktemp -- \"$1.tmp.XXXXXX\") && mv -fT -- \"$tmp\" \"$1\"", "sh", root.asksDir + "/.answerer"]
        onExited: code => {
            root.markerReady = root.answererLive && code === 0;
            if (!root.answererLive) answererDrop.running = true;
        }
    }
    Process {
        id: answererDrop
        command: ["rm", "-f", root.asksDir + "/.answerer"]
        onExited: if (root.answererLive) Qt.callLater(root.heartbeat)
    }
    TickListener {
        every: "fiveSeconds"
        running: root.answererLive
        triggeredOnStart: true
        onTriggered: root.heartbeat()
    }
    onAnswererLiveChanged: if (!answererLive && asksReady) {
        markerReady = false;
        if (!answererDrop.running) answererDrop.running = true;
    }
    Component.onDestruction: if (asksReady) Quickshell.execDetached(["rm", "-f", root.asksDir + "/.answerer"])
    TickListener {
        every: "fiveSeconds"
        running: root.running.some(r => r.needs) && !Saver.locked && !Saver.showing
        onTriggered: askRead.running = true
    }
    Connections {
        target: Saver
        function onLockedChanged() { if (!Saver.locked) askRead.running = true; }
    }
    FolderListModel {
        folder: root.asksReady ? "file://" + root.asksDir : ""
        nameFilters: ["*.json"]
        showDirs: false
        onCountChanged: askRead.running = true
        onStatusChanged: if (status === FolderListModel.Ready) askRead.running = true
    }
    Process {
        id: askRead
        command: ["sh", "-c", "set -- \"$1\"/*.json; [ -e \"$1\" ] && jq -cs . \"$@\" 2>/dev/null || echo []", "sh", root.asksDir]
        stdout: StdioCollector {
            onStreamFinished: {
                const m = {};
                try { for (const a of JSON.parse(text)) if (a && a.key && (!a.until || a.until * 1000 > Date.now())) m[a.key] = a; } catch (e) {}
                root.asks = m;
            }
        }
    }
    function askFor(r) { return r && r.key ? asks[r.key] || null : null; }
    function setAnswer(key, v) { const a = Object.assign({}, answers); if (v) a[key] = v; else delete a[key]; answers = a; }
    function answer(r, choice) {
        if (!canAnswer(r) || (choice !== "allow" && choice !== "deny")) return;
        if (answers[r.key] && answers[r.key].busy) return;
        setAnswer(r.key, { busy: true, done: "", why: "" });
        if (asks[r.key] && !answerDry) {
            // The hook waits for this file; written atomically, readable only by you.
            const id = String(asks[r.key].id || "");
            const reply = /^[0-9a-f]{8,64}$/.test(id) ? choice + " " + id : choice;
            replier.createObject(root, { key: r.key, choice: choice, command: ["sh", "-c",
                "umask 077; printf %s \"$2\" > \"$1.tmp\" && mv -f \"$1.tmp\" \"$1\"", "sh", asksDir + "/" + r.key + ".answer", reply] }).running = true;
            return;
        }
        const pin = promptPin(r);
        if (!pin) {
            setAnswer(r.key, { busy: false, done: "", why: Ap.failure("changed") });
            return;
        }
        const cmd = [muxBin(), "answer", r.key, choice, "--prompt-id", pin];
        if (answerDry) cmd.push("--dry-run");
        answerer.createObject(root, { command: cmd, key: r.key, choice: choice }).running = true;
    }
    Component {
        id: replier
        Process {
            property string key
            property string choice
            onExited: code => {
                root.setAnswer(key, code === 0 ? { busy: false, done: choice, why: "" } : { busy: false, done: "", why: Ap.failure("hook") });
                answerClear.restart();
                destroy();
                refresh.restart();
            }
        }
    }
    Component {
        id: answerer
        Process {
            property string key
            property string choice
            stdout: StdioCollector { id: aOut }
            stderr: StdioCollector { id: aErr }
            onExited: code => {
                const why = (aErr.text || "").trim().split("\n").pop();
                // 0 typed (or would have, dry run) · 3 refused · 1 pane gone · 2 bad args
                if (code === 0) root.setAnswer(key, { busy: false, done: choice, why: root.answerDry ? (aOut.text || "").trim() : "" });
                else root.setAnswer(key, { busy: false, done: "", why: Ap.failure(code === 1 ? "closed" : code === 3 ? "changed" : "") });
                if (code !== 0) console.warn("kittymux answer " + key + " " + choice + ": exit " + code + " " + why);
                answerClear.restart();
                destroy();
                refresh.restart();
            }
        }
    }
    // A refusal's reason is read, then goes; a done answer goes with the row.
    Timer { id: answerClear; interval: 6000; onTriggered: { const a = {}; for (const k in root.answers) if (root.answers[k].busy) a[k] = root.answers[k]; root.answers = a; } }

    function run(cmd) {
        const p = runner.createObject(root, { command: cmd });
        p.running = true;
    }
    Component {
        id: runner
        Process {
            onExited: { destroy(); refresh.restart(); }
        }
    }

    // ── Sources ──────────────────────────────────────────────────────────
    Component.onCompleted: probe.running = true
    Process {
        id: probe
        command: ["sh", "-c", "command -v kittymux"]
        stdout: StdioCollector { id: probeOut }
        onExited: code => {
            const found = (probeOut.text || "").trim().split("\n")[0];
            root.bin = code === 0 ? found : "";
            root.available = code === 0 && found !== "";
            if (root.available) pick.running = true;
        }
    }

    property string lastInboxText: ""
    property string lastTabsText: ""
    property string lastRowsText: ""
    FileView {
        id: inboxFile
        path: root.available ? root.stateDir + "/inbox-snapshot.json" : ""
        watchChanges: !root.away
        printErrors: false
        onFileChanged: { reload(); refresh.restart(); }
        onLoaded: {
            const raw = text();
            if (raw === root.lastInboxText) return;
            try { root.inbox = JSON.parse(raw); root.lastInboxText = raw; } catch (e) {}
        }
    }

    function load(text) {
        if (root.feedPinned) return;
        let doc = null;
        try { doc = JSON.parse(text); } catch (e) { return; }
        const next = FeedLogic.ingest(beatBox.sig, beatBox.beats, doc, Date.now(), staleS);
        beatBox.beats = next.beats;
        beatBox.sig = next.sig;
        root.heartbeats = next.hasBeats;
        root.loaded = true;
        if (next.changed) root.feed = next.doc;
        else if (next.revived) root.now = Date.now();
    }
    FileView {
        id: agentsFile
        path: root.available ? root.stateDir + "/agents.json" : ""
        watchChanges: !root.away
        printErrors: false
        onFileChanged: reload()
        onLoaded: root.load(text())
        onLoadFailed: if (!root.feedPinned) { root.beatBox.sig = ""; root.heartbeats = false; root.feed = null; }
    }

    FileView {
        id: tabsFile
        path: root.available ? root.stateDir + "/tabs.json" : ""
        watchChanges: !root.away
        printErrors: false
        onFileChanged: reload()
        onLoaded: {
            const raw = text();
            if (raw === root.lastTabsText) return;
            try { root.tabsDoc = JSON.parse(raw); root.lastTabsText = raw; } catch (e) {}
        }
        onLoadFailed: { root.lastTabsText = ""; root.tabsDoc = null; }
    }

    Timer { id: refresh; interval: 300; onTriggered: if (!pick.running) pick.running = true }
    Timer { interval: root.away ? 60000 : 20000; repeat: true; triggeredOnStart: true; running: root.available && !root.watching && !root.live && !root.away; onTriggered: if (!pick.running) pick.running = true }
    readonly property var working: running.filter(r => r.working)
    Timer {
        interval: root.live ? 30000 : 4000
        repeat: true
        running: root.available && root.watching && !root.away
        onTriggered: if (!pick.running) pick.running = true
    }
    Process {
        id: pick
        command: [root.muxBin(), "pick", "--json"]
        stdout: StdioCollector {
            onStreamFinished: {
                if (text !== root.lastRowsText) {
                    try { root.rows = JSON.parse(text); root.lastRowsText = text; } catch (e) {}
                }
                root.loaded = true;
            }
        }
    }
}
