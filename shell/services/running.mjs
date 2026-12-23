// @ts-check
import { bytes as sizeText } from "./sizes.mjs";
import { matches, words } from "./rowFilter.mjs";
import { iconOf } from "../config/agentRegistry.mjs";

/** @typedef {{ port: number, host: string, reach: "here" | "one" | "all" }} Port */
/** @typedef {{ pid: number, start: number, comm: string, cpu: number, mem: number, protected: boolean }} Child */
/** @typedef {{ key: string, kind: string, section: string, label: string, id: string, what: string, project: string, copy: string,
 *   inside: string, from: string, about: string, holds: number, ports: Port[], cpu: number, mem: number, swap: number, procs: number,
 *   agents: number, age: number, restarts: boolean, windows: number, guard: "" | "ask" | "no", why: string, pid: number, start: number,
 *   main: string, children: Child[] }} Row */
/** @typedef {{ by: string, dir: string }} Sort */
/** @typedef {{ phase: string, key: string, name: string, process: string, forced: boolean, left: number, why: string, by: string,
 *   byKey: string, kept: number, since: number, until: number }} Job */

export const BEAT = 5;
export const NOW = 3;
export const SECTIONS = Object.freeze([
    { id: "app", text: "Apps" }, { id: "server", text: "Servers" }, { id: "container", text: "Containers" },
    { id: "service", text: "Running in the background" }, { id: "system", text: "Part of the system" }]);
const SORTS = ["cpu", "mem", "name", "port"];

/** @param {unknown} v */
function text(v) { return typeof v === "string" ? v : ""; }
/** @param {unknown} v */
function num(v) { const n = Number(v); return Number.isFinite(n) ? Math.max(0, n) : 0; }
/** @param {unknown} v a number that may be unknown: -1 */
function maybe(v) { return v === null || v === undefined ? -1 : num(v); }

/** @param {any} r @returns {Row | null} */
function rowOf(r) {
    if (!r || typeof r !== "object" || !text(r.key)) return null;
    const list = (/** @type {unknown} */ v) => Array.isArray(v) ? v.filter(x => x && typeof x === "object") : [];
    return {
        key: r.key, kind: text(r.kind), section: SECTIONS.some(s => s.id === r.section) ? r.section : "app",
        label: text(r.label) || text(r.main) || "Something unnamed", id: text(r.id), what: text(r.what), project: text(r.project),
        copy: text(r.copy), inside: text(r.inside), from: text(r.from), about: text(r.about), holds: num(r.holds),
        ports: list(r.ports).filter(p => num(p.port) > 0).map(p => ({ port: num(p.port), host: text(p.host), reach: p.reach === "all" || p.reach === "one" ? p.reach : "here" })),
        cpu: maybe(r.cpu), mem: maybe(r.mem), swap: num(r.swap), procs: num(r.procs), agents: num(r.agents), age: num(r.age),
        restarts: !!r.restarts, windows: maybe(r.windows), guard: r.guard === "no" || r.guard === "ask" ? r.guard : "", why: text(r.why),
        pid: num(r.pid), start: num(r.start), main: text(r.main),
        children: list(r.children).filter(c => num(c.pid) > 0).map(c => ({
            pid: num(c.pid), start: num(c.start), comm: text(c.comm) || String(c.pid), cpu: maybe(c.cpu), mem: maybe(c.mem), protected: !!c.protected }))
    };
}

/** @param {string} line @returns {{ cpus: number, ram: number, rows: Record<string, Row> } | null} */
export function parseFrame(line) {
    let v;
    try { v = JSON.parse(line); } catch (e) { return null; }
    if (!v || !Array.isArray(v.units)) return null;
    /** @type {Record<string, Row>} */
    const rows = {};
    for (const u of v.units) { const r = rowOf(u); if (r) rows[r.key] = r; }
    return { cpus: Math.max(1, num(v.cpus)), ram: num(v.ram), rows };
}

