import { describe, expect, test } from "bun:test";
import {
    KINDS, NEEDS, RUNNING, AMBIENT, byNeed, held, neighbour, sync, wrap, step, offset, band, release,
    windowStart, letGo, spaceDoes, nameOf, iconOf, TAP_MS, SETTLE_MS, endingOf, facesOf, nth, outcomeOf, unanswered,
} from "../../shell/services/liveThings.mjs";

const ids = list => list.map(t => t.id);

describe("order", () => {
    test("what needs you, then what runs, then the rest", () => {
        const got = byNeed([
            { id: "caffeine", kind: "caffeine" }, { id: "music", kind: "music" }, { id: "limits", kind: "limits" },
            { id: "ask:a", kind: "ask" }, { id: "timer:1", kind: "timer" }, { id: "sys", kind: "sys", tier: NEEDS },
        ]);
        expect(ids(got)).toEqual(["ask:a", "sys", "timer:1", "music", "limits", "caffeine"]);
    });
    test("a paused song is ambient, and the older of two alike comes first", () => {
        expect(ids(byNeed([{ id: "music", kind: "music", tier: AMBIENT }, { id: "updates", kind: "updates", tier: RUNNING }]))).toEqual(["updates", "music"]);
        expect(ids(byNeed([{ id: "ask:b", kind: "ask", at: 20 }, { id: "ask:a", kind: "ask", at: 10 }]))).toEqual(["ask:a", "ask:b"]);
    });
    test("every kind has a name and an icon", () => {
        for (const k of Object.keys(KINDS)) { expect(nameOf(k)).not.toBe(""); expect(iconOf(k)).not.toBe(""); }
        expect(nameOf("unknown")).toBe("");
    });
});

describe("stability while the layer is open", () => {
    test("a new need goes to the end, never in front", () => {
        expect(held(["timer", "music"], ["ask", "timer", "music"])).toEqual(["timer", "music", "ask"]);
    });
    test("a change of urgency moves nothing", () => {
        expect(held(["timer", "music", "agents"], ["agents", "music", "timer"])).toEqual(["timer", "music", "agents"]);
    });
    test("what ends elsewhere goes; what ends under you stays until it has said so", () => {
        const row = { keys: ["a", "b", "c"], at: "b", ended: false };
        expect(sync(row, ["b", "c"])).toEqual({ keys: ["b", "c"], at: "b", ended: false });
        expect(sync(row, ["a", "c"])).toEqual({ keys: ["a", "b", "c"], at: "b", ended: true });
        expect(sync(row, ["a", "c", "d"]).keys).toEqual(["a", "b", "c", "d"]);
    });
    test("then the next one takes its place, or the one before at the end", () => {
        expect(neighbour(["a", "b", "c"], ["a", "c"], "b")).toBe("c");
        expect(neighbour(["a", "b", "c"], ["a", "b"], "c")).toBe("b");
        expect(neighbour(["a", "b"], ["a", "b"], "b")).toBe("b");
        expect(neighbour(["a"], [], "a")).toBe("");
    });
    test("what is sliding away keeps its place until it is out of sight", () => {
        const row = { keys: ["a", "b", "c"], at: "c", ended: false };
        expect(sync(row, ["a", "c"], "b").keys).toEqual(["a", "b", "c"]);
        expect(sync(row, ["a", "c"]).keys).toEqual(["a", "c"]);
    });
    test("a thing that comes back while it says goodbye is not ended", () => {
        const gone = sync({ keys: ["a", "b"], at: "a", ended: false }, ["b"]);
        expect(gone.ended).toBe(true);
        expect(sync(gone, ["a", "b"])).toEqual({ keys: ["a", "b"], at: "a", ended: false });
    });
});

