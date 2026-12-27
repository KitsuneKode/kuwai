export function ended(s) {
    return s.state === "done" || s.state === "error" || s.state === "limited";
}

export function runKey(s) {
    if (!s || !ended(s)) return "";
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
        if (!byThread.has(i.thread)) byThread.set(i.thread, []);
        byThread.get(i.thread).push(i);
    }
    const out = [];
    for (const s of sessions) {
        const asks = s.src === "t3" && s.state === "needs" && byThread.get(s.thread);
        if (!asks) { out.push(s); continue; }
        for (const i of asks) {
            out.push(Object.assign({}, s, {
                key: JSON.stringify([s.key, i.askId]), t3: i, t: Date.parse(i.at) || 0,
                stateKey: i.ask, question: i.question || i.request?.prompt || ""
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

export function arrange(rows, grouped, expanded) {
    const order = ["Needs you", "Finished", "Working"];
    const sorted = rows.filter(r => r.state !== "idle" || r.stateKey === "blocked").sort((a, b) =>
        order.indexOf(section(a)) - order.indexOf(section(b)) || (!!b.answerable - !!a.answerable)
        || (a.state === "needs" ? (a.t || Infinity) - (b.t || Infinity) : b.t - a.t));
    const groups = new Map();
    for (const r of sorted) {
        const project = r.project || "No project";
        const id = grouped ? (r.item?.projectId || project) : "";
        if (!groups.has(id)) groups.set(id, []);
        groups.get(id).push(Object.assign({}, r, { project, group: id, section: section(r) }));
    }
    const out = [];
    for (const [id, items] of groups) {
        const work = items.filter(r => r.section === "Working");
        if (work.length <= 2) { out.push(...items); continue; }
        out.push(...items.slice(0, -work.length));
        const open = expanded.includes(id);
        out.push({ key: "fold:" + id, group: id, project: work[0].project, section: "Working", fold: true,
            title: open ? "Hide work" : "Show work", state: "working", agent: "", src: "fold", open });
        if (open) out.push(...work);
    }
    return out;
}
