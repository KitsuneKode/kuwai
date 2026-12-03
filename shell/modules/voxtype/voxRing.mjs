export const FLOOR_DB = -72;
export const SPAN_DB = 18;

export function logical(m) {
    const s = m.scale || 1;
    const turned = (m.transform || 0) % 2 === 1;
    return { w: Math.round((turned ? m.height : m.width) / s), h: Math.round((turned ? m.width : m.height) / s) };
}

export function onShow(c, m) {
    const ws = (c.workspace || {}).name;
    if (!ws) return false;
    const special = (m.specialWorkspace || {}).name;
    return ws === (m.activeWorkspace || {}).name || (!!special && ws === special);
}

export function place(address, clients, monitors, look) {
    const c = (clients || []).find(x => x && x.address === address);
    const m = c && (monitors || []).find(x => x && x.id === c.monitor);
    if (!c || !m || !c.mapped || c.hidden || !onShow(c, m)) return null;
    const screen = logical(m);
    const win = { x: c.at[0] - m.x, y: c.at[1] - m.y, w: c.size[0], h: c.size[1] };
    const full = (c.fullscreen | 0) >= 2;
    const r = m.reserved || [0, 0, 0, 0];
    const out = look.border + look.gap + look.stroke;
    const room = !full && (c.fullscreen | 0) === 0
        && win.x - out >= r[0] && win.y - out >= r[1]
        && win.x + win.w + out <= screen.w - r[2] && win.y + win.h + out <= screen.h - r[3];
    const focused = (c.focusHistoryID | 0) === 0;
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

export function quiet() {
    return { noise: FLOOR_DB + SPAN_DB, top: FLOOR_DB + SPAN_DB * 2, glow: 0 };
}

export function loudness(s, peak, dtMs) {
    const was = s || quiet();
    const p = Math.max(0, Number(peak) || 0);
    const db = p > 0 ? Math.max(FLOOR_DB, 20 * Math.log10(p)) : FLOOR_DB;
    const dt = Math.max(0, dtMs) / 1000;
    const noise = p > 0 ? (db < was.noise ? db : Math.min(db, was.noise + 2 * dt)) : was.noise;
    const top = Math.max(db, was.top - 4 * dt, noise + SPAN_DB);
    return { noise, top, v: Math.max(0, Math.min(1, (db - noise) / (top - noise))) };
}

export function listen(s, peak, dtMs) {
    const was = s || quiet();
    const l = loudness(was, peak, dtMs);
    const glow = l.v > was.glow ? was.glow + (l.v - was.glow) * 0.6 : was.glow * 0.82 + l.v * 0.18;
    return { noise: l.noise, top: l.top, glow };
}

export const ATTACK_MS = 30;
export const RELEASE_MS = 180;
export const REST = 0.004;

export function breathe(s, peak, dtMs, attackMs, releaseMs) {
    const was = s || quiet();
    const l = loudness(was, peak, dtMs);
    const tau = l.v > was.glow ? (attackMs || ATTACK_MS) : (releaseMs || RELEASE_MS);
    const g = was.glow + (l.v - was.glow) * (1 - Math.exp(-Math.max(0, dtMs) / tau));
    return { noise: l.noise, top: l.top, glow: g < REST ? 0 : Math.min(1, g) };
}

export const TARGET_STYLES = ['ring', 'edge-glow', 'off'];

export const RING_KINDS = ['listening', 'writing', 'command', 'done', 'warn', 'private'];

export const RING_TONE = { listening: 'listening', writing: 'listening', command: 'writing', done: 'done', warn: 'warn', failed: 'bad' };

export function ringKind(phase, tone, privateTake) {
    if (!phase) return '';
    const command = phase === 'do-listening' || phase === 'do-working';
    const during = command || ['listening', 'quiet', 'muted', 'silent-mic', 'writing'].includes(phase);
    if (privateTake) return during ? 'private' : '';
    if (command) return 'command';
    if (during) return tone === 'warn' ? 'warn' : phase === 'writing' ? 'writing' : 'listening';
    return tone === 'done' && (phase === 'delivered' || phase === 'sent' || phase === 'did') ? 'done' : '';
}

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
export const EDGE_INSET = 12;
export const EDGE_ROOM_MIN = 5;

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
    for (const k of ['l', 't', 'r', 'b']) room[k] = Math.max(0, room[k]);
    const radius = box.full ? 0 : Math.max(0, (Number(look && look.rounding) || 0) + b);
    const tight = Object.values(room).some(v => v < EDGE_ROOM_MIN);
    return { x: x0, y: y0, w: x1 - x0, h: y1 - y0, radius, room, inner: (tight ? EDGE_INSET : 0) + Math.ceil(radius * 0.3) + 2 };
}

