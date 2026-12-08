// @ts-check

/**
 * @typedef {{
 *   id: number, name: string, x: number, y: number, width: number, height: number,
 *   scale?: number, transform?: number, reserved?: [number, number, number, number],
 *   activeWorkspace?: { name?: string }, specialWorkspace?: { name?: string }
 * }} HyprMonitor
 * @typedef {{
 *   address: string, monitor: number, mapped?: boolean, hidden?: boolean,
 *   at: [number, number], size: [number, number], fullscreen?: number,
 *   focusHistoryID?: number, workspace?: { name?: string }
 * }} HyprClient
 * @typedef {{ border: number, gap: number, stroke: number, rounding: number }} RingPlaceLook
 * @typedef {{ x: number, y: number, w: number, h: number }} Rect
 * @typedef {{
 *   address: string, monitor: string, focused: boolean, screen: { w: number, h: number },
 *   win: Rect, inside: boolean, x: number, y: number, w: number, h: number, radius: number,
 *   area: Rect, full?: boolean
 * }} RingBox
 * @typedef {{ l: number, t: number, r: number, b: number }} EdgeRoom
 * @typedef {{ x: number, y: number, w: number, h: number, radius: number, border: number, room: EdgeRoom, spill: number, inner: number }} EdgeFrame
 * @typedef {{ noise: number, top: number, glow: number }} GlowState
 * @typedef {{ contrast?: boolean, light?: boolean, hearing?: boolean, still?: boolean, battery?: boolean }} LookSeen
 * @typedef {{ monitor?: string, x: number, y: number, w: number, h: number }} SeatRect
 * @typedef {{ bottom: number, h: number, w: number, pad: number, charW: number, line: number, base: number, grow: number }} ComposerSpec
 * @typedef {{ address?: string, x: number, y: number, w: number, h: number, frame?: { w: number, h: number } }} FieldSeen
 * @typedef {{ x: number, y: number, w: number, h: number, from: "field" | "app" }} FieldBox
 * @typedef {{
 *   address: string, monitor: string, x: number, y: number, w: number, h: number,
 *   seam: number | null, top: number, field?: Rect
 * }} PillWishTarget
 * @typedef {{
 *   style: string, textScale: number, target: PillWishTarget | null,
 *   glide: { stiffness: number, damping: number } | null, still: boolean,
 *   palette?: Record<string, string>, hide?: boolean, contrast?: boolean,
 *   under?: Record<string, number>, away?: boolean, seat?: string, at?: number,
 *   wait?: boolean, tag?: { monitor: string, x: number, y: number, w: number, h: number }
 * }} PillWish
 */

export const LOOK_MS = 60;

/** @param {({ lastIpcObject?: unknown } | null | undefined)[] | null | undefined} list @returns {any[]} */
export function ipcObjects(list) {
    return (list || []).map(x => (x && x.lastIpcObject && typeof x.lastIpcObject === 'object' ? x.lastIpcObject : null)).filter(x => x);
}

export const FLOOR_DB = -72;
export const SPAN_DB = 18;

/** @param {HyprMonitor} m @returns {{ w: number, h: number }} */
export function logical(m) {
    const s = m.scale || 1;
    const turned = (m.transform || 0) % 2 === 1;
    return { w: Math.round((turned ? m.height : m.width) / s), h: Math.round((turned ? m.width : m.height) / s) };
}

/** @param {HyprClient} c @param {HyprMonitor} m @returns {boolean} */
export function onShow(c, m) {
    const ws = (c.workspace || {}).name;
    if (!ws) return false;
    const special = (m.specialWorkspace || {}).name;
    return ws === (m.activeWorkspace || {}).name || (!!special && ws === special);
}

/**
 * @param {string} address
 * @param {(HyprClient | null | undefined)[] | null | undefined} clients
 * @param {(HyprMonitor | null | undefined)[] | null | undefined} monitors
 * @param {RingPlaceLook} look
 * @returns {RingBox | null}
 */
export function place(address, clients, monitors, look) {
    const c = (clients || []).find(x => x && x.address === address);
    const m = c && (monitors || []).find(x => x && x.id === c.monitor);
    if (!c || !m || !c.mapped || c.hidden || !onShow(c, m)) return null;
    const screen = logical(m);
    const win = { x: c.at[0] - m.x, y: c.at[1] - m.y, w: c.size[0], h: c.size[1] };
    const full = ((c.fullscreen || 0) | 0) >= 2;
    const r = m.reserved || [0, 0, 0, 0];
    const out = look.border + look.gap + look.stroke;
    const room = !full && ((c.fullscreen || 0) | 0) === 0
        && win.x - out >= r[0] && win.y - out >= r[1]
        && win.x + win.w + out <= screen.w - r[2] && win.y + win.h + out <= screen.h - r[3];
    const focused = ((c.focusHistoryID || 0) | 0) === 0;
    const area = { x: r[0], y: r[1], w: screen.w - r[0] - r[2], h: screen.h - r[1] - r[3] };
    if (room)
        return { address, monitor: m.name, focused, screen, area, win, inside: false, x: win.x - out, y: win.y - out, w: win.w + out * 2, h: win.h + out * 2, radius: look.rounding + out };
    if (full)
        return { address, monitor: m.name, focused, screen, area, full: true, win: { x: 0, y: 0, w: screen.w, h: screen.h }, inside: true, x: 0, y: 0, w: screen.w, h: screen.h, radius: 0 };
    const b = look.border;
    const x0 = Math.max(0, win.x - b), y0 = Math.max(0, win.y - b);
    const x1 = Math.min(screen.w, win.x + win.w + b), y1 = Math.min(screen.h, win.y + win.h + b);
    return { address, monitor: m.name, focused, screen, area, win, inside: true, x: x0, y: y0, w: Math.max(0, x1 - x0), h: Math.max(0, y1 - y0), radius: look.rounding + b };
}

