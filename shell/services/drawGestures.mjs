import { rank } from "./shortcutMeta.mjs";

export const strokes = [
    { code: "U", arrows: "↑", name: "Up" },
    { code: "L", arrows: "←", name: "Left" },
    { code: "R", arrows: "→", name: "Right" },
    { code: "DL", arrows: "↓ ←", name: "Down, then left" },
    { code: "DR", arrows: "↓ →", name: "Down, then right" },
];

export function eligible(e) {
    return !!e && !e.fixed && /^[A-Z0-9_:+]{1,80}$/.test(e.aid) && !!e.text
        && !/\bhold\b/i.test(e.text);
}

export function action(e) {
    return eligible(e) ? { aid: e.aid, text: e.text, confirm: e.drawInstant !== true } : null;
}

export function choices(entries, query) {
    return rank(entries.filter(eligible), query);
}

export const threshold = 32;
export const home = 16;

export function begin(x, y) {
    return { path: [{ x, y }], departed: false, cancelled: false };
}

export function add(s, x, y) {
    if (s.cancelled || !Number.isFinite(x) || !Number.isFinite(y)) return;
    const p = s.path, a = p[0], b = p[p.length - 1];
    const distance = Math.hypot(x - a.x, y - a.y);
    if (distance >= threshold) s.departed = true;
    if (s.departed && distance <= home) s.cancelled = true;
    if (x === b.x && y === b.y) return;
    const prev = p[p.length - 2];
    if (prev && Math.hypot(x - prev.x, y - prev.y) < 4) p.pop();
    if (p.length >= 128) s.path = p.filter((_, i) => i % 2 === 0);
    s.path.push({ x, y });
}

function straight(points, start, end, axis, sign) {
    const cross = axis === "x" ? "y" : "x";
    const a = points[start], b = points[end];
    const len = sign * (b[axis] - a[axis]);
    const drift = b[cross] - a[cross];
    if (len < threshold || Math.abs(drift) > len * 0.4) return false;
    const slack = Math.max(9, Math.min(24, len * 0.16));
    let high = 0;
    for (let i = start + 1; i <= end; ++i) {
        const p = points[i], pos = sign * (p[axis] - a[axis]);
        if (pos < high - slack || Math.abs(p[cross] - a[cross] - drift * pos / len) > slack) return false;
        high = Math.max(high, pos);
    }
    return true;
}

export function recognize(s) {
    if (s.cancelled) return "cancel";
    if (!s.departed) return "";
    const p = s.path, last = p.length - 1, a = p[0], b = p[last];
    const sign = b.x > a.x ? 1 : -1;
    const side = sign > 0 ? "R" : "L";
    let corner = 0;
    for (let i = 1; i < last; ++i) {
        if (p[i].y - sign * p[i].x > p[corner].y - sign * p[corner].x) corner = i;
    }
    if (corner && straight(p, 0, corner, "y", 1) && straight(p, corner, last, "x", sign)) return "D" + side;
    if (straight(p, 0, last, "y", -1)) return "U";
    if (straight(p, 0, last, "y", 1)) return "D";
    if (straight(p, 0, last, "x", sign)) return side;
    return "?";
}