export function travel(phase, level, dtMs) {
    const v = Math.max(0, Math.min(1, Number(level) || 0));
    return ((Number(phase) || 0) + (0.4 + 1.4 * v) * Math.max(0, Number(dtMs) || 0) / 1000) % 1;
}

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

export function variantMix(variant, look) {
    const on = !!look && look.glowMax > 0;
    const aurora = on && variant === 'aurora' ? 1 : 0;
    return { wave: aurora || (on && variant === 'wave') ? 1 : 0, ribbon: on && variant === 'ribbon' ? 1 : 0,
             spectrum: on && variant === 'spectrum' ? 1 : 0, aurora };
}

export function companionLightness(l, light) {
    return light ? Math.min(Number(l) || 0, 0.55) : Number(l) || 0;
}

export const COMPANION_HUE = { listening: 0.09, command: -0.14, warn: 0.04, failed: 0.05 };

export function companionHue(kind, hue) {
    const off = COMPANION_HUE[kind] || 0;
    return ((Number(hue) || 0) + off + 1) % 1;
}

export const DRIFT_PER_S = 0.15;

export function drift(d, level, dtMs) {
    return ((Number(d) || 0) + Math.max(0, level) * DRIFT_PER_S * Math.max(0, dtMs) / 1000) % 1;
}

export function ribbonPlace(box, seat) {
    if (!box || !seat || seat.monitor !== box.monitor || !(seat.w > 0)) return { dx: 0, top: false };
    const cx = seat.x + seat.w / 2, cy = seat.y + seat.h / 2;
    const half = box.w / 2;
    return { dx: Math.max(-half, Math.min(half, cx - (box.x + half))), top: cy < box.y + box.h / 2 };
}

export function notchRect(island, monitor, screen) {
    const n = island && island.screens && island.screens[monitor];
    if (!n || !screen) return null;
    const w = Number(n.w) || 0, h = Number(n.h) || 0;
    return w > 0 && h > 0 ? { x: Math.round((screen.w - w) / 2), y: Number(n.top) || 0, w, h } : null;
}

export const PILL_GUESS = { w: 560, h: 96 };

export const PILL_LINE_H = 44;

export const SEEK_MS = 400;

export function pillRect(seat, monitor, notch, screen) {
    if (seat && seat.monitor === monitor && seat.w > 0 && seat.h > 0) return { x: seat.x, y: seat.y, w: seat.w, h: seat.h, seated: true };
    if (!screen) return null;
    const top = notch ? notch.y + notch.h : 0;
    return { x: Math.round((screen.w - PILL_GUESS.w) / 2), y: top, w: PILL_GUESS.w, h: PILL_GUESS.h, seated: false };
}

export function others(address, clients, monitors, monitorName) {
    const m = (monitors || []).find(x => x && x.name === monitorName);
    if (!m) return [];
    return (clients || []).filter(c => c && c.address !== address && c.monitor === m.id && c.mapped && !c.hidden && onShow(c, m))
        .map(c => ({ x: c.at[0] - m.x, y: c.at[1] - m.y, w: c.size[0], h: c.size[1] }));
}

function meets(a, b, gap) {
    return a.x < b.x + b.w + gap && b.x < a.x + a.w + gap && a.y < b.y + b.h + gap && b.y < a.y + a.h + gap;
}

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

export function shift(h0, h1, level) {
    return { h0: [level, h0[0], h0[1], h0[2]], h1: [h0[3], h1[0], h1[1], h1[2]] };
}

export const PILL_STYLES = ['island', 'field', 'words', 'ticker', 'status'];