/** @returns {GlowState} */
export function quiet() {
    return { noise: FLOOR_DB + SPAN_DB, top: FLOOR_DB + SPAN_DB * 2, glow: 0 };
}

/** @param {GlowState | null | undefined} s @param {number} peak @param {number} dtMs @returns {{ noise: number, top: number, v: number }} */
export function loudness(s, peak, dtMs) {
    const was = s || quiet();
    const p = Math.max(0, Number(peak) || 0);
    const db = p > 0 ? Math.max(FLOOR_DB, 20 * Math.log10(p)) : FLOOR_DB;
    const dt = Math.max(0, dtMs) / 1000;
    const noise = p > 0 ? (db < was.noise ? db : Math.min(db, was.noise + 2 * dt)) : was.noise;
    const top = Math.max(db, was.top - 4 * dt, noise + SPAN_DB);
    return { noise, top, v: Math.max(0, Math.min(1, (db - noise) / (top - noise))) };
}

/** @param {GlowState | null | undefined} s @param {number} peak @param {number} dtMs @returns {GlowState} */
export function listen(s, peak, dtMs) {
    const was = s || quiet();
    const l = loudness(was, peak, dtMs);
    const glow = l.v > was.glow ? was.glow + (l.v - was.glow) * 0.6 : was.glow * 0.82 + l.v * 0.18;
    return { noise: l.noise, top: l.top, glow };
}

export const ATTACK_MS = 30;
export const RELEASE_MS = 180;
export const REST = 0.004;

/** @param {GlowState | null | undefined} s @param {number} peak @param {number} dtMs @param {number} [attackMs] @param {number} [releaseMs] @returns {GlowState} */
export function breathe(s, peak, dtMs, attackMs, releaseMs) {
    const was = s || quiet();
    const l = loudness(was, peak, dtMs);
    const tau = l.v > was.glow ? (attackMs || ATTACK_MS) : (releaseMs || RELEASE_MS);
    const g = was.glow + (l.v - was.glow) * (1 - Math.exp(-Math.max(0, dtMs) / tau));
    return { noise: l.noise, top: l.top, glow: g < REST ? 0 : Math.min(1, g) };
}

export const TARGET_STYLES = ['ring', 'edge-glow', 'off'];

export const RING_KINDS = ['listening', 'writing', 'command', 'done', 'warn', 'private'];

export const RING_TONE = { listening: 'listening', writing: 'listening', command: 'writing', done: 'done', warn: 'warn', failed: 'bad', private: 'private' };

/** @param {string} phase @param {string} tone @param {boolean} [privateTake] @returns {string} */
export function ringKind(phase, tone, privateTake) {
    if (!phase) return '';
    const command = phase === 'do-listening' || phase === 'do-working';
    const during = command || ['listening', 'quiet', 'muted', 'silent-mic', 'writing'].includes(phase);
    if (privateTake) return during ? 'private' : '';
    if (command) return 'command';
    if (during) return tone === 'warn' ? 'warn' : phase === 'writing' ? 'writing' : 'listening';
    return tone === 'done' && (phase === 'delivered' || phase === 'sent' || phase === 'did') ? 'done' : '';
}

/** @param {string} style @param {string} phase @param {string} tone @param {boolean} [privateTake] @returns {string} */
export function targetKind(style, phase, tone, privateTake) {
    if (style === 'off') return '';
    const k = ringKind(phase, tone, privateTake);
    if (k) return k;
    if (style === 'edge-glow' && !privateTake && tone === 'bad') return 'failed';
    return '';
}

export const DICTATION_MOTION = { attackMs: ATTACK_MS, releaseMs: RELEASE_MS };
export const COMMAND_MOTION = { attackMs: 120, releaseMs: 600 };
export const AC_TICK_MS = 40;
export const BATTERY_TICK_MS = 100;

