// @ts-check

/**
 * @typedef {{ style: string, weight: string, size: string, place: string, picture: string, dim: string, date: string, weather: string, status: string, event: string, music: string, notifs: string }} Look
 * @typedef {{ id: string, label: string, says: string, rows: ReadonlyArray<string>, look: Look }} Face
 * @typedef {{ id: string, label: string }} Choice
 * @typedef {{ x: number, y: number, width: number, height: number }} Box
 */

const SHOWN = [{ id: "on", label: "On" }, { id: "off", label: "Off" }];

/** @type {Readonly<Record<string, ReadonlyArray<Choice>>>} */
export const CHOICES = Object.freeze({
    style: [{ id: "auto", label: "Auto" }, { id: "rounded", label: "Rounded" }, { id: "geist", label: "Geist" }, { id: "mono", label: "Mono" }],
    weight: [{ id: "regular", label: "Regular" }, { id: "medium", label: "Medium" }, { id: "heavy", label: "Heavy" }],
    size: [{ id: "s", label: "S" }, { id: "m", label: "M" }, { id: "l", label: "L" }, { id: "xl", label: "XL" }],
    place: [{ id: "top", label: "Top" }, { id: "middle", label: "Middle" }],
    picture: [{ id: "sharp", label: "Sharp" }, { id: "soft", label: "Soft" }, { id: "blurred", label: "Blurred" }],
    dim: [{ id: "light", label: "Light" }, { id: "medium", label: "Medium" }, { id: "deep", label: "Deep" }],
    date: SHOWN, weather: SHOWN, status: SHOWN, event: SHOWN, music: SHOWN,
    notifs: [{ id: "off", label: "Off" }, { id: "count", label: "Count" }, { id: "full", label: "Messages" }]
});

/** @type {ReadonlyArray<Face>} */
export const FACES = Object.freeze([
    { id: "quiet", label: "Quiet", says: "One big clock over your picture",
        rows: ["style", "weight", "size", "place", "picture", "dim", "date", "weather", "status", "event", "music", "notifs"],
        look: { style: "auto", weight: "heavy", size: "l", place: "middle", picture: "sharp", dim: "medium", date: "on", weather: "on", status: "on", event: "on", music: "on", notifs: "count" } },
    { id: "behind", label: "Behind", says: "The clock stands behind what’s in the picture",
        rows: ["style", "weight", "size", "dim", "date", "weather", "status", "music", "notifs"],
        look: { style: "auto", weight: "heavy", size: "xl", place: "top", picture: "sharp", dim: "light", date: "on", weather: "off", status: "on", event: "off", music: "off", notifs: "count" } },
    { id: "day", label: "Day", says: "Today’s events and your messages beside the time",
        rows: ["style", "weight", "picture", "dim", "weather", "status", "music", "notifs"],
        look: { style: "auto", weight: "medium", size: "s", place: "top", picture: "blurred", dim: "medium", date: "on", weather: "on", status: "on", event: "on", music: "on", notifs: "full" } },
    { id: "listen", label: "Listening", says: "The cover fills the screen while music plays",
        rows: ["style", "weight", "dim", "date", "status", "notifs"],
        look: { style: "auto", weight: "medium", size: "s", place: "top", picture: "blurred", dim: "medium", date: "on", weather: "off", status: "on", event: "off", music: "on", notifs: "count" } },
    { id: "poster", label: "Poster", says: "Hours over minutes, as large as they go",
        rows: ["style", "weight", "picture", "dim", "date", "weather", "status", "notifs"],
        look: { style: "auto", weight: "heavy", size: "xl", place: "top", picture: "soft", dim: "deep", date: "on", weather: "off", status: "off", event: "off", music: "off", notifs: "off" } },
    { id: "night", label: "Night", says: "A dim clock on black, for a dark room",
        rows: ["style", "weight", "size", "date", "status", "notifs"],
        look: { style: "auto", weight: "regular", size: "m", place: "middle", picture: "none", dim: "deep", date: "on", weather: "off", status: "off", event: "off", music: "off", notifs: "off" } }
]);

const SIZES = Object.freeze({ s: 0.125, m: 0.17, l: 0.24, xl: 0.32 });
const DIMS = Object.freeze({ light: 0.12, medium: 0.22, deep: 0.42 });
const MOST_TEXT = 1.3;

/** @param {unknown} id @returns {Face} */
export function faceOf(id) { return FACES.find(f => f.id === id) || FACES[0]; }

/** @param {unknown} entry @returns {{ face: string, key: string, value: string } | null} */
function read(entry) {
    const m = /^([a-z]+):([a-z]+)=([a-z]+)$/.exec(typeof entry === "string" ? entry : "");
    if (!m || !FACES.some(f => f.id === m[1])) return null;
    const face = faceOf(m[1]);
    if (face.rows.indexOf(m[2]) < 0 || !(CHOICES[m[2]] || []).some(c => c.id === m[3])) return null;
    return { face: m[1], key: m[2], value: m[3] };
}

/** @param {ReadonlyArray<unknown> | null | undefined} tweaks @param {string} face @returns {Partial<Record<keyof Look, string>>} */
export function changes(tweaks, face) {
    /** @type {Record<string, string>} */
    const out = {};
    for (const t of tweaks || []) {
        const e = read(t);
        if (e && e.face === face) out[e.key] = e.value;
    }
    return out;
}

/** @param {unknown} face @param {ReadonlyArray<unknown> | null | undefined} tweaks @returns {Look & { face: string }} */
export function lookOf(face, tweaks) {
    const f = faceOf(face);
    return Object.assign({}, f.look, changes(tweaks, f.id), { face: f.id });
}

