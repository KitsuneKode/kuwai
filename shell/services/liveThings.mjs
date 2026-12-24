// @ts-check

/**
 * @typedef {{ name: string, icon: string, tier: number, open: string }} Kind
 * @typedef {{ id: string, kind: string, tier?: number, at?: number }} Thing
 * @typedef {{ keys: string[], at: string, ended: boolean }} Row
 */

export const NEEDS = 0;
export const RUNNING = 1;
export const AMBIENT = 2;

/** @type {Readonly<Record<string, Kind>>} */
export const KINDS = Object.freeze({
    auth: { name: "Password needed", icon: "lock-key", tier: NEEDS, open: "Open" },
    ask: { name: "Needs you", icon: "robot", tier: NEEDS, open: "Open" },
    vox: { name: "Dictation", icon: "microphone", tier: RUNNING, open: "Open" },
    rec: { name: "Recording", icon: "record", tier: RUNNING, open: "" },
    meet: { name: "Meeting", icon: "users", tier: RUNNING, open: "Open" },
    share: { name: "Sharing your screen", icon: "screencast", tier: RUNNING, open: "Open" },
    timer: { name: "Timer", icon: "timer", tier: RUNNING, open: "Open" },
    music: { name: "Now Playing", icon: "music-notes", tier: RUNNING, open: "Open" },
    agents: { name: "Agents", icon: "robot", tier: RUNNING, open: "Open" },
    updates: { name: "Updates", icon: "arrow-circle-up", tier: AMBIENT, open: "Open" },
    shazam: { name: "Shazam", icon: "waveform", tier: RUNNING, open: "Open" },
    sys: { name: "System warnings", icon: "warning-circle", tier: AMBIENT, open: "Open" },
    limits: { name: "Usage limits", icon: "gauge", tier: AMBIENT, open: "Open" },
    calc: { name: "Pinned result", icon: "calculator", tier: AMBIENT, open: "Open" },
    shelf: { name: "Kept files", icon: "tray", tier: AMBIENT, open: "Open" },
    custom: { name: "Status", icon: "sparkle", tier: AMBIENT, open: "Open" },
    caffeine: { name: "Caffeine", icon: "coffee", tier: AMBIENT, open: "Open" },
    min: { name: "Minimized windows", icon: "app-window", tier: AMBIENT, open: "Open" }
});

const RANK = Object.keys(KINDS);

/** @param {string} kind @returns {string} */
export function nameOf(kind) { return KINDS[kind] ? KINDS[kind].name : ""; }

/** @param {string} kind @returns {string} */
export function iconOf(kind) { return KINDS[kind] ? KINDS[kind].icon : ""; }

/** @param {Thing} t @returns {number} */
export function tierOf(t) { return t.tier !== undefined ? t.tier : KINDS[t.kind] ? KINDS[t.kind].tier : AMBIENT; }

/** @template {Thing} T @param {ReadonlyArray<T>} things @returns {T[]} */
export function byNeed(things) {
    return things.map((t, i) => ({ t, i })).sort((a, b) =>
        (tierOf(a.t) - tierOf(b.t)) || (RANK.indexOf(a.t.kind) - RANK.indexOf(b.t.kind)) || ((a.t.at || 0) - (b.t.at || 0)) || (a.i - b.i)).map(x => x.t);
}

/** @param {ReadonlyArray<string>} keys @param {ReadonlyArray<string>} now @param {ReadonlyArray<string>} [keep] @returns {string[]} */
export function held(keys, now, keep = []) {
    const kept = keys.filter(k => now.includes(k) || keep.includes(k));
    return kept.concat(now.filter(k => !kept.includes(k)));
}

/** @param {ReadonlyArray<string>} keys @param {ReadonlyArray<string>} now @param {string} at @returns {string} */
export function neighbour(keys, now, at) {
    const i = keys.indexOf(at);
    if (now.includes(at)) return at;
    for (let k = i + 1; k < keys.length; k++) if (now.includes(keys[k])) return keys[k];
    for (let k = i - 1; k >= 0; k--) if (now.includes(keys[k])) return keys[k];
    return now.length ? now[0] : "";
}