/** What it takes up in all: held in memory, and swapped out. -1 when it can't be read. @param {Row} r */
export function footprint(r) { return r.mem < 0 ? -1 : r.mem + r.swap; }

/** How much of the machine a row takes: its share of every processor and of the memory there is, each 0 to 1.
 * @param {Row} r @param {number} cpus @param {number} ram */
export function load(r, cpus, ram) {
    return Math.max(0, r.cpu) / (100 * Math.max(1, cpus)) + (ram > 0 ? Math.max(0, r.mem) / ram : 0);
}

/** The app's own name for itself, unless it only adds to the one already known ("T3 Code (Alpha)").
 * @param {string} label @param {string} entry */
export function appName(label, entry) {
    const flat = (/** @type {string} */ s) => s.toLowerCase().replace(/[^a-z0-9]/g, "");
    return entry && !flat(entry).startsWith(flat(label)) ? entry : label;
}

/** @param {Row} r */
export function title(r) { return r.project && (r.section === "server" || r.section === "container") && r.project !== r.label ? r.label + " · " + r.project : r.label; }

/** @param {Row} a @param {Row} b @param {Sort} sort */
export function order(a, b, sort) {
    const flip = sort.dir === "asc" ? -1 : 1;
    const la = title(a).toLowerCase(), lb = title(b).toLowerCase();
    const byName = la < lb ? -1 : la > lb ? 1 : 0;
    const cpu = Math.round(Math.max(0, b.cpu)) - Math.round(Math.max(0, a.cpu)), mem = footprint(b) - footprint(a);
    let first = 0;
    if (sort.by === "name") first = -flip * byName;
    else if (sort.by === "port") first = -flip * ((a.ports[0] ? a.ports[0].port : 1e6) - (b.ports[0] ? b.ports[0].port : 1e6));
    else if (sort.by === "mem") first = flip * mem || cpu;
    else first = flip * cpu || mem;
    return first || byName || (a.key < b.key ? -1 : a.key > b.key ? 1 : 0);
}

/** A column picked: its own direction first, then turned around, then back to the grouped list.
 * @param {Sort} sort @param {string} by @returns {Sort} */
export function pickSort(sort, by) {
    const first = by === "name" || by === "port" ? "asc" : "desc";
    if (SORTS.indexOf(by) < 0) return { by: "", dir: "" };
    if (sort.by !== by) return { by, dir: first };
    return sort.dir === first ? { by, dir: first === "asc" ? "desc" : "asc" } : { by: "", dir: "" };
}

/** @param {Sort} sort */
export function sortWords(sort) {
    const asc = sort.dir === "asc";
    if (sort.by === "name") return "Sorted by name, " + (asc ? "A to Z" : "Z to A");
    if (sort.by === "port") return "Sorted by port, " + (asc ? "lowest first" : "highest first");
    if (sort.by === "") return "Grouped, the busiest first";
    return "Sorted by " + (sort.by === "mem" ? "memory" : "processor use") + ", " + (asc ? "lowest first" : "highest first");
}

/** What a row is found by: its name, project, port, program and number. `process` rows are found by theirs too.
 * @param {Row} r @returns {string[]} */
export function fields(r) {
    return [title(r), r.main, r.id.split(".").pop() || "", r.what, r.copy, r.inside, r.from, r.about, r.pid ? String(r.pid) : ""]
        .concat(r.ports.map(p => ":" + p.port), r.children.map(c => c.comm + " " + c.pid));
}

/** A number is a port or a process number and nothing else: "3000" never finds a name with 3000 in it.
 * @param {Row} r @param {string} query */
export function found(r, query) {
    const n = /^\s*:?(\d+)\s*$/.exec(query);
    if (!n) return matches(fields(r), query);
    const port = r.ports.some(p => String(p.port).startsWith(n[1]));
    return port || (query.indexOf(":") < 0 && (String(r.pid) === n[1] || r.children.some(c => String(c.pid) === n[1])));
}

