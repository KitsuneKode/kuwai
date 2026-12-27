import { stateOf, stateGlyph } from "./t3.mjs";

export function ended(s) {
    return s.state === "done" || s.state === "error" || s.state === "limited";
}

export function runKey(s) {
    if (!s || !ended(s)) return "";
    if (s.t3?.failureRun) return JSON.stringify([s.key, "helper", s.t3.failureRun]);
    const id = s.t3?.run || s.event || s.t3?.at || s.hook?.since || s.t || s.hook?.updated_at;
    return id ? JSON.stringify([s.key, String(id)]) : "";
}

export function restore(text) {
    try {
        const keys = JSON.parse(text);
        if (Array.isArray(keys)) return keys.filter(k => typeof k === "string" && k && k.length <= 1024).slice(-512);
    } catch (e) {}
    return [];
}

export function change(keys, key, done) {
    if (!key || key.length > 1024) return keys;
    const next = keys.filter(k => k !== key);
    return done ? next.concat([key]).slice(-512) : next;
}

export function changeAll(keys, all, done) {
    return all.reduce((left, key) => change(left, key, done), keys);
}

export function fresh(sessions, lookedAt, seen = []) {
    const read = new Set(seen);
    return sessions.filter(s => {
        const t = s.t > 0 && s.t < 1e12 ? s.t * 1000 : s.t || 0;
        return ended(s) && s.state !== "error" && !read.has(runKey(s)) && (t ? t > lookedAt : !lookedAt);
    });
}

export function visibleKeys(rows, top, bottom) {
    const keys = [];
    for (const row of rows) {
        if (row.modelData?.fresh && row.heading > 0 && row.y + (row.headH || 0) >= top && row.y + row.heading <= bottom)
            keys.push(row.modelData.runKey);
    }
    return keys;
}

export function unread(sessions, keys) {
    const hidden = new Set(keys);
    return sessions.filter(s => !hidden.has(runKey(s)));
}

export function paneResults(panes, events) {
    const output = [];
    for (const pane of panes) {
        if (pane.state !== "done" || !pane.pid || !pane.w) {
            output.push(pane);
            continue;
        }
        const matches = events.filter(e => e.kind === "done" && String(e.pid) === String(pane.pid) && String(e.w) === String(pane.w));
        const latest = matches[0];
        if (!latest || latest.status === "unread") {
            output.push(latest ? Object.assign({}, pane, { event: latest.id }) : pane);
        }
    }
    return output;
}

export function requests(sessions, threads) {
    const byThread = new Map();
    for (const i of threads) {
        if (i.status !== "waiting" || !i.askId) continue;
        const id = JSON.stringify([i.env, i.thread]);
        if (!byThread.has(id)) byThread.set(id, new Map());
        byThread.get(id).set(i.askId, i);
    }
    const out = [];
    for (const s of sessions) {
        const asks = s.src === "t3" && s.state === "needs" && byThread.get(JSON.stringify([s.t3?.env, s.thread]));
        if (!asks) { out.push(s); continue; }
        for (const i of asks.values()) {
            const state = stateOf(i);
            out.push(Object.assign({}, s, {
                key: JSON.stringify([s.key, i.askId]), t3: i, t: Date.parse(i.at) || 0,
                stateKey: state.key, glyph: stateGlyph(state.key), word: state.word, question: i.question || i.request?.prompt || ""
            }));
        }
    }
    return out;
}

export function plain(value, limit) {
    return String(value || "").slice(0, limit).replace(/[\u0000-\u001f\u007f\u202a-\u202e\u2066-\u2069]/g, " ").replace(/\s+/g, " ").trim();
}

export function lastWords(value) {
    const text = plain(String(value || "").slice(-1600)
        .replace(/<oai-mem-citation>[\s\S]*$/, "")
        .replace(/\[([^\]]+)\]\([^)]*\)/g, "$1").replace(/[*\x60]+/g, ""), 1600);
    const parts = text.split(/([.!?。！？]+)(?:\s+|$)/);
    if (!parts[parts.length - 1]) parts.pop();
    const tail = parts.slice(parts.length % 2 ? -3 : -4).join(" ").replace(/\s+([.!?。！？])/g, "$1");
    return tail.length > 240 ? "…" + tail.slice(-239) : tail;
}

export function evidence(i) {
    const f = i?.files;
    const files = f ? f.count + (f.count === 1 ? " file" : " files") + "  +" + f.additions + " −" + f.deletions : "";
    const tests = Number.isInteger(i?.testExit) ? (i.testExit === 0 ? "Test command passed" : "Test command failed") : "";
    return [files, tests].filter(Boolean).join(" · ");
}