/** @param {string} kind @param {LookSeen | null | undefined} [seen] */
export function ringLook(kind, seen) {
    const s = seen || {};
    const motion = kind === 'command' ? COMMAND_MOTION : DICTATION_MOTION;
    const flat = Object.assign({ glowMax: 0, breathes: false, pulse: 0, sweep: false, tickMs: AC_TICK_MS }, motion);
    if (s.contrast) return Object.assign(flat, { stroke: 3, alpha: 1 });
    if (kind === 'private') return Object.assign(flat, { stroke: 2, alpha: s.light ? 0.4 : 0.45 });
    const base = s.light ? { stroke: 3, alpha: 1 } : { stroke: 2, alpha: 0.9 };
    const alpha = kind === 'writing' ? base.alpha * 0.65 : base.alpha;
    const live = !!s.hearing && !s.still && (kind === 'listening' || kind === 'command' || kind === 'warn');
    const sweep = kind === 'command' && !s.still;
    if (s.battery) return Object.assign(flat, base, { alpha, breathes: live, pulse: live ? 1 : 0, sweep, tickMs: BATTERY_TICK_MS });
    return Object.assign(flat, base, { alpha, glowMax: live ? (s.light ? 0.3 : 0.45) : 0, breathes: live, sweep });
}

export const EDGE_STYLES = ['trace', 'halo', 'aurora'];
export const EDGE_REACH = 28;
export const EDGE_VEIL = 30;
export const EDGE_SPILL_MIN = 16;

/**
 * @param {RingBox | null | undefined} box
 * @param {(Rect | null | undefined)[] | null | undefined} near
 * @param {{ border?: number, rounding?: number } | null | undefined} look
 * @returns {EdgeFrame | null}
 */
export function edgeFrame(box, near, look) {
    if (!box || !box.win || !box.screen) return null;
    const b = box.full ? 0 : Math.max(0, Number(look && look.border) || 0);
    const w = box.win;
    const x0 = w.x - b, y0 = w.y - b, x1 = w.x + w.w + b, y1 = w.y + w.h + b;
    const a = !box.full && box.area ? box.area : { x: 0, y: 0, w: box.screen.w, h: box.screen.h };
    const room = { l: x0 - a.x, t: y0 - a.y, r: a.x + a.w - x1, b: a.y + a.h - y1 };
    for (const n of box.full ? [] : near || []) {
        if (!n) continue;
        const nx0 = n.x - b, ny0 = n.y - b, nx1 = n.x + n.w + b, ny1 = n.y + n.h + b;
        const rows = ny0 < y1 && ny1 > y0, cols = nx0 < x1 && nx1 > x0;
        if (rows && nx1 <= x0) room.l = Math.min(room.l, x0 - nx1);
        if (rows && nx0 >= x1) room.r = Math.min(room.r, nx0 - x1);
        if (cols && ny1 <= y0) room.t = Math.min(room.t, y0 - ny1);
        if (cols && ny0 >= y1) room.b = Math.min(room.b, ny0 - y1);
    }
    room.l = Math.max(0, room.l);
    room.t = Math.max(0, room.t);
    room.r = Math.max(0, room.r);
    room.b = Math.max(0, room.b);
    const radius = box.full ? 0 : Math.max(0, (Number(look && look.rounding) || 0) + b);
    const least = Math.min(room.l, room.t, room.r, room.b);
    return { x: x0, y: y0, w: x1 - x0, h: y1 - y0, radius, border: b, room, spill: least >= EDGE_SPILL_MIN ? least : 0, inner: EDGE_VEIL };
}

/** @param {number} radius @param {number} w @param {number} h @returns {number} */
export function edgeRound(radius, w, h) {
    return Math.max(0, Math.min(Math.max(Number(radius) || 0, EDGE_VEIL), Math.min(w, h) / 2));
}

/** @param {number} w @param {number} h @param {number} rv @returns {number} */
export function edgeLength(w, h, rv) {
    return 2 * (w + h) - 8 * rv + 2 * Math.PI * rv;
}

/** @param {number} x @param {number} y @param {number} w @param {number} h @param {number} rv @returns {number} */
export function edgeArc(x, y, w, h, rv) {
    const cx = w / 2 - rv, cy = h / 2 - rv;
    const mx = Math.abs(x), my = Math.abs(y);
    const run = mx <= cx ? mx : my <= cy ? cx + Math.PI / 2 * rv + (cy - my) : cx + rv * Math.atan2(mx - cx, Math.max(my - cy, 1e-4));
    const q = cx + Math.PI / 2 * rv + cy;
    if (y < 0) return x >= 0 ? run : 4 * q - run;
    return x >= 0 ? 2 * q - run : 2 * q + run;
}

/** @param {{ dx: number, top: boolean } | null | undefined} at @param {number} w @param {number} h @param {number} rv @returns {number} */
export function edgeSource(at, w, h, rv) {
    const reach = Math.max(0, w / 2 - rv);
    const dx = Math.max(-reach, Math.min(reach, Number(at && at.dx) || 0));
    return edgeArc(dx, at && at.top ? -h / 2 : h / 2, w, h, rv);
}

/** @param {number} phase @param {number} level @param {number} dtMs @returns {number} */
export function travel(phase, level, dtMs) {
    const v = Math.max(0, Math.min(1, Number(level) || 0));
    return ((Number(phase) || 0) + (0.4 + 1.4 * v) * Math.max(0, Number(dtMs) || 0) / 1000) % 1;
}

/** @typedef {{ level: number, crest: number, phase: number, orbit: number, age: number, glide: number, sweep: number }} EdgeFlow */

