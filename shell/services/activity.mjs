// @ts-check
import { bytes as sizeText } from "./sizes.mjs";

export const BEAT = 5;

/** @type {string[]} a unit systemd keeps (stopped as a unit), a program the session started (stopped by its main
 * process), or the session itself (never stopped) */
export const KINDS = ["unit", "tree", "session"];

/** @type {number} swapped bytes worth a word under a row */
export const SWAP_NOTE = 100e6;

/** @type {string[]} what the list can be sorted by, in the order S steps through them */
export const SORTS = ["cpu", "mem", "name"];

/** @type {number} processes an app lists when it is opened */
export const CHILDREN = 6;

const REVERSE_DNS = /^(?:org|com|io|net|dev|app|me|de|uk|fr|nl|se|ch|eu|info)\.[a-z0-9_-]+(?:\.[A-Za-z0-9_-]+)+$/i;
const GENERIC_TAIL = /^(?:desktop|app|client|studio|devel)$/i;

/** @param {string} raw */
export function humanName(raw) {
    const s = String(raw || "");
    if (!REVERSE_DNS.test(s)) return s;
    const parts = s.split(".");
    let pick = parts[parts.length - 1] || s;
    if (GENERIC_TAIL.test(pick) && parts.length >= 3) pick = parts[parts.length - 2];
    const spaced = pick.replace(/([a-z0-9])([A-Z])/g, "$1 $2").replace(/[_-]+/g, " ").trim();
    if (!spaced) return s;
    return spaced.charAt(0).toUpperCase() + spaced.slice(1);
}

/**
 * An app's own processes as the stream lists them, cleaned: busiest first, at most CHILDREN, none without a number.
 * @param {unknown} raw
 * @returns {{pid: number, start: number, comm: string, cpu: number, mem: number, protected: boolean}[]}
 */
export function parseChildren(raw) {
    if (!Array.isArray(raw)) return [];
    const out = [];
    for (const c of raw) {
        if (!c || typeof c !== "object") continue;
        const pid = Math.trunc(Number(c.pid) || 0);
        if (pid <= 0) continue;
        out.push({
            pid,
            start: Math.max(0, Math.trunc(Number(c.start) || 0)),
            comm: String(c.comm || pid),
            cpu: Math.max(0, Number(c.cpu) || 0),
            mem: c.mem === null || c.mem === undefined ? -1 : Math.max(0, Number(c.mem) || 0),
            protected: !!c.protected
        });
    }
    return out.slice(0, CHILDREN);
}

/**
 * @param {string} line one line of what bin/kuwai-activity streams
 * @returns {{cpus: number, units: any[]} | null}
 */
export function parseFrame(line) {
    let v;
    try { v = JSON.parse(line); } catch (e) { return null; }
    if (!v || typeof v !== "object" || !Array.isArray(v.units)) return null;
    const units = [];
    for (const u of v.units) {
        if (!u || typeof u !== "object") continue;
        const unit = typeof u.unit === "string" ? u.unit : "";
        const key = typeof u.key === "string" && u.key !== "" ? u.key : unit;
        if (key === "") continue;
        const kind = KINDS.indexOf(u.kind) >= 0 ? u.kind : "unit";
        if (kind === "unit" && unit === "") continue;
        units.push({
            key,
            kind,
            unit,
            id: String(u.id || ""),
            launcher: String(u.launcher || ""),
            label: humanName(String(u.label || u.main || u.id || unit || key)),
            main: String(u.main || ""),
            pid: Number(u.pid) || 0,
            start: Number(u.start) || 0,
            procs: Math.max(1, Number(u.procs) || 1),
            cpu: Math.max(0, Number(u.cpu) || 0),
            mem: u.mem === null || u.mem === undefined ? -1 : Math.max(0, Number(u.mem) || 0),
            swap: Math.max(0, Number(u.swap) || 0),
            agents: Math.max(0, Math.trunc(Number(u.agents) || 0)),
            protected: !!u.protected || kind === "session",
            children: parseChildren(u.children)
        });
    }
    return { cpus: Math.max(1, Number(v.cpus) || 1), units };
}

