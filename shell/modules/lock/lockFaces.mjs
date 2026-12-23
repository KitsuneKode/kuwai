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
        look: { style: "auto", weight: "heavy", size: "l", place: "middle", picture: "sharp", dim: "medium", date: "on", weather: "off", status: "on", event: "off", music: "on", notifs: "count" } },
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
    if (look.face === "poster") return Math.floor(Math.min(h * 0.46, (w * (portrait ? 0.86 : 0.46)) / (perPx / 2)));
    const want = /** @type {Record<string, number>} */ (SIZES)[look.size] ?? SIZES.m;
    const room = look.face === "day" && !portrait ? 0.4 : 0.84;
    return Math.floor(Math.min(Math.min(w * 1.1, h) * want * grow, (w * room) / perPx));
}

/**
 * What a face can really draw now: Listening needs music.
 * @param {string} face @param {{ playing?: boolean }} now @returns {string}
 */
export function standing(face, now) { return face === "listen" && !now.playing ? "quiet" : faceOf(face).id; }

/** @param {number} minute @param {number} span @returns {{ x: number, y: number }} */
export function wander(minute, span) {
    const at = ((Math.floor(minute) % 60) + 60) % 60;
    return { x: Math.round(Math.sin(at / 60 * 2 * Math.PI) * span), y: Math.round(Math.sin(at / 30 * 2 * Math.PI) * span / 2) };
}
