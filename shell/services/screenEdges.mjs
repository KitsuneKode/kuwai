export const STRIP = 2;
export const INSET = 4;
export const NOTCH = 320;
const TOUCH = 1.5;

const right = s => s.x + s.width;
const bottom = s => s.y + s.height;
const clamp = (v, lo, hi) => Math.max(lo, Math.min(hi, v));

const SIDES = [
    { side: "left", along: "y", line: s => s.x, far: right, lo: s => s.y, hi: bottom, before: true },
    { side: "right", along: "y", line: right, far: s => s.x, lo: s => s.y, hi: bottom, before: false },
    { side: "top", along: "x", line: s => s.y, far: bottom, lo: s => s.x, hi: right, before: true },
    { side: "bottom", along: "x", line: bottom, far: s => s.y, lo: s => s.x, hi: right, before: false }
];

function usable(screens) {
    return (Array.isArray(screens) ? screens : []).filter(s => s && s.name && [s.x, s.y, s.width, s.height].every(Number.isFinite) && s.width > 0 && s.height > 0);
}

function beyond(def, from, other) {
    const gap = def.before ? def.line(from) - def.far(other) : def.far(other) - def.line(from);
    return gap >= -TOUCH && Math.min(def.hi(from), def.hi(other)) - Math.max(def.lo(from), def.lo(other)) >= 1 ? Math.max(0, gap) : -1;
}

function minus(spans, lo, hi) {
    const out = [];
    for (const [a, b] of spans) {
        if (hi <= a || lo >= b) { out.push([a, b]); continue; }
        if (lo > a) out.push([a, lo]);
        if (hi < b) out.push([hi, b]);
    }
    return out;
}

export function deadEdges(screens) {
    const all = usable(screens);
    const out = [];
    for (const from of all) {
        for (const def of SIDES) {
            const next = all.filter(o => o !== from && beyond(def, from, o) >= 0);
            if (!next.length) continue;
            let spans = [[def.lo(from), def.hi(from)]];
            for (const o of next) if (beyond(def, from, o) <= TOUCH) spans = minus(spans, def.lo(o), def.hi(o));
            if (def.side === "top") spans = minus(spans, from.x + (from.width - NOTCH) / 2, from.x + (from.width + NOTCH) / 2);
            for (const [a, b] of spans) {
                const lo = Math.ceil(a - 0.01), hi = Math.floor(b + 0.01);
                if (hi - lo < STRIP) continue;
                const edge = Math.round(def.before ? def.line(from) : def.line(from) - STRIP);
                const tall = def.along === "y";
                out.push({ screen: from.name, side: def.side, x: tall ? edge : lo, y: tall ? lo : edge, width: tall ? STRIP : hi - lo, height: tall ? hi - lo : STRIP });
            }
        }
    }
    return out;
}

export function landing(screens, edge, x, y) {
    const all = usable(screens);
    const from = edge && all.find(s => s.name === edge.screen);
    const def = edge && SIDES.find(d => d.side === edge.side);
    if (!from || !def || !Number.isFinite(x) || !Number.isFinite(y)) return null;
    let best = null, least = Infinity;
    for (const o of all) {
        if (o === from || beyond(def, from, o) < 0) continue;
        const inset = Math.min(INSET, o.width / 4, o.height / 4);
        const p = { screen: o.name, x: clamp(x, o.x + inset, right(o) - inset), y: clamp(y, o.y + inset, bottom(o) - inset) };
        const far = Math.hypot(p.x - x, p.y - y);
        if (far < least) { least = far; best = p; }
    }
    return best;
}