/**
 * Busiest first by the whole percent that is shown, then the larger memory, then by name.
 * @param {{cpu: number, mem: number, label: string, key: string}} a
 * @param {{cpu: number, mem: number, label: string, key: string}} b
 */
export function rank(a, b) {
    return order(a, b, "cpu", "desc");
}

/**
 * Two rows in the order the list is sorted: the picked column in the picked direction, then the other column
 * (larger first), then by name and key, so equal rows keep one order.
 * @param {{cpu: number, mem: number, label: string, key: string}} a
 * @param {{cpu: number, mem: number, label: string, key: string}} b
 * @param {string} by "cpu", "mem" or "name"
 * @param {string} dir "desc" or "asc"
 */
export function order(a, b, by, dir) {
    const flip = dir === "asc" ? -1 : 1;
    const ca = Math.round(a.cpu), cb = Math.round(b.cpu);
    const la = a.label.toLowerCase(), lb = b.label.toLowerCase();
    const byName = la !== lb ? (la < lb ? -1 : 1) : 0;
    if (by === "name") {
        if (byName) return -flip * byName;
    } else if (by === "mem") {
        if (a.mem !== b.mem) return flip * (b.mem - a.mem);
        if (ca !== cb) return cb - ca;
    } else {
        if (ca !== cb) return flip * (cb - ca);
        if (a.mem !== b.mem) return b.mem - a.mem;
    }
    if (byName) return byName;
    return a.key < b.key ? -1 : a.key > b.key ? 1 : 0;
}

/**
 * The direction a column starts in: numbers largest first, names from A.
 * @param {string} by
 * @returns {"asc" | "desc"}
 */
export function naturalDir(by) {
    return by === "name" ? "asc" : "desc";
}

/**
 * A column header picked: the same column turns around, another starts in its own direction.
 * @param {{by: string, dir: string}} sort
 * @param {string} picked
 * @returns {{by: string, dir: "asc" | "desc"}}
 */
export function pickSort(sort, picked) {
    const by = SORTS.indexOf(picked) >= 0 ? picked : "cpu";
    if (sort.by === by) return { by, dir: sort.dir === "asc" ? "desc" : "asc" };
    return { by, dir: naturalDir(by) };
}

/**
 * S: the next column, in its own direction.
 * @param {{by: string, dir: string}} sort
 * @returns {{by: string, dir: "asc" | "desc"}}
 */
export function cycleSort(sort) {
    const at = SORTS.indexOf(sort.by);
    const by = SORTS[(at + 1) % SORTS.length];
    return { by, dir: naturalDir(by) };
}

/**
 * How the list is sorted, for a screen reader and the header's tip.
 * @param {{by: string, dir: string}} sort
 */
export function sortWords(sort) {
    const asc = sort.dir === "asc";
    if (sort.by === "name") return "Sorted by name, " + (asc ? "A to Z" : "Z to A");
    return "Sorted by " + (sort.by === "mem" ? "memory" : "CPU") + ", " + (asc ? "lowest first" : "highest first");
}

/**
 * The list in a new order at once (a column was picked), every other field kept.
 * @param {{keys: string[], rows: Record<string, any>, seq: number, cpus: number}} snap
 * @param {{by: string, dir: string}} sort
 */
export function resort(snap, sort) {
    const keys = snap.keys.slice().sort((a, b) => order(snap.rows[a], snap.rows[b], sort.by, sort.dir));
    return { keys, rows: snap.rows, seq: snap.seq, cpus: snap.cpus };
}

/** @returns {{keys: string[], rows: Record<string, any>, seq: number, cpus: number}} */
export function empty() {
    return { keys: [], rows: {}, seq: 0, cpus: 1 };
}

/**
 * The next list from a frame. Rows are re-sorted on the slow beat (every BEAT frames, the
 * beat memory is read on) and when the list was empty; in between they keep their places,
 * newcomers at the end, so a row does not run from under the pointer. `freeze` (a row is
 * hovered or armed) holds the places on the beat too. `sort` picks the order (busiest first without one).
 * @param {{keys: string[], rows: Record<string, any>, seq: number}} prev
 * @param {{cpus: number, units: any[]}} frame
 * @param {{freeze?: boolean, sort?: {by: string, dir: string}}} [opts]
 */