/**
 * The list as it is drawn: section headings and rows, in order. Grouped, the few that use the most stand first and are not
 * repeated; sorted or searched, one list with what the system needs last. `held` keeps every row where it was and puts
 * newcomers after their own; a heading is only there with a row under it.
 * @param {Record<string, Row>} rows
 * @param {{ mode: string, query: string, sort: Sort, cpus: number, ram: number, system: boolean, before: string[], held: boolean }} o
 * @returns {string[]} keys; a heading's begins with "#"
 */
export function arrange(rows, o) {
    const ports = o.mode === "ports", all = Object.keys(rows).map(k => rows[k]).filter(r => !ports || r.ports.length > 0);
    const asked = words(o.query).length > 0, hit = asked ? all.filter(r => found(r, o.query)) : all;
    const sort = o.sort.by !== "" ? o.sort : ports ? { by: "port", dir: "asc" } : { by: "cpu", dir: "desc" };
    const was = new Map(o.before.map((k, i) => [k, i]));
    const grouped = !ports && !asked && o.sort.by === "";
    const by = (/** @type {Row} */ a, /** @type {Row} */ b) => {
        const ia = was.get(a.key), ib = was.get(b.key);
        if (o.held && (ia !== undefined || ib !== undefined)) return (ia === undefined ? 1e9 : ia) - (ib === undefined ? 1e9 : ib);
        return grouped ? load(b, o.cpus, o.ram) - load(a, o.cpus, o.ram) || order(a, b, sort) : order(a, b, sort);
    };
    const mine = hit.filter(r => r.section !== "system").sort(by), system = hit.filter(r => r.section === "system").sort(by);
    if (!grouped) {
        const open = asked || ports || o.system;
        return mine.map(r => r.key).concat(system.length ? ["#system"] : [], open ? system.map(r => r.key) : []);
    }
    const start = o.before.indexOf("#now"), kept = new Set();
    for (let i = start + 1; start >= 0 && i < o.before.length && o.before[i][0] !== "#"; i++) kept.add(o.before[i]);
    const weight = (/** @type {Row} */ r) => load(r, o.cpus, o.ram) * (kept.has(r.key) ? 1.5 : 1);
    const top = o.held && start >= 0 ? mine.filter(r => kept.has(r.key))
        : mine.filter(r => weight(r) >= 0.02).sort((a, b) => weight(b) - weight(a)).slice(0, NOW);
    const now = mine.length > NOW + 1 ? new Set(top.map(r => r.key)) : new Set();
    const out = now.size ? ["#now", ...mine.filter(r => now.has(r.key)).map(r => r.key)] : [];
    for (const s of SECTIONS) {
        const of = (s.id === "system" ? system : mine).filter(r => r.section === s.id && !now.has(r.key)).map(r => r.key);
        if (of.length) out.push("#" + s.id, ...(s.id === "system" && !o.system ? [] : of));
    }
    return out;
}

/** @param {string} key a heading's */
export function headText(key) {
    if (key === "#now") return "Using the most right now";
    const s = SECTIONS.find(x => "#" + x.id === key);
    return s ? s.text : "";
}

/**
 * The edits that turn the list `from` into `to`, in order, for a ListModel.
 * @param {string[]} from @param {string[]} to
 * @returns {{ op: "remove" | "move" | "insert", at: number, from: number, key: string }[]}
 */
export function diff(from, to) {
    /** @type {{ op: "remove" | "move" | "insert", at: number, from: number, key: string }[]} */
    const ops = [];
    const work = from.slice(), want = new Set(to);
    for (let i = work.length - 1; i >= 0; i--)
        if (!want.has(work[i])) { ops.push({ op: "remove", at: i, from: i, key: work[i] }); work.splice(i, 1); }
    for (let i = 0; i < to.length; i++) {
        if (work[i] === to[i]) continue;
        const j = work.indexOf(to[i], i);
        ops.push(j >= 0 ? { op: "move", at: i, from: j, key: to[i] } : { op: "insert", at: i, from: i, key: to[i] });
        if (j >= 0) work.splice(j, 1);
        work.splice(i, 0, to[i]);
    }
    return ops;
}

