import { expect, test } from "bun:test";
import { cue, perch, speech, travel } from "../../shell/modules/voxtype/companion.mjs";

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
