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
    readonly property var rows: !browsing ? [] : stage
        ? treeRows(owner.query, stage.trees, stage.sessions || [], stage.tabs || [], [], !!stage.failed, owner.home)
        : live ? treeRows(owner.query, trees, Agents.sessions, Kittymux.tabs, owner.windowSnap, failed, owner.home) : []
    onLiveChanged: { trees = null; failed = false; }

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
            const win = snapshot.find(w => (w.toplevel?.lastIpcObject?.initialClass || w.cls) === t.appId);
            const waiting = agent?.state === "needs" || !!tab?.needsYou;
            const state = [waiting ? "Needs you" : "", agent?.agent || tab?.agent, tab || win ? "Terminal" : ""].filter(Boolean);
            const name = t.project + " · " + t.branch, sub = state.join(" · ") || "No open session";
            if (term && !(name + " " + sub).toLowerCase().includes(term)) continue;
            rows.push({ kind: "worktree", name, sub, path: t.path, waiting, agentKey: agent?.key,
                tabAction: tab?.action, toplevel: win?.toplevel, focusable: !!(agent || tab?.action || win) });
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