/** @param {number} cpu percent of one processor, -1 before there are two readings @param {number} cpus */
export function cpuText(cpu, cpus) { return cpu < 0 ? "–" : Math.round(Math.min(100, cpu / Math.max(1, cpus))) + "%"; }
/** @param {number} bytes */
export function memText(bytes) { return bytes < 0 ? "–" : sizeText(bytes); }
/** @param {number} cpu @param {number} cpus @returns {"" | "orange" | "red"} */
export function tone(cpu, cpus) {
    const share = cpu / (100 * Math.max(1, cpus));
    return share > 0.9 ? "red" : share > 0.7 ? "orange" : "";
}

/** @param {number} s seconds */
export function ageText(s) {
    if (s < 60) return "just now";
    const m = Math.floor(s / 60), h = Math.floor(m / 60);
    return m < 60 ? m + " min" : h < 48 ? h + " h" : Math.floor(h / 24) + " days";
}

/** @param {number} n @param {string} one @param {string} many */
export function count(n, one, many) { return n + " " + (n === 1 ? one : many); }

/** @param {Row} r the quiet line under its name @param {string} mode */
export function sub(r, mode) {
    const parts = [];
    if (r.section === "system") return r.about || lockText(r);
    if (r.section === "container") parts.push(r.id);
    else if (r.section === "server") {
        parts.push([r.copy, r.inside].filter(Boolean).join(" · "));
        if (!r.project && r.about) parts.push(r.about);
        if (r.from && r.from !== r.label) parts.push("from " + r.from);
    } else if (r.section === "service") parts.push(r.about || "Runs in the background");
    else {
        parts.push(r.agents ? count(r.agents, "agent", "agents") : count(r.procs, "process", "processes"));
        if (r.holds) parts.push("started " + count(r.holds, "server", "servers"));
    }
    if (aged(r, mode)) parts.push(ageText(r.age));
    return parts.filter(Boolean).join(" · ");
}

/** Its own mark among the ones kuwai carries, or "". @param {string} label */
export function logo(label) {
    const name = label.toLowerCase().replace(/[^a-z0-9]/g, "");
    const kept = /** @type {Record<string, string>} */ ({ bun: "brands/bun.svg", cloudflared: "brands/cloudflare.svg", nextjs: "brands/nextdotjs.svg",
        nvim: "brands/neovim.svg", kuwai: "brand/kuwai-mark-on-dark.svg" });
    return kept[name] || (iconOf(label) ? "brands/" + iconOf(label) + ".svg" : "");
}

/** A drawing for what has no face of its own; an app gets its letter. @param {Row} r */
export function sign(r) {
    if (r.kind === "port" || r.section === "server") return "globe-simple";
    if (r.section === "container") return "package";
    return r.section === "service" || r.section === "system" ? "gear-six" : "";
}

/** @param {Port} p */
export function reachText(p) { return p.reach === "here" ? "This computer" : p.reach === "all" ? "Whole network" : "On " + p.host; }

/** The port a person means: the widest-open one first among those chosen by hand, else the lowest.
 * @param {Port[]} ports */
export function mainPort(ports) { return ports.find(p => p.port < 32768) || ports[0] || null; }

/** Ports to list in full, and how many more the app picked at random. @param {Port[]} ports */
export function portsShown(ports) {
    const own = ports.filter(p => p.port < 32768 || p.reach !== "here"), rest = ports.filter(p => own.indexOf(p) < 0);
    const shown = own.concat(own.length ? [] : rest.slice(0, 3)).slice(0, 8);
    return { shown, more: ports.length - shown.length };
}

/** @param {Port} p what a browser or another program is given */
export function address(p) {
    const h = p.host.toLowerCase();
    const host = p.reach === "one" || /^127\.(?!0\.0\.1$)\d+\.\d+\.\d+$/.test(h) ? h : "localhost";
    return (host.indexOf(":") >= 0 ? "[" + host + "]" : host) + ":" + p.port;
}

