import { describe, expect, test } from "bun:test";
import * as M from "../../shell/components/mayu.mjs";
import * as S from "../../shell/components/mayuShape.mjs";

const NOON = new Date(2026, 11, 23, 12).getTime(), MIN = 60000;
const run = (b, secs, world) => { for (let i = 0; i < secs * 60; i++) M.step(b, 1 / 60, world); return b; };
const tell = (level, news, barred = "", memory = M.blank(), now = NOON) => M.decide(level, memory, news, barred, now);

describe("when it may appear", () => {
    test("off never shows, whatever happens", () => {
        for (const kind of ["hover", "needs", "done"]) expect(tell("off", { kind, key: "a", seconds: 9999 }).cue).toBeNull();
    });
    test("quiet: something needs you, a long job done, the first hover of the day", () => {
        expect(tell("quiet", { kind: "needs", key: "a" }).cue.pose).toBe("needs");
        expect(tell("quiet", { kind: "done", seconds: 700 }).cue.act).toBe("finish");
        expect(tell("quiet", { kind: "done", seconds: 90 }).cue).toBeNull();
        expect(tell("quiet", { kind: "hover" }).cue.pose).toBe("peek");
        expect(tell("lively", { kind: "done", seconds: 90 }).cue.act).toBe("");
        expect(tell("lively", { kind: "typing" }).cue).toBeNull();
    });
    test("sharing, a recording, a film, being away and do not disturb each keep it out and cost it nothing", () => {
        for (const why of ["sharing", "recording", "film", "away", "muted"]) {
            expect(M.blocked({ [why]: true })).toBe(why);
            const memory = M.blank();
            const r = tell("lively", { kind: "needs", key: "a" }, why, memory);
            expect(r.cue).toBeNull();
            expect(r.memory).toBe(memory);
        }
        expect(M.atOnce("sharing")).toBe(true);
        expect(M.atOnce("muted")).toBe(false);
    });
    test("a job that failed is not celebrated", () => {
        expect(tell("lively", { kind: "done", seconds: 9999, failed: true }).cue).toBeNull();
    });
});

describe("rarity", () => {
    test("one hover a day", () => {
        const a = tell("quiet", { kind: "hover" });
        expect(tell("quiet", { kind: "hover" }, "", a.memory, NOON + 5 * MIN).cue).toBeNull();
        expect(tell("quiet", { kind: "hover" }, "", a.memory, NOON + 24 * 60 * MIN).cue).not.toBeNull();
    });
    test("three finishers a day at most, and never two within 45 minutes", () => {
        let memory = M.blank(), shown = 0, last = -Infinity;
        for (let t = NOON - 11 * 60 * MIN; t < NOON + 11 * 60 * MIN; t += 5 * MIN) {
            const r = tell("quiet", { kind: "done", seconds: 900 }, "", memory, t);
            memory = r.memory;
            if (!r.cue) continue;
            expect(t - last).toBeGreaterThanOrEqual(45 * MIN);
            last = t; shown++;
        }
        expect(shown).toBe(3);
        expect(tell("quiet", { kind: "done", seconds: 900 }, "", memory, NOON + 24 * 60 * MIN).cue.act).toBe("finish");
    });
    test("lively has a cap too", () => {
        let memory = M.blank(), finishes = 0;
        for (let t = NOON - 11 * 60 * MIN; t < NOON + 11 * 60 * MIN; t += MIN) {
            const r = tell("lively", { kind: "done", seconds: 900 }, "", memory, t);
            memory = r.memory;
            if (r.cue && r.cue.act === "finish") finishes++;
        }
        expect(finishes).toBe(5);
    });
    test("the same agent asking again within ten minutes is not said twice", () => {
        const a = tell("quiet", { kind: "needs", key: "pane:1" });
        expect(tell("quiet", { kind: "needs", key: "pane:1" }, "", a.memory, NOON + 9 * MIN).cue).toBeNull();
        expect(tell("quiet", { kind: "needs", key: "pane:2" }, "", a.memory, NOON + MIN).cue).not.toBeNull();
        expect(tell("quiet", { kind: "needs", key: "pane:1" }, "", a.memory, NOON + 11 * MIN).cue).not.toBeNull();
    });
    test("memory survives a restart and a damaged file starts over", () => {
        const a = tell("quiet", { kind: "done", seconds: 900 });
        expect(M.recall(JSON.stringify(a.memory))).toEqual(a.memory);
        for (const bad of ["", "null", "[", "{\"finishes\":7,\"said\":[1]}"]) expect(M.recall(bad)).toEqual(M.blank());
    });
});

describe("what it follows", () => {
    const at = (state, key = "k") => [{ key, state }];
    test("the first list is not news; a change is, with how long the work took", () => {
        const a = M.follow(null, at("working"), NOON);
        expect(a.news).toEqual([]);
        const b = M.follow(a.seen, at("needs"), NOON + MIN);
        expect(b.news).toEqual([{ kind: "needs", key: "k" }]);
        const c = M.follow(b.seen, at("working"), NOON + 2 * MIN);
        const d = M.follow(c.seen, at("done"), NOON + 12 * MIN);
        expect(d.news).toEqual([{ kind: "done", key: "k", seconds: 720 }]);
        expect(M.follow(d.seen, at("done"), NOON + 13 * MIN).news).toEqual([]);
    });
    test("an interrupted or failed run says nothing", () => {
        const a = M.follow(null, at("working"), NOON);
        for (const end of ["idle", "error", "limited"]) expect(M.follow(a.seen, at(end), NOON + 20 * MIN).news).toEqual([]);
    });
    test("voice commands map to a pose, dictation does not", () => {
        expect(M.voice("do-listening", false).pose).toBe("listen");
        expect(M.voice("do-working", false).pose).toBe("think");
        expect(M.voice("", true).pose).toBe("speak");
        expect(M.voice("listening", false)).toBeNull();
    });
    test("a smaller thing never pushes a bigger one off", () => {
        const needs = tell("quiet", { kind: "needs", key: "a" }).cue, hover = tell("quiet", { kind: "hover" }).cue;
        expect(M.takes(needs, hover)).toBe(false);
        expect(M.takes(hover, needs)).toBe(true);
    });
});