export const FLOW_MAX_MS = 50;
export const FLOW_RISE_MS = 45;
export const FLOW_FALL_MS = 170;
export const CREST_MS = 280;
export const CREST_GAIN = 2.4;
export const ORBIT_PER_S = 0.06;
export const ORBIT_VOICE = 0.12;
export const EDGE_TAP_PX = 40;

/** @returns {EdgeFlow} */
export function calm() {
    return { level: 0, crest: 0, phase: 0, orbit: 0, age: 0, glide: 0, sweep: 0 };
}

/**
 * @param {EdgeFlow | null | undefined} f
 * @param {number} target
 * @param {number} dtMs
 * @param {{ tickMs?: number, sweepMs?: number, sweeping?: boolean } | null | undefined} [o]
 * @returns {EdgeFlow}
 */
export function flowStep(f, target, dtMs, o) {
    const was = f || calm();
    const dt = Math.max(0, Math.min(FLOW_MAX_MS, Number(dtMs) || 0));
    const goal = clamp01(Number(target) || 0);
    const lv = was.level + (goal - was.level) * (1 - Math.exp(-dt / (goal > was.level ? FLOW_RISE_MS : FLOW_FALL_MS)));
    const level = lv < REST ? 0 : Math.min(1, lv);
    const c = Math.max(was.crest * Math.exp(-dt / CREST_MS), clamp01((goal - was.level) * CREST_GAIN));
    const tick = Math.max(1, Number(o && o.tickMs) || AC_TICK_MS);
    const age = Math.min(tick, was.age + dt);
    return {
        level,
        crest: c < REST ? 0 : c,
        phase: travel(was.phase, level, dt),
        orbit: (was.orbit + (ORBIT_PER_S + ORBIT_VOICE * level) * dt / 1000) % 1,
        age,
        glide: age / tick,
        sweep: o && o.sweeping ? (was.sweep + dt / Math.max(1, Number(o.sweepMs) || 1)) % 1 : 0,
    };
}

/** @param {EdgeFlow | null | undefined} f @returns {EdgeFlow} */
export function pushed(f) {
    return Object.assign({}, f || calm(), { age: 0, glide: 0 });
}

/** @param {string} kind @param {LookSeen | null | undefined} [seen] */
export function edgeLook(kind, seen) {
    const s = seen || {};
    const motion = kind === 'command' ? COMMAND_MOTION : DICTATION_MOTION;
    const tickMs = s.battery ? BATTERY_TICK_MS : AC_TICK_MS;
    const flat = Object.assign({ glowMin: 0.55, glowMax: 1, glowRest: 0.7, reach: EDGE_REACH, breathes: false, wave: false, sweep: false, tickMs }, motion);
    if (kind === 'private') return Object.assign(flat, { glowRest: s.light ? 0.42 : 0.36, reach: Math.round(EDGE_REACH * 0.6) });
    if (s.contrast) return Object.assign(flat, { glowRest: kind === 'writing' ? 0.8 : 0.95 });
    if (kind === 'done' || kind === 'failed') return Object.assign(flat, { glowRest: 0.95 });
    if (kind === 'writing') return Object.assign(flat, { glowRest: s.light ? 0.7 : 0.62, sweep: !s.still && !s.battery });
    const live = !!s.hearing && !s.still && (kind === 'listening' || kind === 'command' || kind === 'warn');
    if (s.battery) return Object.assign(flat, { glowMin: 0.5, glowMax: 0.8, glowRest: 0.65, reach: Math.round(EDGE_REACH * 0.75), breathes: live });
    return Object.assign(flat, { glowMin: s.light ? 0.6 : 0.55, glowRest: s.light ? 0.78 : 0.7, breathes: live, wave: live,
                                 sweep: kind === 'command' && !s.still });
}

export const VARIANTS = ['aurora', 'breathe', 'wave', 'ribbon', 'spectrum'];

/** @param {string} variant @param {{ glowMax: number } | null | undefined} look */
export function variantMix(variant, look) {
    const on = !!look && look.glowMax > 0;
    const aurora = on && variant === 'aurora' ? 1 : 0;
    return { wave: aurora || (on && variant === 'wave') ? 1 : 0, ribbon: on && variant === 'ribbon' ? 1 : 0,
             spectrum: on && variant === 'spectrum' ? 1 : 0, aurora };
}

/** @typedef {string | { r: number, g: number, b: number }} Colour */
/** @typedef {{ L: number, C: number, h: number }} Lch */

/** @param {number} v */
function clamp01(v) { return Math.max(0, Math.min(1, v)); }

/** @param {number} v */
function toLinear(v) { return v <= 0.04045 ? v / 12.92 : Math.pow((v + 0.055) / 1.055, 2.4); }

/** @param {number} v */
function toGamma(v) { return v <= 0.0031308 ? v * 12.92 : 1.055 * Math.pow(v, 1 / 2.4) - 0.055; }

/** @param {Colour} c @returns {[number, number, number]} */
export function rgbOf(c) {
    if (c && typeof c === 'object') return [clamp01(Number(c.r) || 0), clamp01(Number(c.g) || 0), clamp01(Number(c.b) || 0)];
    const m = /^#(?:[0-9a-f]{2})?([0-9a-f]{2})([0-9a-f]{2})([0-9a-f]{2})$/i.exec(String(c || '').trim());
    if (!m) return [0, 0, 0];
    return [parseInt(m[1], 16) / 255, parseInt(m[2], 16) / 255, parseInt(m[3], 16) / 255];
}