export const PALETTE_KEYS = ['listening', 'writing', 'done', 'warn', 'bad'];

export function palette(p) {
    if (!p || typeof p !== 'object') return null;
    const out = {};
    for (const k of PALETTE_KEYS) {
        const v = String(p[k] || '').toLowerCase();
        if (/^#[0-9a-f]{6}$/.test(v)) out[k] = v;
    }
    return Object.keys(out).length === PALETTE_KEYS.length ? out : null;
}

export function under(reaches, gap) {
    const out = {};
    for (const [name, y] of Object.entries(reaches || {})) {
        const v = Number(y);
        if (name && Number.isFinite(v) && v >= 0) out[name] = Math.round(v + (Number(gap) || 0));
    }
    return out;
}

export const TERMINAL = /(^|[-._])(kitty|ghostty|alacritty|foot|footclient|wezterm|konsole|xterm|terminal|terminator|tilix|rio|st)($|[-._])/i;

export const COMPOSERS = {
    'com.t3tools.T3Code': { bottom: 16, h: 146, w: 918, pad: 32, charW: 7.5, line: 23, base: 2, grow: 154 },
};

export const FIELD_MOST = 0.6;
export const FIELD_WAIT_MS = 320;
export const FIELD_POLL_MS = 40;

function bounded(r) {
    return [r.x, r.y, r.w, r.h].every(Number.isFinite) && r.w > 0 && r.h > 0;
}

function composerLines(app, w, typed) {
    const perLine = Math.max(1, Math.floor((w - app.pad) / app.charW));
    return Math.max(0, Math.ceil((Number(typed) || 0) / perLine) - 1);
}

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

export function fieldWait(box, seen, cls, sinceMs) {
    if (!box || box.full || TERMINAL.test(cls || '') || COMPOSERS[cls]) return false;
    if (seen && seen.address === box.address) return false;
    return (Number(sinceMs) || 0) < FIELD_WAIT_MS;
}

export function pillSeat(box, field, pill) {
    if (!box || !box.win || box.full) return 'island';
    const win = box.win, need = (pill && pill.h) || 0, gap = (pill && pill.gap) || 0;
    if (field && field.h < win.h * FIELD_MOST && field.y - need - gap * 2 >= win.y) return 'field';
    return 'seam';
}

export function seatKey(box, field) {
    return box && box.win ? [box.address, box.monitor, box.full ? 'full' : '', box.win.x, box.win.y, box.win.w, box.win.h, field ? field.from : ''].join(' ') : '';
}

export function pillWish(style, textScale, box, stroke, motion, colours, seen, seat) {
    const field = seat && seat.field;
    const target = box && box.address && box.win
        ? { address: box.address, monitor: box.monitor, x: box.win.x, y: box.win.y, w: box.win.w, h: box.win.h,
            seam: box.inside ? null : box.y + box.h - (stroke || 0) / 2,
            top: box.y + (stroke || 0) / 2 } : null;
    if (target && field) target.field = { x: field.x, y: field.y, w: field.w, h: field.h };
    const tier = motion && motion.tier;
    const wish = { style: PILL_STYLES.includes(style) ? style : 'island', textScale: Math.max(1, Math.min(2, Number(textScale) || 1)), target,
                   glide: tier ? { stiffness: tier.stiffness, damping: tier.damping } : null, still: !!(motion && motion.still) };
    const pal = palette(colours);
    if (pal) wish.palette = pal;
    if (seen && seen.hide) wish.hide = true;
    if (seen && seen.contrast) wish.contrast = true;
    if (seat && seat.under && Object.keys(seat.under).length) wish.under = seat.under;
    if (seat && seat.away && (!box || box.focused === false)) wish.away = true;
    if (seat && seat.kind) wish.seat = seat.kind;
    if (seat && seat.at > 0) wish.at = seat.at;
    if (seat && seat.wait) wish.wait = true;
    if (seen && seen.tag) wish.tag = { monitor: seen.tag.monitor, x: seen.tag.x, y: seen.tag.y, w: seen.tag.w, h: seen.tag.h };
    return wish;
}

export function captionWanted(style, inField) {
    return style === 'island' || style === 'words' || style === 'ticker' ? false : !inField;
}
