const replies = new Map([
    ["open launcher", "What shall we open?"],
    ["open settings", "Settings are open."],
    ["show shortcuts", "Here are your shortcuts."],
    ["show system", "Here's your system."],
    ["show calendar", "Here's your calendar."],
    ["show displays", "Here are your displays."],
    ["open controls", "Here are your controls."],
    ["show sound", "Here are your sound controls."]
]);

export function speech(raw, now) {
    try {
        const data = JSON.parse(raw);
        const left = data.at_ms + 7000 - now;
        if (Number.isSafeInteger(data.at_ms) && left > 0 && left <= 7000 && replies.has(data.command))
            return { line: replies.get(data.command), at: data.at_ms, left };
    } catch (e) {}
    return null;
}

export function cue(phase, wake, ending, reply) {
    if (phase === "do-listening")
        return { pose: "listen", line: wake ? "Which panel?" : "I'm listening.", hint: wake ? "Try \"show displays\"" : "Release F10 when you're done" };
    if (phase === "do-working") return { pose: "think", line: "Let me think." };
    if (phase === "do-ask") {
        const question = ending && ending.verb === "wake" && Array.from(replies.keys()).find(cmd => cmd + "?" === String(ending.say).toLowerCase());
        if (question) return { pose: "ask", line: question[0].toUpperCase() + question.slice(1) + "?", open: true };
        return { pose: "ask", line: ending && ending.options && ending.options.length ? "Which one?" : "Can you check this?" };
    }
    if (reply && (phase === "" || phase === "did")) return { pose: "speak", line: reply.line };
    switch (phase) {
    case "did": return { pose: "done", line: "There you go." };
    case "do-status": return { pose: "done", line: "Here's the latest." };
    case "do-help": return { pose: "listen", line: "Try \"show calendar\"." };
    case "do-cancelled": return { pose: "rest", line: "I'll leave it." };
    case "do-miss": case "do-nothing": return { pose: "miss", line: "I missed that.", hint: "Hold F10 to try again" };
    case "do-failed": case "do-not": return { pose: phase === "do-failed" ? "failed" : "miss", line: "I couldn't do that." };
    default: return null;
    }
}

export function perch(screen, win, width, height, inset, otherSide) {
    const valid = win && !win.hidden && win.at && win.size && win.at.length === 2 && win.size.length === 2
        && win.at.every(Number.isFinite) && win.size.every(n => Number.isFinite(n) && n > 0);
    const x = valid ? win.at[0] - screen.x : 0;
    const y = valid ? win.at[1] - screen.y : 0;
    const w = valid ? win.size[0] : screen.width;
    const h = valid ? win.size[1] : screen.height;
    const outside = x + w + width + inset <= screen.width;
    const left = x >= width + inset;
    const nearRight = outside ? x + w : left ? x - width : x + w - width - inset;
    const nearLeft = left && !outside ? x + w - width : x + inset;
    const clamp = (v, max) => Math.round(Math.max(0, Math.min(v, max)));
    return { x: clamp(otherSide ? nearLeft : nearRight, screen.width - width),
             y: clamp(y + h - height - inset, screen.height - height - inset) };
}

export function travel(from, to, width, height) {
    if (Math.abs(from.x - to.x) + Math.abs(from.y - to.y) < 1) return null;
    const x = Math.floor(Math.min(from.x, to.x));
    const y = Math.floor(Math.min(from.y, to.y));
    return { x, y, width: Math.ceil(Math.max(from.x, to.x) - x + width), height: Math.ceil(Math.max(from.y, to.y) - y + height),
             from: { x: from.x - x, y: from.y - y }, to: { x: to.x - x, y: to.y - y } };
}

export const DOCK_STATES = ["open", "fold", "gone"];

export function dock(screen, sprite, o) {
    const W = Math.max(0, Number(screen && screen.width) || 0);
    const H = Math.max(0, Number(screen && screen.height) || 0);
    const inset = Math.max(0, Number(o.inset) || 0);
    const gap = Math.max(0, Number(o.gap) || 0);
    const box = r => ({ x: Math.round(r.x), y: Math.round(r.y), w: Math.max(0, Math.round(r.w)), h: Math.max(0, Math.round(r.h)) });
    const left = box({ x: inset, y: inset, w: sprite.x - gap - inset, h: H - 2 * inset });
    const rightX = sprite.x + sprite.w + gap;
    const right = box({ x: rightX, y: inset, w: W - inset - rightX, h: H - 2 * inset });
    const belowY = sprite.y + sprite.h + gap;
    const below = box({ x: inset, y: belowY, w: W - 2 * inset, h: H - inset - belowY });
    const sides = o.prefer === "right" ? [["right", right], ["left", left]] : [["left", left], ["right", right]];
    const fit = sides.find(s => s[1].w >= o.minW && s[1].h > 0)
        || (below.w >= o.minW && below.h >= o.minH ? ["below", below] : sides.slice().sort((a, b) => b[1].w - a[1].w)[0]);
    return {
        anchor: { x: Math.round(sprite.x + sprite.w / 2), y: Math.round(sprite.y + sprite.h / 2) },
        side: fit[0], room: fit[1], maxW: Math.max(0, Math.min(Math.round(o.maxW), fit[1].w))
    };
}

export function dockWish(turn, seq, state, monitor, at) {
    if (!turn || DOCK_STATES.indexOf(state) < 0 || !monitor) return null;
    const w = { v: 1, turn: String(turn), seq: seq, state: state, monitor: String(monitor) };
    if (state === "gone" || !at) return w;
    return Object.assign(w, { anchor: at.anchor, side: at.side, room: at.room, maxW: at.maxW });
}

export function folded(raw, seq) {
    try {
        const s = JSON.parse(raw);
        return !!s && s.docks === 1 && s.kuu_seq === seq && s.state === "folded";
    } catch (e) {
        return false;
    }
}