/** @param {Row} row @param {ReadonlyArray<string>} now @param {string} [leaving] @param {ReadonlyArray<string>} [ticked] @returns {Row} */
export function sync(row, now, leaving = "", ticked = []) {
    const ended = row.at !== "" && !now.includes(row.at);
    return { keys: held(row.keys, now, [row.at, leaving, ...ticked]), at: row.at, ended };
}

/**
 * @typedef {{ word: string, tone: "" | "done" | "bad", icon: string, title: string, stays: boolean }} Ending
 * @typedef {{ rang?: boolean, saved?: boolean, answer?: string, said?: string, tone?: string, ran?: boolean, ok?: boolean, none?: boolean }} Facts
 */

/** @type {Readonly<Record<string, string>>} */
const ENDS = Object.freeze({
    auth: "Closed", ask: "No longer waiting", vox: "Ended", rec: "Stopped", meet: "Meeting ended", share: "Stopped", timer: "Cancelled",
    music: "Stopped", agents: "Nothing running", updates: "Nothing new", shazam: "Stopped listening", sys: "Cleared", limits: "Cleared",
    calc: "Unpinned", shelf: "None left", custom: "Ended", caffeine: "Turned off", min: "None left"
});
const RENAMED = ["vox", "rec", "updates", "shazam", "shelf", "min"];

/** @param {string} kind @param {Facts} [facts] @returns {Ending} */
export function endingOf(kind, facts = {}) {
    /** @type {(word: string, tone: "" | "done" | "bad") => Ending} */
    const say = (word, tone) => ({ word, tone, icon: tone === "done" ? "check-circle" : tone === "bad" ? "warning-circle" : "",
        title: RENAMED.includes(kind) ? nameOf(kind) : "", stays: tone !== "" || kind === "rec" });
    if (kind === "timer" && facts.rang) return say("Time’s up", "done");
    if (kind === "rec" && facts.saved) return say("Saved", "done");
    if (kind === "ask" && facts.answer === "allow") return say("Allowed", "done");
    if (kind === "ask" && facts.answer) return say("Denied", "");
    if (kind === "vox" && facts.said) return say(facts.said, facts.tone === "done" ? "done" : facts.tone === "bad" ? "bad" : "");
    if (kind === "updates" && facts.ran) return facts.ok ? say("Updated", "done") : say("Didn’t finish", "bad");
    if (kind === "updates" && facts.none) return say("Up to date", "done");
    return say(ENDS[kind] || "Ended", "");
}

/**
 * The marks that show how a thing ended while you were looking at another one.
 * @param {Readonly<Record<string, Ending>>} was @param {Row} row @param {ReadonlyArray<string>} now @param {string} leaving @param {(id: string) => Ending | null} how
 * @returns {Record<string, Ending>}
 */
export function ticks(was, row, now, leaving, how) {
    /** @type {Record<string, Ending>} */
    const out = {};
    for (const id of row.keys) {
        if (now.includes(id) || id === row.at || id === leaving) continue;
        const end = was[id] || how(id);
        if (end && end.tone !== "") out[id] = end;
    }
    return out;
}

const FACES = [["Pause", "Resume", "Play"], ["Copy", "Copied"], ["Refresh", "Refreshing", "Refreshed"], ["Check again", "Try again", "Checking", "Checked"]];

/** @param {string} word @returns {string[]} */
export function facesOf(word) { return FACES.find(f => f.includes(word)) || [word]; }

/** @type {Readonly<Record<string, string>>} */
const UNANSWERED = Object.freeze({
    music: "The player didn’t answer", rec: "The recorder didn’t stop", meet: "The recorder didn’t answer",
    vox: "Dictation didn’t stop", shazam: "Listening didn’t stop", limits: "Couldn’t refresh the limits"
});

