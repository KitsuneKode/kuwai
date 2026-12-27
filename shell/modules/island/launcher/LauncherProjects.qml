import QtQuick
import Quickshell
import Quickshell.Io
import qs.config
import qs.services

Scope {
    id: projects
    required property var owner
    property var stage: null
    property var trees: null
    property bool failed: false
    readonly property bool browsing: /^\s*worktrees?(?:\s|$)/i.test(owner.query)
    readonly property bool live: browsing && owner.showing && !stage
    property var review: null
    property int serial: 0
    readonly property var preview: stage?.review || review
    readonly property var rows: !browsing ? [] : preview ? reviewRows(preview) : stage
        ? treeRows(owner.query, stage.trees, stage.sessions || [], stage.tabs || [], [], !!stage.failed, owner.home)
        : live ? treeRows(owner.query, trees, Agents.sessions, Kittymux.tabs, owner.windowSnap, failed, owner.home) : []
    onLiveChanged: { trees = null; failed = false; review = null; }

    function back() {
        if (!review) return false;
        const path = review.path;
        review = null;
        const i = owner.results.findIndex(r => r.kind === "worktree" && r.path === path);
        if (i >= 0) { owner.current = i; owner.remember(); owner.reveal(); }
        return true;
    }
    function reviewRows(r) {
        const list = [{ kind: "projectBack", name: r.name, sub: "Back to worktrees", mark: "arrow-left" }];
        const header = name => list.push({ kind: "header", name });
        if (r.error) header("Couldn’t read project settings");
        else if (!r.plan) header("Checking project tools…");
        else if (!r.plan.ready) header("Kitty and Neovim are required");
        else {
            let line = "";
            for (const part of r.plan.tools.join(" · ").split(" · ").filter(Boolean)) {
                if (line && line.length + part.length > 28) { header(line); line = ""; }
                line = line ? line + " · " + part : part;
            }
            header(line || "No tool settings found");
            header("Free workspace · Kitty and Neovim");
            header("Allow project settings to run code?");
            const names = { codex: "Codex", claude: "Claude Code", opencode: "opencode" };
            for (const agent of ["", ...r.plan.agents]) {
                list.push({ kind: "projectStart", key: agent || "terminal", agent, digest: r.plan.digest,
                    name: agent ? "Open with " + names[agent] : "Open without an agent", mark: "terminal" });
            }
        }
        return list;
    }
    function prepare(row) {
        if (!live || review || !trees?.some(t => t.path === row.path)) return;
        if (row.projectWindow && owner.hands.focusWindow({ toplevel: row.projectWindow })) { Island.close(); return; }
        const request = { serial: ++serial, path: row.path, name: row.name, branch: row.branch };
        review = request;
        reader.createObject(projects, { request }).running = true;
    }
    Component {
        id: reader
        Process {
            id: check
            required property var request
            command: ["setpriv", "--pdeathsig", "KILL", "--", Paths.bin + "/kuwai-dev", "-C", request.path, "review"]
            stdout: StdioCollector {
                onStreamFinished: {
                    if (projects.review?.serial !== check.request.serial) return;
                    let plan = null;
                    try { plan = JSON.parse(text); } catch (_) {}
                    if (plan?.branch !== check.request.branch) plan = null;
                    projects.review = { path: check.request.path, name: check.request.name, plan, error: !plan };
                }
            }
            onExited: code => {
                if (code && projects.review?.serial === request.serial) projects.review = { name: request.name, path: request.path, error: true };
                destroy();
            }
        }
    }
    function choose(row) {
        if (row.kind === "projectBack") { back(); return; }
        if (!live || !review?.plan?.ready || review.plan.digest !== row.digest || Saver.sessionAway
            || !trees?.some(t => t.path === review.path) || !rows.some(r => r.kind === "projectStart" && r.agent === row.agent)) return;
        const cmd = [Paths.bin + "/kuwai-dev", "-C", review.path, "start", "--notify", "--approved", row.digest];
        if (row.agent) cmd.push("--agent", row.agent);
        Island.close();
        Apps.run(cmd);
    }

    function taskRows(items, next, done) {
        const rows = items.map(it => {
            const pane = it.pane || {}, thread = it.t3 || {}, hook = it.hook || {};
            const project = pane.project || (thread.project !== "No project" && thread.project) || hook.project
                || String(pane.where || hook.cwd || "").split("/").filter(Boolean).pop() || "";
            const first = next && next.key === it.key;
            const status = it.word || "Working";
            const model = String(thread.model || hook.model || pane.model || "").slice(0, 96);
            return { kind: "task", key: it.key, agent: it.agent, priority: !!first, name: it.title || project || it.agent,
                sub: [status, project, it.agent, model].filter(Boolean).join(" · "), glyph: "\u{f0e7b}",
                also: "agent task project " + model.replace(/(\d)[-_](\d)/g, "$1.$2") + (first ? " return resume next away attention" : "") };
        });
        if (!next && done > 0) rows.unshift({ kind: "task", priority: true, name: "Review finished work",
            sub: done + (done === 1 ? " task finished" : " tasks finished") + " since you checked Agents",
            glyph: "\u{f0e7b}", also: "return resume next away attention" });
        return rows;
    }
    function returnToTask(key) {
        const screenName = Island.screen;
        const item = key && Agents.items.find(it => it.key === key);
        if (item) {
            Island.close();
            if (Agents.go(item)) return;
        }
        Island.open("agents", screenName, "key");
    }

    function folder(item) {
        return item.t3?.worktree || item.hook?.cwd || item.pane?.where || "";
    }
    function treeRows(query, listings, sessions, windows, snapshot, error, home) {
        const note = sub => [{ kind: "tips", name: "", sub, tips: [] }];
        if (error) return note("Couldn’t read your projects. Reopen Worktrees to try again.");
        if (!listings) return note("Finding worktrees…");
        const term = query.trim().replace(/^worktrees?\s*/i, "").toLowerCase();
        const trees = listings.slice().sort((a, b) => b.path.length - a.path.length);
        const place = raw => {
            const path = raw.startsWith("~/") ? home + raw.slice(1) : raw;
            return trees.find(t => path === t.path || path.startsWith(t.path + "/"))?.path;
        };
        const agents = new Map(), tabs = new Map();
        for (const item of sessions) {
            const path = place(folder(item));
            if (path && (!agents.has(path) || item.state === "needs")) agents.set(path, item);
        }
        for (const win of windows) for (const tab of win.tabs) {
            const path = place(tab.cwd || "");
            if (path && (!tabs.has(path) || tab.needsYou)) tabs.set(path, tab);
        }
        const rows = [];
        for (const t of listings) {
            const agent = agents.get(t.path), tab = tabs.get(t.path);
            const byClass = id => snapshot.find(w => (w.toplevel?.lastIpcObject?.initialClass || w.cls) === id);
            const projectWindow = byClass(t.appId + "-project")?.toplevel;
            const win = byClass(t.appId);
            const waiting = agent?.state === "needs" || !!tab?.needsYou;
            const state = [waiting ? "Needs you" : "", agent?.agent || tab?.agent, projectWindow ? "Project open" : tab || win ? "Terminal" : ""].filter(Boolean);
            const name = t.project + " · " + t.branch, sub = state.join(" · ") || "No open session";
            if (term && !(name + " " + sub).toLowerCase().includes(term)) continue;
            rows.push({ kind: "worktree", name, sub, path: t.path, branch: t.branch, waiting, agentKey: agent?.key,
                tabAction: tab?.action, projectWindow, toplevel: win?.toplevel || projectWindow, focusable: !!(agent || tab?.action || win || projectWindow) });
        }
        if (!rows.length) return note(term ? "No matching worktrees" : "No Git projects found");
        rows.sort((a, b) => Number(b.waiting) - Number(a.waiting) || a.name.localeCompare(b.name));
        return [{ kind: "header", name: "Worktrees" }, ...rows];
    }
    function openTree(row) {
        if (!live || !trees?.some(t => t.path === row.path)) return;
        Island.close();
        Apps.run(row.toplevel ? [Paths.bin + "/kuwai-term", "--dir", row.path]
            : [Paths.bin + "/kuwai-dev", "-C", row.path, "open"]);
    }
    function activate(row) {
        if (!live || !trees?.some(t => t.path === row.path)) return;
        if (!row.focusable) { openTree(row); return; }
        const current = rows.find(r => r.path === row.path);
        if (!current) return;
        const agent = current.agentKey && Agents.sessions.find(it => it.key === current.agentKey);
        if (agent && Agents.go(agent)) { Island.close(); return; }
        if (current.tabAction) { Island.close(); Kittymux.act(current.tabAction); return; }
        if (current.toplevel && owner.hands.focusWindow(current)) { Island.close(); return; }
        owner.say("That session is no longer open");
    }
    LazyLoader {
        active: projects.live
        Process {
            command: ["setpriv", "--pdeathsig", "KILL", "--", Paths.bin + "/kuwai-dev", "launcher"]
            stdinEnabled: true
            running: true
            onStarted: {
                const folders = Agents.sessions.map(projects.folder);
                for (const win of Kittymux.tabs) for (const tab of win.tabs) if (tab.cwd) folders.push(tab.cwd);
                write(JSON.stringify(Array.from(new Set(folders.filter(Boolean))).slice(0, 128)) + "\n");
                stdinEnabled = false;
            }
            stdout: StdioCollector {
                onStreamFinished: {
                    if (!projects.live) return;
                    try { projects.trees = JSON.parse(text); } catch (_) { projects.failed = true; }
                }
            }
            onExited: code => { if (projects.live && code !== 0) projects.failed = true; }
        }
    }
}