export function step(prev, frame, opts) {
    const freeze = !!(opts && opts.freeze);
    const sort = (opts && opts.sort) || { by: "cpu", dir: "desc" };
    /** @type {Record<string, any>} */
    const rows = {};
    for (const u of frame.units) rows[u.key] = u;
    const incoming = Object.keys(rows);
    const byRank = (/** @type {string} */ a, /** @type {string} */ b) => order(rows[a], rows[b], sort.by, sort.dir);
    const resort = prev.keys.length === 0 || (prev.seq % BEAT === 0 && !freeze);
    let keys;
    if (resort) keys = incoming.sort(byRank);
    else {
        const kept = prev.keys.filter(k => rows[k]);
        const fresh = incoming.filter(k => !prev.rows[k]).sort(byRank);
        keys = kept.concat(fresh);
    }
    return { keys, rows, seq: prev.seq + 1, cpus: frame.cpus };
}

/**
 * The edits that turn the list `from` into `to`, in order, for a ListModel.
 * @param {string[]} from
 * @param {string[]} to
 * @returns {{op: "remove" | "move" | "insert", at?: number, from?: number, to?: number, key?: string}[]}
 */
export function diff(from, to) {
    /** @type {{op: "remove" | "move" | "insert", at?: number, from?: number, to?: number, key?: string}[]} */
    const ops = [];
    const work = from.slice();
    const want = new Set(to);
    for (let i = work.length - 1; i >= 0; i--) {
        if (!want.has(work[i])) { ops.push({ op: "remove", at: i }); work.splice(i, 1); }
    }
    for (let i = 0; i < to.length; i++) {
        if (work[i] === to[i]) continue;
        const j = work.indexOf(to[i], i);
        if (j >= 0) {
            ops.push({ op: "move", from: j, to: i });
            work.splice(i, 0, work.splice(j, 1)[0]);
        } else {
            ops.push({ op: "insert", at: i, key: to[i] });
            work.splice(i, 0, to[i]);
        }
    }
    return ops;
}

/** @param {number} cpu percent of one logical CPU */
export function cpuText(cpu, cpus = 1) {
    const share = cpus > 1 ? Math.min(100, cpu / cpus) : cpu;
    return Math.round(share) + "%";
}

/** @param {number} bytes -1 when it could not be read */
export function memText(bytes) {
    if (bytes < 0) return "";
    return sizeText(bytes);
}

/**
 * How hard it works the machine: the share of every thread it takes (the cores' own bars turn
 * orange past 70 % and red past 90 %).
 * @param {number} cpu percent of one logical CPU
 * @param {number} cpus logical CPUs
 * @returns {"" | "orange" | "red"}
 */
export function cpuTone(cpu, cpus) {
    const share = cpu / (100 * Math.max(1, cpus));
    return share > 0.9 ? "red" : share > 0.7 ? "orange" : "";
}

/**
 * The line under a row: its coding agents when it runs any, else its processes. Short enough for large text.
 * @param {{procs: number, agents?: number}} r
 */
export function detail(r) {
    const agents = r.agents || 0;
    if (agents > 0) return agents === 1 ? "1 agent" : agents + " agents";
    return r.procs === 1 ? "1 process" : r.procs + " processes";
}

/**
 * What a row has in swap, for the tip on its memory, or "" when it is not worth saying.
 * @param {number} swap bytes
 */
export function swapText(swap) {
    return swap >= SWAP_NOTE ? sizeText(swap) + " more in swap" : "";
}

/**
 * The command that stops a row, or [] when it is not offered: a unit by its name, a program by its main process
 * and the start time that pins it (a reused number is refused).
 * @param {string} bin
 * @param {{kind: string, unit: string, pid: number, start: number, protected: boolean}} r
 * @param {boolean} force
 * @returns {string[]}
 */