/** @param {string} kind @returns {string} */
export function unanswered(kind) { return UNANSWERED[kind] || ""; }

/**
 * @typedef {{ word: string, busy?: boolean }} Act
 * @param {{ kind: string, word: string } | null} tried @param {{ act?: Act | null } | null} thing @returns {"" | "wait" | "done" | "same"}
 */
export function outcomeOf(tried, thing) {
    if (!tried) return "";
    if (!thing) return "done";
    if (!thing.act) return tried.kind === "rec" ? "wait" : "done";
    if (thing.act.busy) return "wait";
    return thing.act.word === tried.word ? "same" : "done";
}

/** @param {ReadonlyArray<string>} keys @param {number} n @returns {string} */
export function nth(keys, n) { return keys[n - 1] || ""; }

/** @param {number} at @param {number} n @returns {number} */
export function wrap(at, n) { return n > 0 ? ((at % n) + n) % n : 0; }

/** @param {number} at @param {number} n @returns {number} */
export function clamp(at, n) { return Math.max(0, Math.min(Math.max(0, n - 1), at)); }

/** @param {number} at @param {number} n @param {number} delta @param {boolean} ring @returns {{ turn: number, bump: number }} */
export function step(at, n, delta, ring) {
    if (n < 2) return { turn: 0, bump: 0 };
    if (ring) return { turn: at + delta, bump: 0 };
    const to = clamp(at + delta, n);
    return { turn: to, bump: to === at ? Math.sign(delta) : 0 };
}

/** @param {number} i @param {number} pos @param {number} n @param {boolean} ring @returns {number} */
export function offset(i, pos, n, ring) {
    const d = i - pos;
    if (!ring || n < 2) return d;
    const m = wrap(d, n);
    return m > n / 2 ? m - n : m;
}

/** @param {number} pos @param {number} n @returns {number} */
export function band(pos, n) {
    const top = Math.max(0, n - 1);
    /** @param {number} d */
    const give = d => d * 0.5 * 0.55 / (0.5 + 0.55 * d);
    return pos < 0 ? -give(-pos) : pos > top ? top + give(pos - top) : pos;
}

/**
 * @param {{ from: number, pos: number, v: number, n: number, far: number, flick: number }} p
 * @returns {number}
 */
export function release(p) {
    const moved = p.pos - p.from;
    const flicked = Math.abs(p.v) >= p.flick;
    const dir = flicked ? Math.sign(p.v) : Math.abs(moved) >= p.far ? Math.sign(moved) : 0;
    if (dir === 0) return clamp(Math.round(p.pos), p.n);
    const next = dir > 0 ? Math.ceil(p.pos - 1e-6) : Math.floor(p.pos + 1e-6);
    return clamp(flicked && next === p.from && moved * dir >= 0 ? p.from + dir : next, p.n);
}

/** @param {number} n @param {number} at @param {number} most @returns {number} */
export function windowStart(n, at, most) {
    return Math.max(0, Math.min(Math.max(0, n - most), at - Math.floor(most / 2)));
}

export const TAP_MS = 300;
export const SETTLE_MS = 250;

/** @param {{ open: boolean, heldMs: number, acted: boolean, canOpen: boolean }} p @returns {"" | "open" | "close"} */
export function letGo(p) {
    if (!p.open || p.acted || p.heldMs < TAP_MS) return "";
    return p.canOpen ? "open" : "close";
}

/**
 * @param {{ repeat: boolean, sinceOpenMs: number, sinceMoveMs: number, ask: boolean, canAllow: boolean, word: string }} p
 * @returns {"" | "act" | "hold"}
 */
export function spaceDoes(p) {
    if (p.repeat || p.sinceOpenMs < SETTLE_MS) return "";
    if (p.ask) return p.canAllow ? "hold" : "";
    return p.word !== "" && p.sinceMoveMs >= SETTLE_MS / 2 ? "act" : "";
}

/** @param {number} n @returns {string} */
export function countLine(n) { return n === 1 ? "1 live thing" : n + " live things"; }
