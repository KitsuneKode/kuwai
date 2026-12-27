// @ts-check
import { bytes } from "./sizes.mjs";

export const SOON_DAYS = 21;
export const LOUD_PCT = 92;
export const CRIT_PCT = 97;
export const FULL_FREE = 1e9;
export const CALM_GAP = 5;
export const SHOWN = 3;
export const GLYPH = "\u{f02ca}";
const TEMPORARY = "/tmp";
export const STEP = { soon: 1, over: 2, loud: 3, critical: 4, full: 5 };

/** @typedef {{ mount: string, name: string, total: number, used: number, free: number, pct: number, limit: number | null, perWeek: number, days: number | null, state: string }} Disk */

/** @param {unknown} n */
function count(n) {
    const v = Number(n);
    return isFinite(v) && v > 0 ? v : 0;
}

/** @param {unknown} n */
function maybe(n) {
    if (n === null || n === undefined || n === "") return null;
    const v = Number(n);
    return isFinite(v) && v >= 0 ? Math.round(v) : null;
}

/**
 * @param {number} pct
 * @param {number | null} limit
 * @param {number | null} days
 */
export function stateOf(pct, limit, days) {
    if (pct >= CRIT_PCT) return "critical";
    if (limit === null) return "unknown";
    if (pct >= limit) return "over";
    if (days !== null && days < SOON_DAYS) return "soon";
    return "ok";
}

/**
 * @param {unknown} list
 * @returns {Disk[]}
 */
export function rows(list) {
    const src = Array.isArray(list) ? list : [];
    const out = [];
    for (const d of src) {
        if (!d || typeof d.mount !== "string" || d.mount === "" || !count(d.total)) continue;
        const pct = Math.min(100, maybe(d.pct) ?? 0);
        const limit = maybe(d.limit);
        const days = maybe(d.days);
        out.push({
            mount: d.mount,
            name: typeof d.name === "string" && d.name !== "" ? d.name : d.mount,
            total: count(d.total),
            used: count(d.used),
            free: count(d.free),
            pct,
            limit,
            perWeek: count(d.perWeek),
            days,
            state: stateOf(pct, limit, days),
        });
    }
    return out;
}

/**
 * No room left to work in: a big disk rounds to 99 % with nothing free for your files.
 * @param {number} pct
 * @param {number} free
 */
export function isFull(pct, free) {
    return pct >= 100 || (pct >= CRIT_PCT && free > 0 && free < FULL_FREE);
}

/** @param {string} m */
function mountKey(m) {
    return m.length > 1 ? m.replace(/\/+$/, "") : m;
}

/**
 * @param {unknown} list
 * @param {unknown} live
 */
export function withLive(list, live) {
    const src = Array.isArray(list) ? list : [];
    const by = new Map();
    for (const l of Array.isArray(live) ? live : []) {
        if (l && typeof l.mount === "string" && l.mount !== "" && count(l.total)) by.set(mountKey(l.mount), l);
    }
    return src.map(d => {
        const l = d && typeof d.mount === "string" && by.get(mountKey(d.mount));
        if (!l) return d;
        const total = count(l.total);
        const used = count(l.used);
        const free = count(l.free);
        const fallbackPct = used + free > 0 ? Math.round((used * 100) / (used + free)) : (maybe(d.pct) ?? 0);
        const pct = Math.min(100, maybe(l.use) ?? fallbackPct);
        const limit = maybe(d.limit);
        const perWeek = count(d.perWeek);
        const days = limit !== null && perWeek > 0 && total > 0
            ? (pct >= limit ? 0 : Math.round((((limit - pct) / 100) * total) / (perWeek / 7)))
            : d.days;
        return Object.assign({}, d, { total, used, free, pct, days, state: stateOf(pct, limit, days) });
    });
}

/** @param {string} mount */
function boot(mount) {
    return /^\/(boot|efi)(\/|$)/.test(mount);
}

/** @param {Disk} d */
function urgency(d) {
    return d.pct >= LOUD_PCT ? 5 : ({ critical: 5, over: 4, soon: 3, ok: 1, unknown: 0 })[d.state] || 0;
}

/**
 * @param {unknown} list
 * @param {number} [n]
 */