/** @param {number[]} rgb @returns {string} */
function hexOf(rgb) {
    return '#' + rgb.map(v => Math.round(clamp01(v) * 255).toString(16).padStart(2, '0')).join('');
}

/** @param {Colour} c @returns {Lch} */
export function oklch(c) {
    const [r, g, b] = rgbOf(c).map(toLinear);
    const l = Math.cbrt(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b);
    const m = Math.cbrt(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b);
    const s = Math.cbrt(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b);
    const L = 0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s;
    const A = 1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s;
    const B = 0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s;
    const C = Math.hypot(A, B);
    return { L, C, h: C < 1e-6 ? 0 : (Math.atan2(B, A) * 180 / Math.PI + 360) % 360 };
}

/** @param {number} L @param {number} C @param {number} h @returns {number[]} */
function linearOf(L, C, h) {
    const t = h * Math.PI / 180, A = C * Math.cos(t), B = C * Math.sin(t);
    const l = (L + 0.3963377774 * A + 0.2158037573 * B) ** 3;
    const m = (L - 0.1055613458 * A - 0.0638541728 * B) ** 3;
    const s = (L - 0.0894841775 * A - 1.2914855480 * B) ** 3;
    return [4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s,
            -1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s,
            -0.0041960863 * l - 0.7034186147 * m + 1.7076147010 * s];
}

/** @param {number} L @param {number} C @param {number} h @returns {string} */
export function oklchHex(L, C, h) {
    const l = clamp01(L), hue = ((h % 360) + 360) % 360;
    const fits = (/** @type {number} */ c) => linearOf(l, c, hue).every(v => v >= -1e-4 && v <= 1 + 1e-4);
    let lo = 0, hi = Math.max(0, C);
    if (!fits(hi)) {
        for (let i = 0; i < 24; i++) {
            const mid = (lo + hi) / 2;
            if (fits(mid)) lo = mid; else hi = mid;
        }
        hi = lo;
    }
    return hexOf(linearOf(l, hi, hue).map(v => toGamma(clamp01(v))));
}

/** @param {Colour} c @returns {number} */
export function luminance(c) {
    const [r, g, b] = rgbOf(c).map(toLinear);
    return 0.2126 * r + 0.7152 * g + 0.0722 * b;
}

/** @param {Colour} a @param {Colour} b @returns {number} */
export function contrastRatio(a, b) {
    const la = luminance(a), lb = luminance(b);
    return (Math.max(la, lb) + 0.05) / (Math.min(la, lb) + 0.05);
}

/** @param {number} a @param {number} b @returns {number} */
export function hueGap(a, b) {
    const d = Math.abs((((a - b) % 360) + 360) % 360);
    return Math.min(d, 360 - d);
}

/** @param {number} from @param {number} to @returns {number} */
function hueToward(from, to) {
    const d = ((((to - from) % 360) + 540) % 360) - 180;
    return d >= 0 ? 1 : -1;
}

export const ISLAND_GROUND = '#0f0f0f';
export const TONE_L = { min: 0.76, max: 0.86 };
export const TONE_C = { min: 0.085, max: 0.15, grey: 0.03 };
export const GREY_TONE = { C: 0.06, h: 250 };
export const SEMANTIC_GAP = 26;
export const COMMAND_TURN = 52;
export const COMMAND_POLE = 290;

/** @param {number} hue @param {number[]} away @param {number} gap @param {number} [dir] @returns {number} */
export function clearHue(hue, away, gap, dir) {
    let h = ((hue % 360) + 360) % 360, way = dir || 0;
    for (let i = 0; i < away.length * 2 + 1; i++) {
        const near = away.find(a => hueGap(h, a) < gap - 1e-9);
        if (near === undefined) return h;
        if (!way) way = hueToward(near, h);
        h = (((near + way * gap) % 360) + 360) % 360;
    }
    return h;
}

/**
 * @param {Colour} accent
 * @param {{ done: Colour, warn: Colour, bad: Colour }} semantic
 * @returns {{ listening: string, writing: string, private: string, done: string, warn: string, bad: string }}
 */
export function dictationPalette(accent, semantic) {
    const a = oklch(accent);
    const grey = a.C < TONE_C.grey;
    const C = grey ? GREY_TONE.C : Math.max(TONE_C.min, Math.min(TONE_C.max, a.C));
    const L = Math.max(TONE_L.min, Math.min(TONE_L.max, a.L));
    const done = hexOf(rgbOf(semantic.done)), warn = hexOf(rgbOf(semantic.warn)), bad = hexOf(rgbOf(semantic.bad));
    const away = [done, warn, bad].map(c => oklch(c).h);
    const hue = clearHue(grey ? GREY_TONE.h : a.h, away, SEMANTIC_GAP);
    const turn = hueGap(hue, COMMAND_POLE) < COMMAND_TURN / 2 ? -1 : hueToward(hue, COMMAND_POLE);
    const command = clearHue(hue + turn * COMMAND_TURN, away, SEMANTIC_GAP, turn);
    const tone = (/** @type {number} */ l, /** @type {number} */ c, /** @type {number} */ h) => {
        let k = l, out = oklchHex(k, c, h);
        while (contrastRatio(out, ISLAND_GROUND) < 4.5 && k < 0.98) out = oklchHex(k += 0.02, c, h);
        return out;
    };
    return {
        listening: tone(L, C, hue),
        writing: tone(Math.min(TONE_L.max + 0.02, L + 0.02), C * 0.95, command),
        private: oklchHex(0.8, 0.012, hue),
        done, warn, bad,
    };
}

