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
    if (room)
        return { address, monitor: m.name, focused, win, inside: false, x: win.x - out, y: win.y - out, w: win.w + out * 2, h: win.h + out * 2, radius: look.rounding + out };
    if (full)
        return { address, monitor: m.name, focused, win: { x: 0, y: 0, w: screen.w, h: screen.h }, inside: true, x: 0, y: 0, w: screen.w, h: screen.h, radius: 0 };
    const b = look.border;
    const x0 = Math.max(0, win.x - b), y0 = Math.max(0, win.y - b);
    const x1 = Math.min(screen.w, win.x + win.w + b), y1 = Math.min(screen.h, win.y + win.h + b);
    return { address, monitor: m.name, focused, win, inside: true, x: x0, y: y0, w: Math.max(0, x1 - x0), h: Math.max(0, y1 - y0), radius: look.rounding + b };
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

export function breathe(s, peak, dtMs) {
    const was = s || quiet();
    const l = loudness(was, peak, dtMs);
    const tau = l.v > was.glow ? ATTACK_MS : RELEASE_MS;
    const g = was.glow + (l.v - was.glow) * (1 - Math.exp(-Math.max(0, dtMs) / tau));
    return { noise: l.noise, top: l.top, glow: g < REST ? 0 : Math.min(1, g) };
}

export const RING_KINDS = ['listening', 'writing', 'done', 'warn', 'private'];

export function ringKind(phase, tone, privateTake) {
    if (!phase) return '';
    const live = tone === 'listening' || tone === 'writing' || tone === 'warn';
    const during = ['listening', 'quiet', 'muted', 'silent-mic', 'writing', 'do-listening', 'do-working'].includes(phase);
    if (privateTake) return during ? 'private' : '';
    if (during && live) return tone;
    return tone === 'done' && (phase === 'delivered' || phase === 'sent' || phase === 'did') ? 'done' : '';
}

export function ringLook(kind, seen) {
    const s = seen || {};
    if (s.contrast) return { stroke: 3, alpha: 1, glowMax: 0, breathes: false };
    if (kind === 'private') return { stroke: 2, alpha: s.light ? 0.4 : 0.45, glowMax: 0, breathes: false };
    const live = !!s.hearing && !s.still && (kind === 'listening' || kind === 'writing' || kind === 'warn');
    return s.light ? { stroke: 3, alpha: 1, glowMax: live ? 0.3 : 0, breathes: live }
                   : { stroke: 2, alpha: 0.9, glowMax: live ? 0.45 : 0, breathes: live };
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

export function pillWish(style, textScale, box, stroke, motion, colours, seen, seat) {
    const target = box && box.address && box.win
        ? { address: box.address, monitor: box.monitor, x: box.win.x, y: box.win.y, w: box.win.w, h: box.win.h,
            seam: box.inside ? null : box.y + box.h - (stroke || 0) / 2 } : null;
    const tier = motion && motion.tier;
    const wish = { style: PILL_STYLES.includes(style) ? style : 'island', textScale: Math.max(1, Math.min(2, Number(textScale) || 1)), target,
                   glide: tier ? { stiffness: tier.stiffness, damping: tier.damping } : null, still: !!(motion && motion.still) };
    const pal = palette(colours);
    if (pal) wish.palette = pal;
    if (seen && seen.hide) wish.hide = true;
    if (seen && seen.contrast) wish.contrast = true;
    if (seat && seat.under && Object.keys(seat.under).length) wish.under = seat.under;
    if (seat && seat.away && box && box.focused === false) wish.away = true;
    return wish;
}

export function captionWanted(style, inField) {
    return style === 'island' || style === 'words' || style === 'ticker' ? false : !inField;
}