/** @param {ReadonlyArray<string> | null | undefined} tweaks @param {string} face @param {string} key @param {string} value @returns {string[]} */
export function tweak(tweaks, face, key, value) {
    const f = faceOf(face);
    const kept = (tweaks || []).filter(t => { const e = read(t); return e !== null && !(e.face === f.id && e.key === key); });
    const next = f.id + ":" + key + "=" + value;
    if (/** @type {Record<string, string>} */ (/** @type {unknown} */ (f.look))[key] === value || !read(next)) return kept;
    return kept.concat([next]);
}

/** @param {ReadonlyArray<string> | null | undefined} tweaks @param {string} face @returns {string[]} */
export function clearFace(tweaks, face) { return (tweaks || []).filter(t => { const e = read(t); return e !== null && e.face !== face; }); }

/** @param {string} dim @returns {number} */
export function dimOf(dim) { return /** @type {Record<string, number>} */ (DIMS)[dim] ?? DIMS.medium; }

/**
 * The clock's size in pixels: a share of the screen, grown with Text size, never wider than the screen gives.
 * @param {{ face: string, size: string }} look @param {number} w @param {number} h @param {number} textScale @param {number} perPx width of the time at 1 px
 * @returns {number}
 */
export function clockPx(look, w, h, textScale, perPx) {
    const grow = Math.max(1, Math.min(MOST_TEXT, textScale || 1));
    const portrait = h > w;
    if (look.face === "poster") return Math.floor(Math.min(h * 0.42, (w * (portrait ? 0.86 : 0.46)) / (perPx / 2)));
    const want = /** @type {Record<string, number>} */ (SIZES)[look.size] ?? SIZES.m;
    const room = look.face === "day" && !portrait ? 0.4 : 0.84;
    return Math.floor(Math.min(Math.min(w * 1.1, h) * want * grow, (w * room) / perPx));
}

/**
 * That size, or less when the date and the time would reach what stands below them.
 * @param {{ face: string, place: string }} look @param {{ width: number, height: number }} area
 * @param {number} px @param {number} floor @param {number} date the most room the date takes
 * @returns {number}
 */
export function fitPx(look, area, px, floor, date) {
    const middle = look.place === "middle" && look.face !== "day" && look.face !== "listen";
    const room = (floor - area.height * topOf(look, area.height > area.width)) * (middle ? 2 : 1) - date;
    return Math.max(24, Math.min(px, Math.floor(room / (look.face === "poster" ? 1.65 : 0.85))));
}

/**
 * The face drawn now: Listening with nothing playing stands as Quiet.
 * @param {unknown} face @param {ReadonlyArray<unknown> | null | undefined} tweaks @param {{ music?: boolean }} now
 * @returns {Look & { face: string, chosen: string }}
 */
export function drawn(face, tweaks, now) {
    const f = faceOf(face).id;
    return Object.assign(lookOf(f === "listen" && !now.music ? "quiet" : f, tweaks), { chosen: f });
}

/** @param {string} key @param {{ style: string }} look @returns {ReadonlyArray<Choice>} */
export function choices(key, look) {
    const all = CHOICES[key] || [];
    return key === "weight" && look.style === "mono" ? all.filter(c => c.id !== "heavy") : all;
}

/** @param {{ style: string, weight: string }} look @param {boolean} geist @returns {number} */
export function weightOf(look, geist) {
    if (look.weight === "regular") return 400;
    if (look.style === "mono") return 500;
    if (look.weight === "medium") return geist ? 500 : 600;
    return geist ? 700 : 800;
}

/** @param {{ size: string, face: string }} look @returns {boolean} */
export function hero(look) { return look.face === "poster" || look.size === "l" || look.size === "xl"; }

/**
 * Where the time stands, as a share of the screen's height, before anything else is placed.
 * @param {{ face: string, place: string }} look @param {boolean} portrait @returns {number}
 */
export function topOf(look, portrait) {
    if (look.face === "day") return portrait ? 0.09 : 0.16;
    if (look.face === "listen") return 0.08;
    if (look.face === "poster") return portrait ? 0.14 : 0.07;
    return look.place === "middle" ? 0.4 : 0.11;
}

/** @param {number} px @returns {number} */
export function dateScaleOf(px) { return Math.max(1, Math.min(1.5, px / 180)); }

/** @param {number} width @param {number} least @returns {number} */
export function sideOf(width, least) { return Math.round(Math.max(least, width * 0.08)); }

/** @param {{ face: string }} look @param {boolean} portrait @returns {boolean} */
export function aside(look, portrait) { return look.face === "day" && !portrait; }

/**
 * Where the date and the time rest, the same on the lock, the login and the screensaver.
 * @param {{ face: string, place: string }} look @param {{ width: number, height: number }} area
 * @param {{ width: number, height: number }} block @param {number} least @returns {{ x: number, y: number }}
 */
export function placeOf(look, area, block, least) {
    const portrait = area.height > area.width;
    const middle = look.place === "middle" && look.face !== "day" && look.face !== "listen";
    return {
        x: aside(look, portrait) ? sideOf(area.width, least) : (area.width - block.width) / 2,
        y: area.height * topOf(look, portrait) - (middle ? block.height / 2 : 0)
    };
}

/** @param {number} minute @param {number} span @returns {{ x: number, y: number }} */
export function wander(minute, span) {
    const at = ((Math.floor(minute) % 60) + 60) % 60;
    return { x: Math.round(Math.sin(at / 60 * 2 * Math.PI) * span), y: Math.round(Math.sin(at / 30 * 2 * Math.PI) * span / 2) };
}