/** @type {Record<string, number>} */
export const COMPANION_TURN = { listening: 30, writing: 30, command: -32, warn: 14, done: 18, failed: 12, private: 0 };

/** @param {string} kind @param {number} hue @returns {number} */
export function companionTurn(kind, hue) {
    return (COMPANION_TURN[kind] || 0) * hueToward(hue, COMMAND_POLE);
}

/** @param {Colour} base @param {string} kind @param {boolean} light @returns {{ tint: string, tint2: string, tint3: string }} */
export function edgeTints(base, kind, light) {
    const b = oklch(base);
    const turn = companionTurn(kind, b.h);
    if (kind === 'private') {
        const L = light ? 0.38 : 0.84;
        return { tint: oklchHex(L, 0.012, b.h), tint2: oklchHex(L + (light ? 0.04 : -0.04), 0.014, b.h), tint3: oklchHex(light ? 0.3 : 0.94, 0.008, b.h) };
    }
    const L = light ? Math.max(0.5, Math.min(0.6, b.L - 0.2)) : b.L;
    const C = light ? Math.min(0.2, b.C * 1.15) : b.C;
    return {
        tint: oklchHex(L, C, b.h),
        tint2: oklchHex(light ? L - 0.03 : Math.min(0.9, L + 0.02), C * 0.92, b.h + turn),
        tint3: light ? oklchHex(L - 0.08, Math.min(0.22, C * 1.2), b.h + turn / 2) : oklchHex(0.94, C * 0.4, b.h + turn / 2),
    };
}

export const DRIFT_PER_S = 0.15;

/** @param {number} d @param {number} level @param {number} dtMs @returns {number} */
export function drift(d, level, dtMs) {
    return ((Number(d) || 0) + Math.max(0, level) * DRIFT_PER_S * Math.max(0, dtMs) / 1000) % 1;
}

/** @param {RingBox | null | undefined} box @param {SeatRect | null | undefined} seat @returns {{ dx: number, top: boolean }} */
export function ribbonPlace(box, seat) {
    if (!box || !seat || seat.monitor !== box.monitor || !(seat.w > 0)) return { dx: 0, top: false };
    const cx = seat.x + seat.w / 2, cy = seat.y + seat.h / 2;
    const half = box.w / 2;
    return { dx: Math.max(-half, Math.min(half, cx - (box.x + half))), top: cy < box.y + box.h / 2 };
}

/**
 * @param {{ screens?: Record<string, { w?: unknown, h?: unknown, top?: unknown }> } | null | undefined} island
 * @param {string} monitor
 * @param {{ w: number, h: number } | null | undefined} screen
 * @returns {Rect | null}
 */
export function notchRect(island, monitor, screen) {
    const n = island && island.screens && island.screens[monitor];
    if (!n || !screen) return null;
    const w = Number(n.w) || 0, h = Number(n.h) || 0;
    return w > 0 && h > 0 ? { x: Math.round((screen.w - w) / 2), y: Number(n.top) || 0, w, h } : null;
}

export const PILL_GUESS = { w: 560, h: 96 };

export const PILL_LINE_H = 44;

export const SEEK_MS = 400;

/**
 * @param {SeatRect | null | undefined} seat
 * @param {string} monitor
 * @param {Rect | null | undefined} notch
 * @param {{ w: number, h: number } | null | undefined} screen
 * @returns {(Rect & { seated: boolean }) | null}
 */
export function pillRect(seat, monitor, notch, screen) {
    if (seat && seat.monitor === monitor && seat.w > 0 && seat.h > 0) return { x: seat.x, y: seat.y, w: seat.w, h: seat.h, seated: true };
    if (!screen) return null;
    const top = notch ? notch.y + notch.h : 0;
    return { x: Math.round((screen.w - PILL_GUESS.w) / 2), y: top, w: PILL_GUESS.w, h: PILL_GUESS.h, seated: false };
}

/**
 * @param {string} address
 * @param {(HyprClient | null | undefined)[] | null | undefined} clients
 * @param {(HyprMonitor | null | undefined)[] | null | undefined} monitors
 * @param {string} monitorName
 * @returns {Rect[]}
 */
export function others(address, clients, monitors, monitorName) {
    const m = (monitors || []).find(x => x && x.name === monitorName);
    if (!m) return [];
    return (clients || []).filter(/** @type {(c: HyprClient | null | undefined) => c is HyprClient} */ (c => !!c && c.address !== address && c.monitor === m.id && !!c.mapped && !c.hidden && onShow(c, m)))
        .map(c => ({ x: c.at[0] - m.x, y: c.at[1] - m.y, w: c.size[0], h: c.size[1] }));
}