/** @param {Row} r why it can't be stopped from here, in a few words */
export function lockText(r) {
    if (r.why === "root") return "Belongs to the administrator";
    if (r.why === "user") return "Belongs to another account";
    if (r.why === "hidden") return "Nothing says what opened it";
    return "Your session needs it";
}

/** @param {Row} r */
export function lockReason(r) {
    if (r.why === "root") return "It belongs to the administrator, so it can't be stopped from here.";
    if (r.why === "user") return "It belongs to another account on this computer, so it can't be stopped from here.";
    if (r.why === "hidden") return "This computer doesn't say which program opened it.";
    return "The desktop, your sound or your keys depend on it, so it can't be stopped from here.";
}

/** Whether a row's own line says how long it has run. @param {Row} r @param {string} mode */
function aged(r, mode) { return mode === "ports" || r.section === "server" || r.section === "container"; }

/** The facts a closed row leaves out. @param {Row} r @param {string} mode @returns {string[]} */
export function facts(r, mode) {
    const out = [];
    if (r.section === "service" && r.restarts) out.push("Starts again by itself if it ends");
    if (r.age && !aged(r, mode)) out.push(r.age < 60 ? "Started just now" : "Running for " + ageText(r.age));
    if (r.mem >= 0 && r.swap >= 1e6) out.push(sizeText(r.mem) + " in memory, " + sizeText(r.swap) + " swapped out");
    return out;
}

/** What a person is asked before a row, or one process in it, is stopped. @param {Row} r @param {string} process
 * @returns {{ title: string, message: string, confirm: string }} */
export function question(r, process) {
    const kid = process === r.pid + ":" + r.start ? undefined : r.children.find(c => c.pid + ":" + c.start === process);
    if (kid) return { title: "Stop " + kid.comm + "?", message: "It's a part of " + title(r) + ", which may stop working. Anything unsaved in it is lost.", confirm: "Stop" };
    const say = [];
    if (r.why === "current") say.push("You were just working in it.");
    if (r.agents) say.push(r.agents === 1 ? "An agent is working in it and stops too." : r.agents + " agents are working in it and stop too.");
    if (r.holds) say.push(r.holds === 1 ? "So does a server started in it." : r.holds + " servers started in it stop too.");
    if (r.section === "service") say.push("It stays off until you start it or sign in again.");
    else if (r.why === "terminal" || (r.windows > 0 && !r.agents)) say.push("Whatever runs in it ends, and anything unsaved is lost.");
    else say.push("Anything unsaved in it is lost.");
    return { title: "Stop " + title(r) + "?", message: say.join(" "), confirm: "Stop" };
}

/** @param {string} key @param {string} name @param {string} process @param {boolean} forced @param {number} now @returns {Job} */
export function job(key, name, process, forced, now) {
    return { phase: forced ? "forcing" : "stopping", key, name, process, forced, left: 0, why: "", by: "", byKey: "", kept: 0, since: now, until: 0 };
}

export const SHOWN = Object.freeze({ gone: 6000, back: 20000, refused: 12000 });

/** The story one step further. @param {Job} j @param {any} step @param {number} now @returns {Job} */
export function advance(j, step, now) {
    const n = Object.assign({}, j);
    switch (step && step.s) {
    case "waiting": n.left = num(step.left); break;
    case "stuck": n.phase = "stuck"; n.left = num(step.left); n.forced = !!step.forced; break;
    case "left": n.phase = "stuck"; break;
    case "forcing": n.phase = "forcing"; n.forced = true; break;
    case "gone": n.phase = "gone"; n.why = step.already ? "already" : ""; n.kept = num(step.kept); n.forced = !!step.forced; n.until = now + SHOWN.gone; break;
    case "back": n.phase = "back"; n.by = text(step.by); n.byKey = text(step.byKey); n.key = text(step.key) || n.key; n.until = now + SHOWN.back; break;
    case "refused": n.phase = "refused"; n.why = text(step.why); n.until = now + SHOWN.refused; break;
    case "broken": if (["stopping", "forcing"].indexOf(n.phase) >= 0) { n.phase = "refused"; n.why = "broken"; n.until = now + SHOWN.refused; } break;
    default:
    }
    return n;
}

