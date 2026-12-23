import { place } from "../../services/voxRing.mjs";

export const TTL_MS = 4000;
export const TARGET_OUTSET = 12;
export const TARGET_RADIUS = 12;

const EPS = 1e-6;
const SNAP_EPS = 1e-4;

function tuple4(v) {
    if (!Array.isArray(v) || v.length !== 4) return null;
    for (let i = 0; i < 4; i++)
        if (typeof v[i] !== "number" || !Number.isFinite(v[i])) return null;
    return [v[0], v[1], v[2], v[3]];
}

function subTarget(p) {
    if (p.rect === undefined && p.frame === undefined)
        return { kind: "window" };
    const rect = tuple4(p.rect);
    const frame = tuple4(p.frame);
    if (!rect || !frame) return null;
    const [rx, ry, rw, rh] = rect;
    const [, , fw, fh] = frame;
    if (!(fw > 0 && fh > 0 && rw > 0 && rh > 0)) return null;
    if (rx < 0 || ry < 0 || rx + rw > fw + EPS || ry + rh > fh + EPS) return null;
    return { kind: "target", rect, frame };
}

function snapFloor(v, scale) {
    return Math.floor(v * scale + SNAP_EPS) / scale;
}

function snapCeil(v, scale) {
    return Math.ceil(v * scale - SNAP_EPS) / scale;
}

export function request(raw, now) {
    try {
        const p = JSON.parse(raw);
        if (!p || typeof p !== "object" || Array.isArray(p) || typeof now !== "number" || !Number.isFinite(now))
            return null;
        const age = now - p.at_ms;
        if (!(Number.isSafeInteger(p.at_ms) && age >= 0 && age < TTL_MS
                && typeof p.address === "string" && /^0x[0-9a-f]{1,16}$/.test(p.address)
                && Number.isSafeInteger(p.pid) && p.pid > 0
                && typeof p.monitor === "string" && p.monitor.length > 0
                && Number.isSafeInteger(p.workspace) && p.workspace > 0))
            return null;
        const sub = subTarget(p);
        if (!sub) return null;
        const out = {
            at_ms: p.at_ms,
            address: p.address,
            pid: p.pid,
            monitor: p.monitor,
            workspace: p.workspace,
            remaining: TTL_MS - age,
        };
        if (sub.kind === "target") {
            out.rect = sub.rect;
            out.frame = sub.frame;
        }
        return out;
    } catch (e) {}
    return null;
}

export function locate(p, clients, monitors, rounding, opts) {
    if (!p || !Array.isArray(clients) || !Array.isArray(monitors)) return null;
    const sub = subTarget(p);
    if (!sub) return null;
    const c = clients.find(x => x && x.address === p.address);
    if (!c || c.pid !== p.pid || c.workspace?.id !== p.workspace
            || ![c.at, c.size].every(a => a && a.length === 2 && Number.isFinite(a[0]) && Number.isFinite(a[1]))
            || !(c.size[0] > 0 && c.size[1] > 0))
        return null;
    const m = monitors.find(x => x && x.id === c.monitor);
    if (!m || m.disabled || m.name !== p.monitor || !Number.isFinite(m.x) || !Number.isFinite(m.y))
        return null;
    const box = place(p.address, [c], [m], { border: 0, rounding, stroke: 0, gap: 0 });
    if (!box || box.monitor !== p.monitor || !(box.w > 0 && box.h > 0)) return null;
    if (sub.kind === "window")
        return Object.assign({}, box, { mode: "window" });

    if (c.focusHistoryID !== 0 || m.focused === false) return null;
    if (clients.some(x => x && x.address !== p.address && x.focusHistoryID === 0)) return null;
    if (opts && typeof opts.active === "string" && opts.active.length > 0 && opts.active !== p.address)
        return null;

    const [fx, fy, fw, fh] = sub.frame;
    if (c.at[0] !== fx || c.at[1] !== fy || c.size[0] !== fw || c.size[1] !== fh)
        return null;

    const [rx, ry, rw, rh] = sub.rect;
    const tx = c.at[0] - m.x + rx;
    const ty = c.at[1] - m.y + ry;
    if (!(box.screen.w > 0 && box.screen.h > 0)) return null;
    if (tx < -EPS || ty < -EPS || tx + rw > box.screen.w + EPS || ty + rh > box.screen.h + EPS)
        return null;

    const cx = Math.max(0, tx);
    const cy = Math.max(0, ty);
    const cw = Math.min(rw, box.screen.w - cx);
    const ch = Math.min(rh, box.screen.h - cy);
    if (!(cw > 0 && ch > 0)) return null;
    const cx1 = cx + cw;
    const cy1 = cy + ch;

    const scale = typeof m.scale === "number" && Number.isFinite(m.scale) && m.scale > 0 ? m.scale : 1;
    const outset = opts && typeof opts.outset === "number" && Number.isFinite(opts.outset) && opts.outset >= 0
        ? opts.outset : TARGET_OUTSET;
    const targetRadius = opts && typeof opts.targetRounding === "number" && Number.isFinite(opts.targetRounding) && opts.targetRounding >= 0
        ? opts.targetRounding : TARGET_RADIUS;

    const x0 = Math.max(0, snapFloor(cx - outset, scale));
    const y0 = Math.max(0, snapFloor(cy - outset, scale));
    const x1 = Math.min(box.screen.w, snapCeil(cx1 + outset, scale));
    const y1 = Math.min(box.screen.h, snapCeil(cy1 + outset, scale));
    const w = x1 - x0;
    const h = y1 - y0;
    if (!(w > 0 && h > 0)) return null;

    const room = Math.min(cx - x0, cy - y0, x1 - cx1, y1 - cy1);
    const tight = room < Math.max(0, outset - 3);
    const radius = Math.min(targetRadius, w / 2, h / 2);

    return Object.assign({}, box, {
        mode: "target",
        scale,
        outset,
        tight,
        target: { x: cx, y: cy, w: cw, h: ch },
        x: x0,
        y: y0,
        w,
        h,
        radius,
    });
}