export function shown(list, n = SHOWN) {
    const all = rows(list).filter(d => !boot(d.mount));
    if (all.length <= n) return all;
    const keep = new Set(all.map((d, i) => ({ d, i }))
        .sort((a, b) => Number(b.d.mount === "/") - Number(a.d.mount === "/") || urgency(b.d) - urgency(a.d) || a.i - b.i)
        .slice(0, n).map(x => x.d));
    return all.filter(d => keep.has(d));
}

/** @param {Disk} d */
export function level(d) {
    if (d.state === "critical") return "crit";
    if (d.state === "over" || d.state === "soon" || d.pct >= LOUD_PCT) return "warn";
    return "";
}

/** @param {Disk} d */
export function stepOf(d) {
    if (isFull(d.pct, d.free)) return STEP.full;
    if (d.state === "critical") return STEP.critical;
    if (d.pct >= LOUD_PCT) return STEP.loud;
    if (d.state === "over") return STEP.over;
    if (d.state === "soon" && d.days !== null) return STEP.soon;
    return 0;
}

/** @param {Disk[]} list */
export function worst(list) {
    let at = 0;
    for (let i = 1; i < list.length; i++) if (stepOf(list[i]) > stepOf(list[at])) at = i;
    return at;
}

/** @param {number} n */
function inDays(n) {
    return n <= 1 ? "a day" : n + " days";
}

/** @param {Disk} d */
export function pace(d) {
    if (d.limit === null) return "";
    if (d.state === "over") return "Over its " + d.limit + "% limit";
    if (d.days !== null) return "At its " + d.limit + "% limit in " + inDays(d.days);
    return "Steady · limit " + d.limit + "%";
}

/** @param {Disk} d */
export function brief(d) {
    if (isFull(d.pct, d.free)) return "Full";
    if (d.pct >= LOUD_PCT) return "Almost full";
    if (d.state === "over") return "Over its " + d.limit + "% limit";
    if (d.state === "soon" && d.days !== null) return "Limit in " + inDays(d.days);
    return "";
}

/** @param {Disk} d */
export function used(d) {
    return d.pct + "% of " + bytes(d.total) + " used";
}

/** @param {Disk} d */
export function growth(d) {
    return d.perWeek > 0 ? "+" + bytes(d.perWeek) + " a week" : "";
}

/** @param {Disk} d */
export function line(d) {
    return [pace(d), growth(d), bytes(d.free) + " free"].filter(s => s !== "").join(" · ");
}

/** @param {unknown} list */
export function needsLook(list) {
    return rows(list).some(d => level(d) !== "");
}

/**
 * @param {string} mount
 * @param {Map<string, string>} named
 */
function nameOf(mount, named) {
    const known = named.get(mount);
    if (known) return known;
    if (mount === "/") return "System";
    const base = mount.replace(/\/+$/, "").split("/").pop() || mount;
    return base.charAt(0).toUpperCase() + base.slice(1);
}

/**
 * @param {{ mount: string, use: number, free: number }[] | null | undefined} live
 * @param {unknown} list
 */
export function loud(live, list) {
    const named = new Map(rows(list).map(d => [d.mount, d.name]));
    const out = [];
    for (const d of live || []) {
        if (!d || typeof d.mount !== "string" || !(d.use >= LOUD_PCT)) continue;
        const crit = d.use >= CRIT_PCT;
        const name = nameOf(d.mount, named);
        const full = isFull(d.use, d.free);
        out.push({ id: "disk:" + d.mount, level: crit ? "crit" : "warn", glyph: GLYPH, panel: "caches", action: "Free space",
                   disk: d.mount, name, brief: full ? "Full" : "Almost full", step: full ? STEP.full : crit ? STEP.critical : STEP.loud,
                   title: full ? name + " disk is full" : name + " disk at " + d.use + "%",
                   detail: full ? "Saves may fail · " + bytes(d.free) + " free" : "Almost full · " + bytes(d.free) + " free", use: d.use });
    }
    return out.sort((a, b) => b.use - a.use);
}

/**
 * @param {unknown} list
 * @param {{ mount: string, use: number }[] | null | undefined} loud
 */