/** @param {Job} j what the row says while and after it is stopped */
export function jobText(j) {
    switch (j.phase) {
    case "stopping": return j.left > 1 ? "Stopping… " + j.left + " parts left" : "Stopping…";
    case "forcing": return "Forcing it to stop…";
    case "stuck": return j.forced ? "Still there, even by force. Restarting the computer clears it" : "Asked, but it hasn't stopped";
    case "gone": return j.why === "already" ? "It had already stopped" : j.kept ? "Stopped, except a part you don't own" : j.forced ? "Stopped by force" : "Stopped";
    case "back": return j.by === "service" ? "It came back: it's set to start again" : j.by ? "It came back: " + j.by + " starts it again" : "It came back: something starts it again";
    case "refused": return j.why === "root" || j.why === "user" ? "Not stopped: it isn't yours" : j.why === "session" ? "Not stopped: your session needs it"
        : j.why === "ask" ? "Not stopped: it needs your yes" : "Couldn't stop it";
    default: return "";
    }
}

/** @param {Job | null | undefined} j */
export function jobWarns(j) { return !!j && ["stuck", "back", "refused"].indexOf(j.phase) >= 0; }
/** @param {Job | null | undefined} j */
export function jobBusy(j) { return !!j && ["stopping", "forcing"].indexOf(j.phase) >= 0; }

/** The one thing to do next about a row: stop it, force it, stop what restarts it, or nothing. Stopping is always held or
 * confirmed: `hold` where no question follows. @param {Row | undefined} r @param {Job | null | undefined} j
 * @param {Row | null | undefined} [keeper] what starts it again @returns {{ act: string, hold: boolean, text: string, said: string }} */
export function next(r, j, keeper) {
    const none = { act: "", hold: false, text: "", said: "" };
    const stop = (/** @type {Row} */ of) => of.guard === "ask" ? "Stop" : "Hold to stop";
    if (j && !j.process) {
        if (j.phase === "stuck") return j.forced ? none : { act: "force", hold: true, text: "Hold to force", said: "Hold to force " + j.name + " to stop" };
        if (j.phase === "back" && keeper && keeper.guard !== "no") {
            const text = stop(keeper) + " " + j.by;
            return { act: "keeper", hold: keeper.guard !== "ask", text, said: text + ", which starts " + j.name + " again" };
        }
        if (jobBusy(j) || j.phase === "gone") return none;
    }
    return !r || r.guard === "no" ? none : { act: "stop", hold: r.guard !== "ask", text: stop(r), said: stop(r) + " " + title(r) };
}

/** @param {{ failed: boolean, ready: boolean, total: number }} s @returns {"error" | "loading" | "empty" | "list"} */
export function face(s) { return s.failed ? "error" : !s.ready ? "loading" : s.total === 0 ? "empty" : "list"; }

/** Whether the numbers stopped coming. A cold start gets two polls. @param {{ ready: boolean, lastAt: number, waitFrom: number, now: number, poll: number }} s */
export function overdue(s) { return s.now - Math.max(s.lastAt, s.waitFrom) > (s.ready && s.lastAt > s.waitFrom ? 2 : 3) * s.poll; }

/** @param {string} bin @param {string} key @param {{ process?: string, confirmed?: boolean, force?: boolean }} o @returns {string[]} */
export function stopCommand(bin, key, o) {
    return ["setpriv", "--pdeathsig", "TERM", "--", bin + "/kuwai-procs", "--stop", key].concat(o.process ? ["--process", o.process] : [], o.confirmed ? ["--confirmed"] : [], o.force ? ["--force"] : []);
}