describe("moving", () => {
    test("the layer's own key goes round, the arrows stop with a bump", () => {
        expect(step(2, 3, 1, true)).toEqual({ turn: 3, bump: 0 });
        expect(wrap(3, 3)).toBe(0);
        expect(step(2, 3, 1, false)).toEqual({ turn: 2, bump: 1 });
        expect(step(0, 3, -1, false)).toEqual({ turn: 0, bump: -1 });
        expect(step(0, 1, 1, true)).toEqual({ turn: 0, bump: 0 });
    });
    test("round the end the next one still comes from the side you move to", () => {
        expect(offset(0, 2, 3, true)).toBe(1);
        expect(offset(0, 2.5, 3, true)).toBe(0.5);
        expect(offset(2, -0.5, 3, true)).toBe(-0.5);
        expect(offset(0, 2, 3, false)).toBe(-2);
    });
    test("two things never swap sides on the way", () => {
        for (let p = 0; p < 1; p += 0.1) expect(offset(1, p, 2, true)).toBeCloseTo(1 - p, 6);
    });
});

describe("the finger", () => {
    const base = { from: 1, n: 4, far: 0.1, flick: 1 };
    test("follows one to one inside, and gives at the ends", () => {
        expect(band(1.37, 4)).toBe(1.37);
        expect(band(-0.2, 4)).toBeLessThan(0);
        expect(band(-0.2, 4)).toBeGreaterThan(-0.2);
        expect(band(30, 4)).toBeLessThan(3.5);
    });
    test("a short drag goes back, a longer one or a flick goes on", () => {
        expect(release({ ...base, pos: 1.05, v: 0 })).toBe(1);
        expect(release({ ...base, pos: 1.2, v: 0 })).toBe(2);
        expect(release({ ...base, pos: 0.8, v: 0 })).toBe(0);
        expect(release({ ...base, pos: 1.02, v: 2 })).toBe(2);
    });
    test("a flick back on the way turns round", () => {
        expect(release({ ...base, pos: 1.6, v: -2 })).toBe(1);
        expect(release({ ...base, pos: 1.4, v: 0 })).toBe(2);
    });
    test("caught half way it carries on from there, never past the end", () => {
        expect(release({ ...base, from: 1.5, pos: 1.62, v: 0 })).toBe(2);
        expect(release({ ...base, from: 3, pos: 3.2, v: 3 })).toBe(3);
        expect(release({ ...base, from: 0, pos: -0.2, v: -3 })).toBe(0);
    });
});

describe("letting go and Space", () => {
    test("a tap keeps the layer, a hold opens what is under it", () => {
        expect(letGo({ open: true, heldMs: TAP_MS - 1, acted: false, canOpen: true })).toBe("");
        expect(letGo({ open: true, heldMs: TAP_MS, acted: false, canOpen: true })).toBe("open");
        expect(letGo({ open: true, heldMs: 900, acted: true, canOpen: true })).toBe("");
        expect(letGo({ open: false, heldMs: 900, acted: false, canOpen: true })).toBe("");
    });
    test("letting go never stops a recording: it has nothing to open", () => {
        expect(KINDS.rec.open).toBe("");
        expect(letGo({ open: true, heldMs: 900, acted: false, canOpen: false })).toBe("close");
    });
    const space = { repeat: false, sinceOpenMs: 1000, sinceMoveMs: 1000, ask: false, canAllow: false, word: "Pause" };
    test("a stray Space does nothing: just opened, repeating, or nothing to do", () => {
        expect(spaceDoes(space)).toBe("act");
        expect(spaceDoes({ ...space, sinceOpenMs: SETTLE_MS - 1 })).toBe("");
        expect(spaceDoes({ ...space, sinceMoveMs: 10 })).toBe("");
        expect(spaceDoes({ ...space, repeat: true })).toBe("");
        expect(spaceDoes({ ...space, word: "" })).toBe("");
    });
    test("allowing is always held, and only when all of it can be read", () => {
        expect(spaceDoes({ ...space, ask: true, canAllow: true })).toBe("hold");
        expect(spaceDoes({ ...space, ask: true, canAllow: false })).toBe("");
    });
});