export function endCommand(bin, r, force) {
    if (!r || r.protected) return [];
    const more = force ? ["--force"] : [];
    if (r.kind === "unit" && r.unit) return [bin + "/kuwai-procs", "--end-unit", r.unit].concat(more);
    if (r.kind === "tree" && r.pid > 0) return [bin + "/kuwai-procs", "--end", String(r.pid), "--start", String(r.start)].concat(more);
    return [];
}

/** @param {boolean} locked @param {{pid: number, start: number, protected: boolean}} child @param {string} note */
export function canStopChild(locked, child, note) {
    return !locked && !child.protected && child.pid > 1 && child.start > 0 && (!note || noteWarns(note));
}

/**
 * @param {string} bin
 * @param {{protected: boolean} | null | undefined} row
 * @param {{pid: number, start: number, protected: boolean} | null | undefined} child
 * @returns {string[]}
 */
export function endChildCommand(bin, row, child) {
    if (!row || !child || !canStopChild(row.protected, child, "")) return [];
    return [bin + "/kuwai-procs", "--end", String(Math.trunc(child.pid)), "--start", String(Math.trunc(child.start))];
}

/**
 * One process of an app as its line reads: its name and number, its CPU (a share of the machine) and memory.
 * @param {{pid: number, comm: string, cpu: number, mem: number}} c
 * @param {number} cpus
 */
export function childLine(c, cpus) {
    return { title: c.comm + " · " + c.pid, cpu: cpuText(c.cpu, cpus), mem: c.mem >= 0 ? memText(c.mem) : "–" };
}

/** @returns {{key: string, action: string}} */
export function nothingArmed() { return { key: "", action: "" }; }

/**
 * A press on Stop or Force quit. Stop acts at once; Force quit takes two presses on the same
 * row (the first arms it, the next fires), and pressing another row arms that one instead.
 * @param {{key: string, action: string}} armed
 * @param {string} key
 * @param {"stop" | "force"} action
 * @returns {{armed: {key: string, action: string}, fire: boolean}}
 */
export function press(armed, key, action) {
    if (action === "stop") return { armed: nothingArmed(), fire: true };
    if (armed.key === key && armed.action === "force") return { armed: nothingArmed(), fire: true };
    return { armed: { key, action: "force" }, fire: false };
}

/**
 * What is armed once the list changed: a row that left takes its arming with it.
 * @param {{key: string, action: string}} armed
 * @param {string[]} keys
 */
export function keepArmed(armed, keys) {
    return keys.indexOf(armed.key) >= 0 ? armed : nothingArmed();
}

/**
 * Which of the tab's four faces to show.
 * @param {{failed: boolean, ready: boolean, count: number}} s
 * @returns {"error" | "loading" | "empty" | "list"}
 */
export function viewState(s) {
    if (s.failed) return "error";
    if (!s.ready) return "loading";
    return s.count === 0 ? "empty" : "list";
}

/**
 * A note under a row after Stop or Force quit answered.
 * @param {{ok?: boolean, gone?: boolean, why?: string}} r
 * @param {string} name
 */
export function outcome(r, name) {
    if (r && r.ok && r.gone === false) return "Still running";
    if (r && r.ok) return "";
    return "Couldn't stop " + name + (r && r.why ? ": " + r.why : "");
}

/** @param {string} note a row's note after an answer */
export function noteWarns(note) {
    return note.indexOf("Still") === 0 || note.indexOf("Couldn't") === 0;
}

/**
 * The heat of a row in a word, so it isn't carried by colour alone.
 * @param {string} tone "red", "orange" or ""
 */
export function heatWord(tone) {
    return tone === "red" ? "Hot" : tone === "orange" ? "Warm" : "Cool";
}

/**
 * Whether the stream has gone quiet for too long. A fresh start (or a reopen still waiting for its
 * first new frame) gets two polls, since a cold Python start under load can take more than one.
 * @param {{ ready: boolean, refreshing: boolean, lastAt: number, waitFrom: number, now: number, poll: number }} s
 */
export function overdue(s) {
    const waiting = !s.ready || s.refreshing;
    const since = waiting ? s.waitFrom : s.lastAt;
    return s.now - since > (waiting ? 2 * s.poll : s.poll);
}