export function notices(list, loud) {
    const shouting = new Set((loud || []).filter(d => d && d.use >= LOUD_PCT).map(d => d.mount));
    const out = [];
    for (const d of rows(list)) {
        if (shouting.has(d.mount)) continue;
        const words = brief(d);
        const base = { id: "disk-trend:" + d.mount, glyph: GLYPH, panel: "caches", action: "Free space", disk: d.mount,
                       name: d.name, brief: words, title: d.name + " disk at " + d.pct + "%" };
        if (d.mount === TEMPORARY) {
            if (d.pct < (d.limit ?? LOUD_PCT)) continue;
            const free = d.name === "Temporary file count" ? d.free + " files" : bytes(d.free);
            out.push(Object.assign({}, base, { title: d.name + " at " + d.pct + "%", action: "Review",
                level: d.pct >= CRIT_PCT ? "crit" : "warn", step: d.pct >= 100 ? STEP.full : d.pct >= CRIT_PCT ? STEP.critical : STEP.loud,
                detail: d.free ? free + " left" : "New files may fail" }));
        } else if (d.state === "critical") {
            out.push(Object.assign({}, base, { level: "crit", step: STEP.critical, detail: words + " · " + bytes(d.free) + " free" }));
        } else if (d.state === "over") {
            out.push(Object.assign({}, base, { level: "warn", step: STEP.over, detail: words + " · " + bytes(d.free) + " free" }));
        } else if (d.state === "soon" && d.days !== null) {
            out.push(Object.assign({}, base, { level: "warn", step: STEP.soon,
                       detail: [words, growth(d)].filter(s => s !== "").join(" · ") }));
        }
    }
    return out.map((a, i) => ({ a, i })).sort((x, y) => y.a.step - x.a.step || x.i - y.i).map(x => x.a);
}

/** @param {Disk} d */
export function calm(d) {
    return (d.state === "ok" || d.state === "unknown") && d.pct <= (d.limit ?? LOUD_PCT) - CALM_GAP;
}

/** @typedef {{ disk: string, step: number, title: string, detail: string, [k: string]: unknown }} DiskAlert */

/**
 * @param {DiskAlert[] | null | undefined} alerts
 * @param {unknown} list
 * @param {unknown} told
 * @returns {{ told: Record<string, number>, say: DiskAlert[] }}
 */
export function tell(alerts, list, told) {
    const prev = /** @type {Record<string, unknown>} */ (told && typeof told === "object" && !Array.isArray(told) ? told : {});
    /** @type {Map<string, DiskAlert>} */
    const worst = new Map();
    for (const a of alerts || []) {
        if (!a || typeof a.disk !== "string" || !(a.step > 0)) continue;
        const had = worst.get(a.disk);
        if (!had || a.step > had.step) worst.set(a.disk, a);
    }
    /** @type {Record<string, number>} */
    const next = {};
    const say = [];
    for (const [mount, a] of worst) {
        const was = count(prev[mount]);
        if (a.step > was) say.push(a);
        next[mount] = Math.max(was, a.step);
    }
    const known = new Map(rows(list).map(d => [d.mount, d]));
    for (const mount of Object.keys(prev)) {
        if (mount in next || !count(prev[mount])) continue;
        const d = known.get(mount);
        if (d && calm(d)) continue;
        next[mount] = count(prev[mount]);
    }
    say.sort((a, b) => b.step - a.step);
    return { told: next, say };
}

/**
 * @param {DiskAlert[]} say
 * @param {unknown} list
 */
export function banner(say, list) {
    if (!say.length) return null;
    const first = say[0];
    if (say.length === 1) return first;
    const named = new Map(rows(list).map(d => [d.mount, d.name]));
    const name = typeof first.name === "string" && first.name !== "" ? first.name : nameOf(first.disk, named);
    const said = typeof first.brief === "string" ? first.brief : "";
    const words = said ? said.charAt(0).toLowerCase() + said.slice(1) : first.title;
    return Object.assign({}, first, { title: say.length + " disks need room", detail: name + ": " + words });
}

/**
 * Space the filesystem keeps back (ext4 holds about 5 % for root): neither used nor free to your files, so a bar
 * of the whole disk shows it as its own part, not as room. Zero when it is under 1 % of the disk.
 * @param {{total: number, used: number, free: number}} d bytes
 */
export function reserved(d) {
    const kept = count(d && d.total) - count(d && d.used) - count(d && d.free);
    return kept >= count(d && d.total) * 0.01 ? kept : 0;
}

/** @param {{kind: string}} t */
export function temporary(t) {
    return Object.assign({}, t, { mount: TEMPORARY, limit: 90, name: t.kind.endsWith("files") ? "Temporary file count" : "Temporary space" });
}
/** @param {{disk?: string}} alert */
export function isTemporary(alert) { return alert.disk === TEMPORARY; }