test("the marks keep the current one in sight", () => {
    expect(windowStart(5, 4, 7)).toBe(0);
    expect(windowStart(12, 0, 7)).toBe(0);
    expect(windowStart(12, 6, 7)).toBe(3);
    expect(windowStart(12, 11, 7)).toBe(5);
});

describe("how it ended", () => {
    test("green only with proof: rang, saved, allowed, typed, updated", () => {
        const got = [["timer", { rang: true }], ["rec", { saved: true }], ["ask", { answer: "allow" }], ["vox", { said: "Typed into Notes", tone: "done" }], ["updates", { ran: true, ok: true }], ["updates", { none: true }]];
        expect(got.map(([k, f]) => endingOf(k, f).word)).toEqual(["Time’s up", "Saved", "Allowed", "Typed into Notes", "Updated", "Up to date"]);
        for (const [k, f] of got) expect(endingOf(k, f)).toMatchObject({ tone: "done", icon: "check-circle", stays: true });
        for (const k of Object.keys(KINDS)) expect(endingOf(k).tone).toBe("");
    });
    test("what went wrong says so, and stays as long", () => {
        expect(endingOf("updates", { ran: true, ok: false })).toMatchObject({ word: "Didn’t finish", tone: "bad", icon: "warning-circle", stays: true });
        expect(endingOf("vox", { said: "Couldn’t write that out", tone: "bad" })).toMatchObject({ tone: "bad", stays: true });
    });
    test("what you stopped is calm and brief, and every kind has its own word", () => {
        expect(endingOf("timer")).toMatchObject({ word: "Cancelled", tone: "", stays: false });
        expect(endingOf("ask", { answer: "deny" })).toMatchObject({ word: "Denied", tone: "" });
        for (const k of Object.keys(KINDS)) expect(endingOf(k).word).not.toBe("");
        expect(endingOf("unknown").word).toBe("Ended");
    });
    test("a passing title makes way for the name; a chosen one stays", () => {
        expect(endingOf("rec", { saved: true }).title).toBe("Recording");
        expect(endingOf("updates", { ran: true, ok: true }).title).toBe("Updates");
        expect(endingOf("timer", { rang: true }).title).toBe("");
    });
    test("a recording waits for its file before the layer moves on", () => expect(endingOf("rec").stays).toBe(true));
});

test("a button knows every word it can say, so it never changes width", () => {
    expect(facesOf("Copy")).toContain("Copied");
    expect(facesOf("Checking")).toEqual(facesOf("Check again"));
    expect(facesOf("Stop")).toEqual(["Stop"]);
});

describe("a button that did nothing", () => {
    const pause = { id: "music", kind: "music", word: "Pause" };
    test("its word changes when it worked, or the thing goes", () => {
        expect(outcomeOf(pause, { act: { word: "Play" } })).toBe("done");
        expect(outcomeOf(pause, null)).toBe("done");
        expect(outcomeOf(null, { act: { word: "Pause" } })).toBe("");
    });
    test("the same word means nothing happened", () => expect(outcomeOf(pause, { act: { word: "Pause" } })).toBe("same"));
    test("work under way is neither", () => {
        expect(outcomeOf({ id: "limits", kind: "limits", word: "Refresh" }, { act: { word: "Refreshing", busy: true } })).toBe("wait");
        expect(outcomeOf({ id: "rec", kind: "rec", word: "Stop" }, { act: null })).toBe("wait");
        expect(outcomeOf({ id: "vox", kind: "vox", word: "Finish" }, { act: null })).toBe("done");
    });
    test("only what can fail has words for it, in plain language", () => {
        for (const k of ["music", "rec", "meet", "vox", "shazam", "limits"]) expect(unanswered(k)).toMatch(/^[A-Z][^.]+$/);
        for (const k of ["timer", "calc", "caffeine", "min", "agents", "unknown"]) expect(unanswered(k)).toBe("");
    });
});

test("a number goes to that thing, and past the end to none", () => {
    expect([nth(["a", "b"], 1), nth(["a", "b"], 2), nth(["a", "b"], 3)]).toEqual(["a", "b", ""]);
});