/** @param {Rect} a @param {Rect} b @param {number} gap @returns {boolean} */
function meets(a, b, gap) {
    return a.x < b.x + b.w + gap && b.x < a.x + a.w + gap && a.y < b.y + b.h + gap && b.y < a.y + a.h + gap;
}

/**
 * @param {RingBox | null | undefined} box
 * @param {number} band
 * @param {{ w: number, h: number } | null | undefined} size
 * @param {(Rect | null | undefined)[] | null | undefined} keep
 * @param {number} gap
 * @returns {(Rect & { edge: string }) | null}
 */
export function tagSpot(box, band, size, keep, gap) {
    if (!box || !box.screen || !size || !(size.w > 0) || !(size.h > 0)) return null;
    const inset = Math.max(box.radius, gap * 2);
    if (box.w < size.w + inset * 2) return null;
    const top = Math.round(box.y + band / 2 - size.h);
    const bottom = Math.round(box.y + box.h - band / 2);
    const left = Math.round(box.x + inset), right = Math.round(box.x + box.w - inset - size.w);
    const spots = [{ x: right, y: top, edge: 'top' }];
    if (!box.inside) spots.push({ x: right, y: bottom, edge: 'bottom' });
    spots.push({ x: left, y: top, edge: 'top' });
    if (!box.inside) spots.push({ x: left, y: bottom, edge: 'bottom' });
    for (const p of spots) {
        const r = { x: p.x, y: p.y, w: size.w, h: size.h };
        if (r.x < 0 || r.y < 0 || r.x + r.w > box.screen.w || r.y + r.h > box.screen.h) continue;
        if ((keep || []).some(k => k && meets(r, k, gap))) continue;
        return Object.assign(r, { edge: p.edge });
    }
    return null;
}

/** @param {number[]} h0 @param {number[]} h1 @param {number} level @returns {{ h0: number[], h1: number[] }} */
export function shift(h0, h1, level) {
    return { h0: [level, h0[0], h0[1], h0[2]], h1: [h0[3], h1[0], h1[1], h1[2]] };
}

export const PILL_STYLES = ['island', 'field', 'words', 'ticker', 'status'];

export const PALETTE_KEYS = ['listening', 'writing', 'done', 'warn', 'bad'];