describe("where it hangs", () => {
    const o = { lip: 34, mid: 560, half: 80, edge: 700, wide: 1120, stripH: 36, strip: true, unit: 0.42, windows: [] };
    test("under the notch only when nothing is there", () => {
        expect(M.seat(o)).toBe("under");
        expect(M.seat({ ...o, windows: [{ x: 0, y: 36, w: 1120, h: 900 }] })).toBe("strip");
        expect(M.seat({ ...o, windows: [{ x: 0, y: 36, w: 300, h: 900 }] })).toBe("under");
        expect(M.seat({ ...o, windows: null })).toBe("strip");
    });
    test("no free place, no moth", () => {
        const full = [{ x: 0, y: 0, w: 1120, h: 900 }];
        expect(M.seat({ ...o, windows: full, strip: false })).toBe("");
        expect(M.seat({ ...o, windows: full, edge: 1100 })).toBe("");
        expect(M.seat({ ...o, windows: full, stripH: 20 })).toBe("");
    });
});

describe("motion", () => {
    test("the peek is out and posed within 400 ms, then comes to rest", () => {
        const b = M.create();
        M.come(b, "peek", "", 5);
        run(b, 0.4);
        expect(Math.abs(b.len.x - M.THREAD)).toBeLessThan(1);
        expect(Math.abs(b.figure.lift.x - S.POSES.peek.lift)).toBeLessThan(2);
        run(b, 2);
        expect(b.still).toBe(true);
        expect(b.angle).toBe(0);
    });
    test("the finisher closes, strikes once and ends in about a second", () => {
        const b = M.create();
        M.come(b, "done", "finish", 0);
        run(b, 0.2);
        expect(b.figure.lift.x).toBeLessThan(3);
        expect(b.struck).toBe(-1);
        run(b, 0.2);
        expect(b.struck).toBeGreaterThan(0.2);
        expect(M.finished(b)).toBe(false);
        run(b, 0.7);
        expect(M.finished(b)).toBe(true);
        M.leave(b);
        run(b, 0.25);
        expect(M.gone(b)).toBe(true);
    });
    test("caught at any frame it turns round without a jump", () => {
        for (let cut = 1; cut < 70; cut++) {
            const b = M.create();
            M.come(b, "done", "finish", -3);
            for (let i = 0; i < cut; i++) M.step(b, 1 / 60);
            const was = [b.len.x, b.angle, b.figure.lift.x];
            if (cut % 2) M.leave(b); else M.come(b, "needs", "", 4);
            expect([b.len.x, b.angle, b.figure.lift.x]).toEqual(was);
            expect(b.act).toBe("");
            run(b, 3);
            expect(cut % 2 ? M.gone(b) : b.still).toBe(true);
        }
    });
    test("the pointer and the notch push it, within limits, and it still settles", () => {
        const b = M.create();
        M.come(b, "rest", "", 0);
        run(b, 2);
        M.gust(b, 999);
        run(b, 0.1, { push: 1e9 });
        expect(Math.abs(b.angle)).toBeGreaterThan(0.02);
        expect(Math.abs(b.angle)).toBeLessThanOrEqual(0.63);
        run(b, 3);
        expect(b.still).toBe(true);
    });
    test("quiet poses all come to rest; lively ones move only while something is going on", () => {
        for (const pose of Object.keys(S.POSES)) {
            const b = M.create();
            M.come(b, pose, "", 3);
            run(b, 3);
            expect([pose, b.still]).toEqual([pose, true]);
        }
        const b = M.create();
        b.lively = true;
        M.come(b, "think", "", 0);
        run(b, 3);
        expect(b.still).toBe(false);
        M.leave(b);
        run(b, 1);
        expect(b.still).toBe(true);
    });
    test("a bad frame time never breaks it", () => {
        const b = M.create();
        M.come(b, "peek", "", 0);
        for (const dt of [NaN, -1, Infinity, 5, 0]) M.step(b, dt);
        run(b, 2);
        expect(Number.isFinite(b.len.x + b.angle + b.figure.lift.x)).toBe(true);
    });
});

describe("the drawing", () => {
    test("every pose has the same parts, all finite", () => {
        for (const pose of Object.keys(S.POSES)) {
            const parts = S.facets(S.POSES[pose]);
            expect(parts.length).toBe(S.PARTS);
            expect(parts.flatMap(p => p.points.flat()).every(Number.isFinite)).toBe(true);
        }
        expect(S.burst(0.1, 50).length).toBe(S.SPARKS);
        expect(S.burst(2, 50).every(f => f.alpha === 0)).toBe(true);
    });
    test("closed, the hood hides the eyes", () => {
        expect(S.facets(S.POSES.sleep).filter(f => f.role === "tone").every(f => f.alpha === 0)).toBe(true);
    });
    test("the exported SVGs are the module's own drawing", async () => {
        for (const pose of Object.keys(S.POSES)) {
            const file = Bun.file(new URL("../../docs/design/character/mayu-" + pose + ".svg", import.meta.url));
            expect(await file.text()).toBe(S.svg(pose, S.EXPORT[pose]) + "\n");
        }
    });
});
