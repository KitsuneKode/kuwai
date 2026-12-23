import { expect, test } from "bun:test";
import { readFileSync } from "node:fs";
import { cue, dock, dockWish, folded, perch, speech, travel } from "../../shell/modules/voxtype/companion.mjs";
import { pillWish } from "../../shell/modules/voxtype/voxRing.mjs";

const source = name => readFileSync(new URL("../../shell/modules/voxtype/" + name, import.meta.url), "utf8");

test("Kuu's card is the sprite alone: the pill docked beside it carries every word and button", () => {
    const card = source("CompanionCard.qml").replace(/\/\/.*$/gm, "");
    for (const banned of [/\bLabel\s*\{/, /\bText\s*\{/, /\bTextEdit\s*\{/, /Button\s*\{/, /GlassCard\s*\{/, /cue\.line/, /cue\.hint/, /\btext\s*:/])
        expect(card).not.toMatch(banned);
    expect(card).toContain("KuuBowl {");
    expect(card).toContain("acceptedButtons: Qt.RightButton");
    expect(card).toContain("card.scoot()");
});

test("the dock wish names the medallion and the room beside it on Kuu's own monitor", () => {
    const screen = { width: 1536, height: 960 };
    const sprite = { x: 1200, y: 700, w: 124, h: 124 };
    const o = { inset: 16, gap: 8, minW: 200, minH: 72, maxW: 420, prefer: "left" };
    const at = dock(screen, sprite, o);
    expect(at.anchor).toEqual({ x: 1262, y: 762 });
    expect(at.side).toBe("left");
    expect(at.room).toEqual({ x: 16, y: 16, w: 1176, h: 928 });
    expect(at.maxW).toBe(420);
    expect(dock(screen, sprite, { ...o, prefer: "right" }).side).toBe("left");
    const edge = dock(screen, { x: 20, y: 400, w: 124, h: 124 }, o);
    expect(edge.side).toBe("right");
    expect(edge.room.x).toBe(152);
    const narrow = dock({ width: 400, height: 960 }, { x: 140, y: 100, w: 124, h: 124 }, o);
    expect(narrow.side).toBe("below");
    expect(narrow.maxW).toBeLessThanOrEqual(narrow.room.w);
    const w = dockWish("t_1", 3, "open", "DP-1", at);
    expect(w).toEqual({ v: 1, turn: "t_1", seq: 3, state: "open", monitor: "DP-1", anchor: at.anchor, side: "left", room: at.room, maxW: 420 });
    expect(dockWish("t_1", 4, "gone", "DP-1", at)).toEqual({ v: 1, turn: "t_1", seq: 4, state: "gone", monitor: "DP-1" });
    expect(dockWish("", 4, "open", "DP-1", at)).toBeNull();
    expect(dockWish("t_1", 4, "wander", "DP-1", at)).toBeNull();
});

test("seat kuu goes into the existing wish only while Kuu is out; gone hands the pill back its seat", () => {
    const at = dock({ width: 1536, height: 960 }, { x: 1200, y: 700, w: 124, h: 124 }, { inset: 16, gap: 8, minW: 200, minH: 72, maxW: 420 });
    const open = pillWish("ticker", 1, null, 3, null, null, null, { kind: "seam", kuu: dockWish("t_1", 1, "open", "DP-1", at) });
    expect(open.seat).toBe("kuu");
    expect(open.kuu.anchor).toEqual(at.anchor);
    expect(open.style).toBe("ticker");
    const fold = pillWish("ticker", 1, null, 3, null, null, null, { kind: "seam", kuu: dockWish("t_1", 2, "fold", "DP-1", null) });
    expect(fold.seat).toBe("kuu");
    expect(fold.kuu.state).toBe("fold");
    const gone = pillWish("ticker", 1, null, 3, null, null, null, { kind: "seam", kuu: dockWish("t_1", 3, "gone", "DP-1", null) });
    expect(gone.seat).toBe("seam");
    expect(gone.kuu.state).toBe("gone");
    expect(pillWish("ticker", 1, null, 3, null, null, null, { kind: "seam" }).kuu).toBeUndefined();
    expect(pillWish("ticker", 1, null, 3, null, null, null, { kind: "seam", kuu: { v: 2, state: "open" } }).seat).toBe("seam");
});

test("Kuu hops only once the pill says it folded for this very fold", () => {
    expect(folded(JSON.stringify({ monitor: "DP-1", x: 1, y: 2, w: 3, h: 4, docks: 1, kuu_seq: 5, state: "folded" }), 5)).toBe(true);
    expect(folded(JSON.stringify({ docks: 1, kuu_seq: 4, state: "folded" }), 5)).toBe(false);
    expect(folded(JSON.stringify({ docks: 1, kuu_seq: 5, state: "open" }), 5)).toBe(false);
    expect(folded(JSON.stringify({ kuu_seq: 5, state: "folded" }), 5)).toBe(false);
    expect(folded("{", 5)).toBe(false);
});

test("the companion writes no wish of its own and keeps the hop handshake bounded", () => {
    const qml = source("VoiceCompanion.qml");
    expect(qml).not.toContain("voxtype-pill.json");
    expect(qml).toContain("interval: Theme.exitMs + Theme.handoffMs");
    expect(qml).toContain('target: "companion"');
    expect(qml).not.toContain("onReview");
});

test("Kuu never repeats dictation, agent messages or untrusted prompts", () => {
    const privateCard = { verb: "tell", say: "SECRET", heard: "SECRET", what: "SECRET", options: [{ say: "SECRET" }] };
    for (const phase of ["do-listening", "do-working", "did", "do-help", "do-status", "do-failed", "do-miss", "do-ask"]) {
        const shown = cue(phase, false, privateCard, null);
        expect(JSON.stringify(shown)).not.toContain("SECRET");
        expect(shown.open).toBeUndefined();
    }
    for (const phase of ["", "listening", "writing", "delivered", "clipboard", "pressed"])
        expect(cue(phase, false, privateCard, null)).toBeNull();
});

test("Open is exclusive to exact wake questions; all other decisions go to review", () => {
    const wake = { verb: "wake", say: "Show displays?" };
    expect(cue("do-ask", false, wake).open).toBe(true);
    expect(cue("do-ask", false, { ...wake, verb: "allow" }).open).toBeUndefined();
    expect(cue("do-ask", false, { ...wake, say: "Show displays? Send?" }).open).toBeUndefined();
});

test("playback expires, cannot carry free text and cannot replace a new turn", () => {
    const make = (command, at_ms = 1000) => speech(JSON.stringify({ command, at_ms }), 1100);
    const reply = make("show sound");
    expect(reply.left).toBe(6900);
    expect(cue("did", false, null, reply).pose).toBe("speak");
    expect(cue("do-listening", true, null, reply).pose).toBe("listen");
    expect(make("open terminal")).toBeNull();
    expect(make("show sound", -9000)).toBeNull();
    expect(make("show sound", 2000)).toBeNull();
    expect(speech("{", 1000)).toBeNull();
});

test("a perch is output-local, fits a narrow monitor and can switch sides", () => {
    const screen = { x: -1536, y: 300, width: 1536, height: 960 };
    const window = { at: [-1520, 400], size: [700, 500] };
    expect(perch(screen, window, 372, 172, 16, false)).toEqual({ x: 716, y: 412 });
    expect(perch(screen, window, 372, 172, 16, true).x).toBe(32);
    for (const win of [null, { ...window, hidden: true }, { at: [-1999, 5555], size: [900, 800] }]) {
        const at = perch(screen, win, 640, 204, 16, false);
        expect(at.x >= 0 && at.x + 640 <= screen.width).toBe(true);
        expect(at.y >= 0 && at.y + 204 <= screen.height).toBe(true);
    }
});

test("a move keeps the window still: one box covers the whole path, the card flies inside it", () => {
    expect(travel({ x: 716, y: 412 }, { x: 716.4, y: 412.3 }, 372, 172)).toBeNull();
    const left = travel({ x: 716, y: 412 }, { x: 32, y: 300 }, 372, 172);
    expect(left).toEqual({ x: 32, y: 300, width: 1056, height: 284, from: { x: 684, y: 112 }, to: { x: 0, y: 0 } });
    const back = travel({ x: 32, y: 300 }, { x: 716, y: 412 }, 372, 172);
    expect([back.x, back.y, back.width, back.height]).toEqual([32, 300, 1056, 284]);
    expect(back.from).toEqual({ x: 0, y: 0 });
    expect(back.to).toEqual({ x: 684, y: 112 });
    const caught = travel({ x: 400.6, y: 350.2 }, { x: 716, y: 412 }, 372, 172);
    expect(Number.isInteger(caught.x) && Number.isInteger(caught.y)).toBe(true);
    expect(caught.x + caught.from.x).toBeCloseTo(400.6);
    expect(caught.x + caught.to.x).toBe(716);
    expect(caught.x + caught.width).toBeGreaterThanOrEqual(716 + 372);
    expect(caught.y + caught.height).toBeGreaterThanOrEqual(412 + 172);
});