/** @param {Record<string, unknown> | null | undefined} p @returns {Record<string, string> | null} */
export function palette(p) {
    if (!p || typeof p !== 'object') return null;
    /** @type {Record<string, string>} */
    const out = {};
    for (const k of PALETTE_KEYS) {
        const v = String(p[k] || '').toLowerCase();
        if (/^#[0-9a-f]{6}$/.test(v)) out[k] = v;
    }
    return Object.keys(out).length === PALETTE_KEYS.length ? out : null;
}

/** @param {Record<string, unknown> | null | undefined} reaches @param {number} gap @returns {Record<string, number>} */
export function under(reaches, gap) {
    /** @type {Record<string, number>} */
    const out = {};
    for (const [name, y] of Object.entries(reaches || {})) {
        const v = Number(y);
        if (name && Number.isFinite(v) && v >= 0) out[name] = Math.round(v + (Number(gap) || 0));
    }
    return out;
}

export const TERMINAL = /(^|[-._])(kitty|ghostty|alacritty|foot|footclient|wezterm|konsole|xterm|terminal|terminator|tilix|rio|st)($|[-._])/i;

/** @type {Record<string, ComposerSpec>} */
export const COMPOSERS = {
    'com.t3tools.T3Code': { bottom: 16, h: 146, w: 918, pad: 32, charW: 7.5, line: 23, base: 2, grow: 154 },
};

export const FIELD_MOST = 0.6;
export const FIELD_WAIT_MS = 320;
export const FIELD_POLL_MS = 40;

/** @param {Rect} r @returns {boolean} */
function bounded(r) {
    return [r.x, r.y, r.w, r.h].every(Number.isFinite) && r.w > 0 && r.h > 0;
}

/** @param {ComposerSpec} app @param {number} w @param {number} [typed] @returns {number} */
function composerLines(app, w, typed) {
    const perLine = Math.max(1, Math.floor((w - app.pad) / app.charW));
    return Math.max(0, Math.ceil((Number(typed) || 0) / perLine) - 1);
}

/**
 * @param {RingBox | null | undefined} box
 * @param {FieldSeen | null | undefined} seen
 * @param {string} cls
 * @param {number} [typed]
 * @returns {FieldBox | null}
 */
export function fieldBox(box, seen, cls, typed) {
    const win = box && box.win;
    if (!win || box.full) return null;
    if (seen && seen.address === box.address && bounded(seen)) {
        const f = seen.frame && bounded({ x: 0, y: 0, w: seen.frame.w, h: seen.frame.h }) ? seen.frame : { w: win.w, h: win.h };
        if (f.w < win.w - 2 || f.h < win.h - 2) return null;
        const rx = win.x + seen.x - (f.w - win.w) / 2, ry = win.y + seen.y - (f.h - win.h) / 2;
        const known = COMPOSERS[cls];
        const grown = known ? Math.min(known.grow, composerLines(known, seen.w, typed) * known.line) : 0;
        const x0 = Math.max(win.x, rx), y0 = Math.max(win.y, ry - grown);
        const x1 = Math.min(win.x + win.w, rx + seen.w), y1 = Math.min(win.y + win.h, ry + seen.h);
        return x1 - x0 >= 8 && y1 - y0 >= 8 ? { x: Math.round(x0), y: Math.round(y0), w: Math.round(x1 - x0), h: Math.round(y1 - y0), from: 'field' } : null;
    }
    const app = COMPOSERS[cls];
    if (!app) return null;
    const w = Math.min(app.w, win.w - app.bottom * 2);
    const lines = Math.ceil((Number(typed) || 0) / Math.max(1, Math.floor((w - app.pad) / app.charW)));
    const h = Math.min(win.h - app.bottom * 2, app.h + Math.min(app.grow, Math.max(0, lines - app.base) * app.line));
    return w > 0 && h > 0 ? { x: Math.round(win.x + (win.w - w) / 2), y: win.y + win.h - app.bottom - h, w, h, from: 'app' } : null;
}

/** @param {RingBox | null | undefined} box @param {FieldSeen | null | undefined} seen @param {string} cls @param {number} sinceMs @returns {boolean} */
export function fieldWait(box, seen, cls, sinceMs) {
    if (!box || box.full || TERMINAL.test(cls || '') || COMPOSERS[cls]) return false;
    if (seen && seen.address === box.address) return false;
    return (Number(sinceMs) || 0) < FIELD_WAIT_MS;
}

/** @param {RingBox | null | undefined} box @param {FieldBox | null | undefined} field @param {{ h?: number, gap?: number } | null | undefined} pill @returns {"island" | "field" | "seam"} */
export function pillSeat(box, field, pill) {
    if (!box || !box.win || box.full) return 'island';
    const win = box.win, need = (pill && pill.h) || 0, gap = (pill && pill.gap) || 0;
    if (field && field.h < win.h * FIELD_MOST && field.y - need - gap * 2 >= win.y) return 'field';
    return 'seam';
}

/** @param {RingBox | null | undefined} box @param {FieldBox | null | undefined} field @returns {string} */
export function seatKey(box, field) {
    return box && box.win ? [box.address, box.monitor, box.full ? 'full' : '', box.win.x, box.win.y, box.win.w, box.win.h, field ? field.from : ''].join(' ') : '';
}

/**
 * @param {string} style
 * @param {number} textScale
 * @param {RingBox | null | undefined} box
 * @param {number} [stroke]
 * @param {{ tier?: { stiffness: number, damping: number }, still?: boolean } | null | undefined} [motion]
 * @param {Record<string, unknown> | null | undefined} [colours]
 * @param {{ hide?: boolean, contrast?: boolean, tag?: { monitor: string, x: number, y: number, w: number, h: number } } | null | undefined} [seen]
 * @param {{ field?: Rect | null, under?: Record<string, number>, away?: boolean, kind?: string, at?: number, wait?: boolean } | null | undefined} [seat]
 * @returns {PillWish}
 */
export function pillWish(style, textScale, box, stroke, motion, colours, seen, seat) {
    const field = seat && seat.field;
    /** @type {PillWishTarget | null} */
    const target = box && box.address && box.win
        ? { address: box.address, monitor: box.monitor, x: box.win.x, y: box.win.y, w: box.win.w, h: box.win.h,
            seam: box.inside ? null : box.y + box.h - (stroke || 0) / 2,
            top: box.y + (stroke || 0) / 2 } : null;
    if (target && field) target.field = { x: field.x, y: field.y, w: field.w, h: field.h };
    const tier = motion && motion.tier;
    /** @type {PillWish} */
    const wish = { style: PILL_STYLES.includes(style) ? style : 'island', textScale: Math.max(1, Math.min(2, Number(textScale) || 1)), target,
                   glide: tier ? { stiffness: tier.stiffness, damping: tier.damping } : null, still: !!(motion && motion.still) };
    const pal = palette(colours);
    if (pal) wish.palette = pal;
    if (seen && seen.hide) wish.hide = true;
    if (seen && seen.contrast) wish.contrast = true;
    if (seat && seat.under && Object.keys(seat.under).length) wish.under = seat.under;
    if (seat && seat.away && (!box || box.focused === false)) wish.away = true;
    if (seat && seat.kind) wish.seat = seat.kind;
    if (seat && seat.at && seat.at > 0) wish.at = seat.at;
    if (seat && seat.wait) wish.wait = true;
    if (seen && seen.tag) wish.tag = { monitor: seen.tag.monitor, x: seen.tag.x, y: seen.tag.y, w: seen.tag.w, h: seen.tag.h };
    return wish;
}

/** @param {string} style @param {boolean} inField @returns {boolean} */
export function captionWanted(style, inField) {
    return style === 'island' || style === 'words' || style === 'ticker' ? false : !inField;
}