function section(row) {
    return row.state === "needs" ? "Needs you" : ended(row) ? "Finished" : "Working";
}

export function groupOf(row, grouped) {
    return grouped ? (row.item?.projectId || row.project || "No project") : "";
}

export function clearable(rows, grouped, group) {
    return rows.filter(r => r.runKey && ended(r) && groupOf(r, grouped) === group).map(r => r.runKey);
}

const FOLDS = { Finished: { keep: 4, over: 5 }, Working: { keep: 0, over: 2 } };

function folded(items, name, group, expanded) {
    const list = items.filter(r => r.section === name), rule = FOLDS[name];
    if (!rule || list.length <= rule.over) return list;
    const foldId = name + ":" + group, open = expanded.includes(foldId), more = list.length - rule.keep;
    const unseen = list.slice(rule.keep).filter(r => r.fresh).length;
    const earlier = "Show " + more + (unseen ? " more · " + unseen + " new" : " earlier");
    const bar = { key: "fold:" + foldId, foldId, group, project: list[0].project, section: name, fold: true,
        title: name === "Working" ? (open ? "Hide work" : "Show work") : open ? "Hide earlier" : earlier,
        state: name === "Working" ? "working" : "done", agent: "", src: "fold", open };
    return list.slice(0, rule.keep).concat([bar], open ? list.slice(rule.keep) : []);
}

export function lastUpdate(at, now) {
    const minutes = Math.floor((now - Date.parse(at)) / 60000);
    if (!Number.isFinite(minutes) || minutes < 0) return "";
    return "Last update " + (minutes < 1 ? "just now" : minutes < 60 ? minutes + " min ago"
        : minutes < 1440 ? Math.floor(minutes / 60) + " h ago" : Math.floor(minutes / 1440) + " d ago");
}

const states = { running: "Working", starting: "Starting", preparing: "Preparing", pending: "Pending", queued: "Queued",
    waiting: "Waiting", needs: "Needs you", failed: "Failed", completed: "Done", cancelled: "Stopped", interrupted: "Stopped" };

export function familyLine(item) {
    const helpers = item?.helpers || [];
    if (!helpers.length) return "";
    const n = helpers.length;
    const count = n + (n === 1 ? " helper" : " helpers");
    const target = item.blocked && helpers.find(h => h.thread === item.awaited && ["running", "needs", "waiting", "preparing", "starting"].includes(h.status));
    const name = plain(target?.title, 180);
    const working = helpers.filter(h => h.status === "running" && h !== target).length;
    if (name) return "Waiting for " + name + (working ? " · " + working + (working === 1 ? " other" : " others") + " working" : "");
    if (working === n) return count + " working";
    for (const state of ["failed", "needs", "completed", "running", "waiting", "queued"]) {
        const num = helpers.filter(h => h.status === state).length;
        if (num) return count + " · " + num + " " + (state === "needs" ? (num === 1 ? "needs you" : "need you") : states[state].toLowerCase());
    }
    return count;
}

function appendFamily(out, row, expanded) {
    const summary = familyLine(row.item);
    if (!summary) { out.push(row); return; }
    const open = expanded.includes(row.key);
    out.push(Object.assign({}, row, { summary, open }));
    if (!open) return;
    for (const child of row.item.helpers) {
        appendFamily(out, {
            key: JSON.stringify(["helper", row.session?.key || row.key, child.thread]), parentKey: row.key, helper: true, depth: (row.depth || 0) + 1,
            section: row.section, project: row.project, group: row.group, src: row.src,
            thread: row.thread, session: row.session, agent: row.agent, item: child,
            word: states[child.status] || "", state: child.status === "failed" ? "error" : "idle",
            title: plain(child.title, 180) || "Helper"
        }, expanded);
    }
}

export function arrange(rows, grouped, expanded) {
    const order = ["Needs you", "Finished", "Working"];
    const sorted = rows.filter(r => r.state !== "idle" || r.stateKey === "blocked").sort((a, b) =>
        order.indexOf(section(a)) - order.indexOf(section(b)) || (!!b.answerable - !!a.answerable)
        || (a.state === "needs" ? (a.t || Infinity) - (b.t || Infinity) : b.t - a.t));
    const groups = new Map();
    for (const r of sorted) {
        const project = r.project || "No project";
        const id = groupOf(r, grouped);
        if (!groups.has(id)) groups.set(id, []);
        groups.get(id).push(Object.assign({}, r, { project, group: id, section: section(r) }));
    }
    const out = [];
    for (const [id, items] of groups) {
        for (const name of order) {
            for (const row of folded(items, name, id, expanded)) appendFamily(out, row, expanded);
        }
    }
    return out;
}
