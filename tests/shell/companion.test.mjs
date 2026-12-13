import { expect, test } from "bun:test";
import { cue, perch, speech } from "../../shell/modules/voxtype/companion.mjs";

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
