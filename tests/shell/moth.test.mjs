import { describe, expect, test } from "bun:test";
import * as M from "../../shell/components/moth.mjs";
import * as S from "../../shell/components/mothShape.mjs";

const NOON = new Date(2026, 11, 23, 12).getTime(), MIN = 60000;
const run = (b, secs, world) => { for (let i = 0; i < secs * 60; i++) M.step(b, 1 / 60, world); return b; };
const tell = (level, news, barred = "", memory = M.blank(), now = NOON) => M.decide(level, memory, news, barred, now);

describe("when it may appear", () => {
    test("off never shows, whatever happens", () => {
        for (const kind of ["hover", "needs", "done"]) expect(tell("off", { kind, key: "a", seconds: 9999 }).cue).toBeNull();
    });
    test("quiet: something needs you, a long job done, the first hover of the day", () => {
        expect(tell("quiet", { kind: "needs", key: "a" }).cue.pose).toBe("needs");
        expect(tell("quiet", { kind: "done", seconds: 700, verified: true }).cue.act).toBe("finish");
        expect(tell("quiet", { kind: "done", seconds: 90 }).cue).toBeNull();
        expect(tell("quiet", { kind: "hover" }).cue.pose).toBe("peek");
        expect(tell("lively", { kind: "done", seconds: 90 }).cue.act).toBe("");
        expect(tell("lively", { kind: "typing" }).cue).toBeNull();
    });
    test("sharing, a recording, a film, being away and do not disturb each keep it out and cost it nothing", () => {
        for (const why of ["sharing", "recording", "film", "away", "muted", "voice"]) {
            expect(M.blocked({ [why]: true })).toBe(why);
            const memory = M.blank();
            const r = tell("lively", { kind: "needs", key: "a" }, why, memory);
            expect(r.cue).toBeNull();
            expect(r.memory).toBe(memory);
        }
        expect(M.atOnce("sharing")).toBe(true);
        expect(M.atOnce("muted")).toBe(false);
    });
    test("the second pair of wings needs a verified result; an agent that stopped gets the pose alone", () => {
        for (const level of ["quiet", "lively"]) {
            expect(tell(level, { kind: "done", seconds: 9999 }).cue).toMatchObject({ pose: "done", act: "" });
            expect(tell(level, { kind: "done", seconds: 9999, verified: true }).cue.act).toBe("finish");
        }
    });
    test("a job that failed is not celebrated", () => {
        expect(tell("lively", { kind: "done", seconds: 9999, verified: true, failed: true }).cue).toBeNull();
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
            const r = tell("quiet", { kind: "done", seconds: 900, verified: true }, "", memory, t);
            memory = r.memory;
            if (!r.cue || r.cue.act !== "finish") continue;
            expect(t - last).toBeGreaterThanOrEqual(45 * MIN);
            last = t; shown++;
        }
        expect(shown).toBe(3);
        expect(tell("quiet", { kind: "done", seconds: 900, verified: true }, "", memory, NOON + 24 * 60 * MIN).cue.act).toBe("finish");
    });
    test("lively has a cap too", () => {
        let memory = M.blank(), finishes = 0;
        for (let t = NOON - 11 * 60 * MIN; t < NOON + 11 * 60 * MIN; t += MIN) {
            const r = tell("lively", { kind: "done", seconds: 900, verified: true }, "", memory, t);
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
        const a = tell("quiet", { kind: "done", seconds: 900, verified: true });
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
    test("a smaller thing never pushes a bigger one off", () => {
        const needs = tell("quiet", { kind: "needs", key: "a" }).cue, hover = tell("quiet", { kind: "hover" }).cue;
        expect(M.takes(needs, hover)).toBe(false);
        expect(M.takes(hover, needs)).toBe(true);
    });
});

describe("where it hangs", () => {
    const o = { lip: 34, mid: 560, edge: 700, wide: 1120, stripH: 36, unit: 1, windows: [] };
    test("under the notch only when nothing is there, else beside it in the bar's own strip", () => {
        expect(M.seat(o)).toBe("under");
        expect(M.seat({ ...o, windows: [{ x: 0, y: 36, w: 1120, h: 900 }] })).toBe("strip");
        expect(M.seat({ ...o, windows: [{ x: 0, y: 36, w: 300, h: 900 }] })).toBe("under");
        expect(M.seat({ ...o, windows: null })).toBe("strip");
    });
    test("no free place, no moth", () => {
        const full = [{ x: 0, y: 0, w: 1120, h: 900 }];
        expect(M.seat({ ...o, windows: full, edge: 1100 })).toBe("");
        expect(M.seat({ ...o, windows: full, stripH: 0 })).toBe("");
    });
    test("the widest echo fits what is asked for, at the depth it hangs", () => {
        const all = S.RARE.flatMap(f => S.echo(f.figure.spark, f.figure.tilt).concat(S.parts(f.figure, S.MOODS[f.pose], S.HANG))).flatMap(p => p.points);
        expect(Math.max(...all.map(p => Math.abs(p[0])))).toBeLessThanOrEqual(S.ECHO_SPAN / 2);
        expect(Math.max(...all.map(p => p[1])) + S.HANG).toBeLessThanOrEqual(S.TALL);
    });
});

describe("motion", () => {
    const feelers = b => S.parts(M.figureOf(b), M.moodOf(b), b.depth.x).slice(6, 8).map(p => Math.min(...p.points.map(q => q[1])));
    test("springs are the shell's own", async () => {
        const theme = await Bun.file(new URL("../../shell/config/Theme.qml", import.meta.url)).text();
        for (const [name, give] of [["springSlow", M.SPRINGS.drop], ["springModerate", M.SPRINGS.quick]])
            expect(theme).toContain(`${name}: ({ stiffness: ${give[0]}, damping: ${give[1]},`);
    });
    test("the tracks pass through every measured pose", () => {
        for (const [name, frames] of [["turn", S.TURN], ["finish", S.RARE]]) for (const f of frames) {
            const s = M.sample(name, f.at);
            expect(s.pose).toBe(f.pose);
            for (const k of S.KEYS) expect(s.x[k]).toBeCloseTo(f.figure[k], 6);
        }
        expect(M.sample("finish", 0.539).x.spark).toBe(0);
        expect(M.sample("finish", 0.541).x.spark).toBeGreaterThan(0.9);
    });
    test("everyday: out, turned and posed within 400 ms, then it stops drawing", () => {
        for (const pose of ["peek", "needs", "done", "listen"]) {
            const b = M.create();
            M.come(b, pose, "", 1);
            run(b, 0.4);
            expect(Math.abs(b.depth.x - (pose === "peek" ? S.PEEK : S.HANG))).toBeLessThan(0.3);
            for (const k of S.KEYS) expect([pose, k, Math.abs(b.figure[k].x - S.POSES[pose][k]) < (k === "tilt" ? 0.8 : 0.08)]).toEqual([pose, k, true]);
            run(b, 0.6);
            expect([pose, b.still]).toEqual([pose, true]);
        }
    });
    test("while it hangs, both feelers reach the lip", () => {
        for (const [pose, act] of [["needs", ""], ["done", "finish"], ["listen", ""], ["work", ""], ["sleep", ""]]) {
            const b = M.create();
            M.come(b, pose, act, 1);
            for (let i = 0; i < 80; i++) { M.step(b, 1 / 60); for (const top of feelers(b)) expect(top).toBeLessThanOrEqual(-b.depth.x + 0.01); }
        }
    });
    test("the rare one strikes at 540 ms, is over in about a second and leaves in a tenth", () => {
        const b = M.create();
        M.come(b, "done", "finish", 1);
        run(b, 0.5);
        expect(M.figureOf(b).spark).toBe(0);
        expect(M.moodOf(b).happy).toBe(false);
        run(b, 0.1);
        expect(M.figureOf(b).spark).toBeGreaterThan(0.6);
        expect(M.moodOf(b).happy).toBe(true);
        run(b, 0.45);
        expect(M.figureOf(b).spark).toBe(0);
        run(b, 0.4);
        expect(M.finished(b)).toBe(true);
        M.leave(b);
        run(b, 0.15);
        expect(M.gone(b)).toBe(true);
    });
    test("cut short it follows the measured way out", () => {
        const b = M.create();
        b.out = true; b.depth.x = S.HANG;
        M.come(b, "listen", "", 1);
        run(b, 0.15);
        M.come(b, "rest", "", 1);
        run(b, 0.1);
        for (const k of S.KEYS) expect([k, Math.abs(M.figureOf(b)[k]) < (k === "tilt" ? 0.8 : 0.12)]).toEqual([k, true]);
    });
    test("caught at any frame it turns round without a jump, and the echo never outlives the moment", () => {
        for (let cut = 1; cut < 90; cut++) {
            const b = M.create();
            M.come(b, "done", "finish", -1);
            for (let i = 0; i < cut; i++) M.step(b, 1 / 60);
            const was = M.figureOf(b), deep = b.depth.x;
            if (cut % 3 === 0) M.leave(b); else M.come(b, cut % 3 === 1 ? "needs" : "done", cut % 3 === 1 ? "" : "finish", 1);
            expect(M.figureOf(b).spark).toBe(0);
            expect(b.depth.x).toBe(deep);
            M.step(b, 0.002);
            for (const k of S.KEYS) if (k !== "spark") expect([cut, k, Math.abs(M.figureOf(b)[k] - was[k]) < (k === "tilt" ? 1.5 : 0.3)]).toEqual([cut, k, true]);
            run(b, 3);
            expect(cut % 3 === 0 ? M.gone(b) : cut % 3 === 1 ? b.still : M.finished(b)).toBe(true);
        }
    });
    test("it turns to a passing pointer once a visit, and to its side", () => {
        const b = M.create();
        M.come(b, "peek", "", 1);
        run(b, 1);
        expect(M.turn(b, -1)).toBe(true);
        expect(M.turn(b, 1)).toBe(false);
        run(b, 1);
        expect(M.figureOf(b).tilt).toBe(-S.POSES.listen.tilt);
        expect(M.turn(b, 1)).toBe(false);
    });
    test("air moves the wings, within limits, and the face stays where it is", () => {
        const b = M.create();
        M.come(b, "rest", "", 1);
        run(b, 2);
        M.gust(b, 999);
        run(b, 0.1, 1e9);
        const f = M.figureOf(b);
        expect(Math.abs(f.shear)).toBeGreaterThan(0.02);
        expect(Math.abs(f.shear)).toBeLessThanOrEqual(0.31);
        expect(b.depth.x).toBe(S.HANG);
        run(b, 3);
        expect(b.still).toBe(true);
    });
    test("nothing idles: every pose comes to rest", () => {
        for (const pose of Object.keys(S.POSES)) {
            const b = M.create();
            M.come(b, pose, "", 1);
            run(b, 1.2);
            expect([pose, b.still]).toEqual([pose, true]);
        }
    });
    test("a bad frame time never breaks it", () => {
        const b = M.create();
        M.come(b, "peek", "", 1);
        for (const dt of [NaN, -1, Infinity, 5, 0]) M.step(b, dt, NaN);
        run(b, 2);
        expect(Object.values(M.figureOf(b)).every(Number.isFinite)).toBe(true);
    });
});

describe("the drawing", () => {
    test("every pose has the same parts, all finite", () => {
        for (const pose of Object.keys(S.POSES)) {
            const parts = S.parts(S.POSES[pose], S.MOODS[pose], S.HANG);
            expect(parts.length).toBe(S.PARTS);
            expect(parts.filter(p => p.role === "ink" || p.role === "shade").length).toBe(S.RIMS);
            expect(parts.flatMap(p => p.points.flat()).every(Number.isFinite)).toBe(true);
        }
        expect(S.echo(1, 0).length).toBe(S.ECHO_PARTS);
        expect(S.echo(0, 0)).toEqual([]);
    });
    test("the exported SVGs are the module's own drawing", async () => {
        for (const look of Object.keys(S.LOOKS)) for (const pose of Object.keys(S.POSES)) {
            const file = Bun.file(new URL(`../../docs/design/character/moth-${pose}-${look}.svg`, import.meta.url));
            expect(await file.text()).toBe(S.svg(pose, look) + "\n");
        }
    });
});
