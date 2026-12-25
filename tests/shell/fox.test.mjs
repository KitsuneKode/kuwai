import { describe, expect, test } from "bun:test";
import * as M from "../../shell/services/fox.mjs";
import * as S from "../../shell/services/foxShape.mjs";

const NOON = new Date(2026, 11, 23, 12).getTime(), MIN = 60000;
const run = (b, secs, world) => { for (let i = 0; i < secs * 60; i++) M.step(b, 1 / 60, world); return b; };
const tell = (level, news, barred = "", memory = M.blank(), now = NOON) => M.decide(level, memory, news, barred, now);

describe("when it may appear", () => {
    test("off never shows, whatever happens", () => {
        for (const kind of ["hover", "needs", "done"]) expect(tell("off", { kind, key: "a", seconds: 9999 }).cue).toBeNull();
    });
    test("quiet: something needs you, a long job done, your pointer at the notch", () => {
        expect(tell("quiet", { kind: "needs", key: "a" }).cue.pose).toBe("needs");
        expect(tell("quiet", { kind: "done", seconds: 700, verified: true }).cue.act).toBe("finish");
        expect(tell("quiet", { kind: "done", seconds: 90 }).cue).toBeNull();
        expect(tell("quiet", { kind: "hover" }).cue.pose).toBe("rest");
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
    test("the nine tails need a verified result; an agent that stopped gets the pose alone", () => {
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
    test("a hello every time you reach the notch, from the side away from the pointer, and it uses nothing up", () => {
        const memory = M.blank();
        const left = tell("quiet", { kind: "hover", side: -40 }, "", memory), right = tell("quiet", { kind: "hover", side: 40 }, "", left.memory, NOON + 1);
        expect([left.cue.lean, right.cue.lean]).toEqual([1, -1]);
        expect(right.memory).toBe(memory);
        expect(M.hangX(100, 200, 1)).toBeGreaterThan(200);
        expect(M.hangX(100, 200, -1)).toBeLessThan(200);
    });
    test("the hello shows its face within 100 ms, swings away from the pointer and back in smaller and smaller swings, and rests within 1.25 s", () => {
        for (const lean of [1, -1]) {
            const b = M.create(), turns = [];
            M.hello(b, lean);
            run(b, 0.1);
            expect(b.figure.hy.x).toBeGreaterThan(-12);
            let was = b.air, way = lean;
            for (let i = 0; i < 69; i++) {
                M.step(b, 1 / 60);
                if (Math.sign(b.air - was) !== way) { if (Math.abs(was * M.SWING_DEG) > 0.5) turns.push(was * M.SWING_DEG * lean); way = Math.sign(b.air - was); }
                was = b.air;
            }
            const out = turns.filter(t => Math.abs(t) > 0.6);
            expect(out[0]).toBeGreaterThan(6);
            expect(out[0]).toBeLessThan(11);
            expect(out.length).toBeGreaterThanOrEqual(3);
            expect(out.length).toBeLessThanOrEqual(5);
            for (let i = 1; i < out.length; i++) { expect(Math.sign(out[i])).toBe(-Math.sign(out[i - 1])); expect(Math.abs(out[i])).toBeLessThan(Math.abs(out[i - 1]) * 0.6); }
            expect(b.still).toBe(true);
        }
    });
    test("the body leads the swing, the head follows and the tail is last", () => {
        const b = M.create(), first = {};
        M.hello(b, 1);
        const of = { body: () => b.air, head: () => b.nod.x, tail: () => b.trail.x }, was = {};
        for (let i = 0; i < 240; i++) {
            M.step(b, 1 / 240);
            for (const k of Object.keys(of)) { const v = of[k](); if (first[k] === undefined && was[k] !== undefined && v < was[k] && v > 0) first[k] = i; was[k] = v; }
        }
        expect(first.body).toBeLessThan(first.head);
        expect(first.head).toBeLessThan(first.tail);
    });
    test("it hangs from the notch on every frame: body and tail cross its edge and the body reaches the head, however hard it is pushed", () => {
        const inside = (p, all) => { let odd = false; for (let i = 0, j = all.length - 1; i < all.length; j = i++) { const [ax, ay] = all[i], [bx, by] = all[j]; if ((ay > p[1]) !== (by > p[1]) && p[0] < (bx - ax) * (p[1] - ay) / (by - ay) + ax) odd = !odd; } return odd; };
        for (const lean of [1, -1]) for (const push of [0, 9, -9]) {
            const b = M.create();
            M.hello(b, lean);
            for (let i = 0; i < 180; i++) {
                if (push && i > 20 && i < 60) M.gust(b, push);
                M.step(b, 1 / 120);
                const parts = S.parts(M.figureOf(b), M.moodOf(b)), body = parts[2].points, tail = parts[3].points, crown = parts[9].points[0];
                const low = q => Math.max(...q.map(p => p[1]));
                if (low(tail) > 0) expect([i, tail.some(p => p[1] < 0)]).toEqual([i, true]);
                if (crown[1] > 0) expect([lean, push, i, inside(crown, body), inside([crown[0], 0.01], body)]).toEqual([lean, push, i, true, true]);
                const seen = parts.flatMap(p => p.points).filter(p => p[1] > 0);
                expect(seen.every(p => Math.abs(p[0]) <= S.SPAN / 2 + S.SWING && p[1] <= S.TALL + S.SWING)).toBe(true);
            }
        }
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

describe("where it comes out", () => {
    const o = { lip: 34, mid: 560, edge: 700, wide: 1120, high: 640, stripH: 36, unit: 1, windows: [] };
    test("under the notch only when nothing is there, else beside it in the bar's own strip", () => {
        expect(M.seat(o)).toBe("under");
        expect(M.seat({ ...o, windows: [{ x: 0, y: 36, w: 1120, h: 900 }] })).toBe("strip");
        expect(M.seat({ ...o, windows: [{ x: 0, y: 36, w: 300, h: 900 }] })).toBe("under");
        expect(M.seat({ ...o, windows: null })).toBe("strip");
        expect(M.seat({ ...o, high: 46 })).toBe("strip");
    });
    test("no free place, no fox", () => {
        const full = [{ x: 0, y: 0, w: 1120, h: 900 }];
        expect(M.seat({ ...o, windows: full, edge: 1100 })).toBe("");
        expect(M.seat({ ...o, windows: full, stripH: 0 })).toBe("");
    });
    test("all nine tails and every step on the way stay inside its place, coming, showing and leaving", () => {
        for (const [pose, act] of [["rest", ""], ["look", ""], ["needs", ""], ["done", ""], ["done", "finish"]]) for (const toward of [0, 1, -1]) {
            const b = M.create();
            M.come(b, pose, act, 1, toward);
            for (let i = 0; i < 300 && !M.gone(b); i++) {
                if (i === 220) M.leave(b);
                M.step(b, 1 / 120);
                const f = M.figureOf(b), seen = S.fan(f).concat(S.parts(f, M.moodOf(b))).flatMap(p => p.points).filter(p => p[1] > 0);
                expect([pose, act, i, seen.every(p => Math.abs(p[0]) <= S.SPAN / 2 + 1 && p[1] <= S.TALL)]).toEqual([pose, act, i, true]);
            }
        }
    });
});

describe("motion", () => {
    const low = part => Math.max(-Infinity, ...part.points.map(p => p[1]));
    const seen = b => { const p = S.parts(M.figureOf(b), M.moodOf(b)); return { tail: low(p[3]) > 0, head: low(p[9]) > 0 }; };
    test("springs are the shell's own", async () => {
        const theme = await Bun.file(new URL("../../shell/config/Theme.qml", import.meta.url)).text();
        for (const [name, give] of [["springSlow", M.SPRINGS.drop], ["springModerate", M.SPRINGS.quick]])
            expect(theme).toContain(`${name}: Feel.tuned({ stiffness: ${give[0]}, damping: ${give[1]},`);
    });
    test("the tail comes out first and goes in last", () => {
        for (const [pose, act] of [["rest", ""], ["needs", ""], ["done", ""], ["done", "finish"]]) {
            const b = M.create(), order = [];
            M.come(b, pose, act, 1);
            const note = () => { const now = seen(b), was = order[order.length - 1]; if (!was || was.tail !== now.tail || was.head !== now.head) order.push(now); };
            for (let i = 0; i < 180; i++) { note(); M.step(b, 1 / 240); }
            expect([pose, order]).toEqual([pose, [{ tail: false, head: false }, { tail: true, head: false }, { tail: true, head: true }]]);
            run(b, 2);
            order.length = 0;
            M.leave(b);
            for (let i = 0; i < 180 && !M.gone(b); i++) { note(); M.step(b, 1 / 240); }
            expect([pose, order.slice(0, 2)]).toEqual([pose, [{ tail: true, head: true }, { tail: true, head: false }]]);
            expect(M.gone(b)).toBe(true);
        }
    });
    test("the flame is out by the time it passes the lip", () => {
        const b = M.create();
        M.come(b, "needs", "", 1);
        run(b, 1);
        M.leave(b);
        let last = 1;
        for (let i = 0; i < 120 && !M.gone(b); i++) { M.step(b, 1 / 240); if (seen(b).tail) last = M.figureOf(b).lit; }
        expect(last).toBeLessThan(0.3);
    });
    test("everyday: out and posed within 400 ms, then it stops drawing", () => {
        for (const pose of ["rest", "needs", "done"]) {
            const b = M.create();
            M.come(b, pose, "", 1);
            run(b, 0.4);
            for (const k of ["hy", "ry"]) expect([pose, k, Math.abs(b.figure[k].x - S.POSES[pose][k]) < 0.8]).toEqual([pose, k, true]);
            run(b, 0.4);
            expect([pose, b.still]).toEqual([pose, true]);
        }
    });
    test("nine tails: a wind-up, tips that arrive from the centre outwards, a beat, and one tail again", () => {
        const b = M.create(), tails = ["o1", "o2", "o3", "o4"], arrived = {};
        M.come(b, "done", "finish", 1);
        run(b, 0.44);
        expect(M.figureOf(b).long).toBeLessThan(S.POSES.coil.long - 6);
        expect(tails.every(k => M.figureOf(b)[k] === 0)).toBe(true);
        for (let i = 0; i < 60; i++) { M.step(b, 1 / 240); for (const k of tails) if (!arrived[k] && M.figureOf(b)[k] > 0.95) arrived[k] = b.clock; }
        const order = tails.map(k => arrived[k]);
        expect(order).toEqual(order.slice().sort((x, y) => x - y));
        expect(new Set(order).size).toBe(4);
        expect(order[3] - M.HIT_S).toBeLessThan(0.2);
        run(b, 0.2);
        expect(tails.every(k => Math.abs(M.figureOf(b)[k] - 1) < 0.02)).toBe(true);
        expect(M.moodOf(b).happy).toBe(false);
        run(b, 0.45);
        expect(tails.every(k => Math.abs(M.figureOf(b)[k]) < 0.02)).toBe(true);
        expect(M.moodOf(b).happy).toBe(true);
        run(b, 0.6);
        expect(M.finished(b)).toBe(true);
    });
    test("the fan is the same on both sides", () => {
        const all = S.fan(S.POSES.nine);
        expect(all.length).toBe(S.FAN_PARTS);
        for (let i = 0; i < all.length; i += 8) {
            const box = p => [Math.max(...p.points.map(q => Math.abs(q[0]))), low(p)];
            const a = box(all[i]), z = box(all[i + 4]);
            expect(Math.abs(a[0] - z[0]) + Math.abs(a[1] - z[1])).toBeLessThan(2.5);
        }
    });
    test("caught at any frame it turns round without a jump", () => {
        for (let cut = 1; cut < 110; cut++) {
            const b = M.create();
            M.come(b, "done", "finish", -1);
            for (let i = 0; i < cut; i++) M.step(b, 1 / 60);
            const was = M.figureOf(b);
            if (cut % 3 === 0) M.leave(b); else M.come(b, cut % 3 === 1 ? "needs" : "done", cut % 3 === 1 ? "" : "finish", 1);
            const now = M.figureOf(b);
            for (const k of S.KEYS) expect([cut, k, now[k]]).toEqual([cut, k, was[k]]);
            expect(now.flip).toBe(was.flip);
            run(b, 3);
            expect(cut % 3 === 0 ? M.gone(b) : cut % 3 === 1 ? b.still : M.finished(b)).toBe(true);
        }
    });
    test("it turns to a passing pointer once a visit, and to its side", () => {
        for (const start of [1, -1]) for (const side of [1, -1]) {
            const b = M.create();
            M.come(b, "rest", "", start);
            run(b, 1);
            expect(M.turn(b, side)).toBe(true);
            expect(M.turn(b, -side)).toBe(false);
            run(b, 1);
            const f = M.figureOf(b);
            expect(Math.sign(f.turn * f.flip)).toBe(side);
            expect(b.still).toBe(true);
        }
    });
    test("asking, its flame leans to the side where the agents are", () => {
        const tip = b => { const p = S.parts(M.figureOf(b), M.moodOf(b))[6].points, xs = q => q.reduce((n, v) => n + v[0], 0) / q.length; return p.reduce((a, q) => q[1] < a[1] ? q : a)[0] - xs(p); };
        for (const side of [1, -1]) {
            const b = M.create();
            M.come(b, "needs", "", 1, side);
            run(b, 1);
            expect(Math.sign(tip(b))).toBe(side);
            const c = M.create();
            M.come(c, "rest", "", side);
            run(c, 1);
            expect(c.flip).toBe(-side);
            M.come(c, "needs", "", 1, side);
            run(c, 1);
            expect(c.flip).toBe(-side);
            expect(Math.sign(tip(c))).toBe(side);
        }
    });
    test("a pass of the pointer swings the whole figure, face included, within limits, and it comes back to where it was", () => {
        const b = M.create();
        M.come(b, "rest", "", 1);
        run(b, 2);
        const was = M.figureOf(b);
        M.gust(b, 999);
        run(b, 0.1, 1e9);
        let most = 0;
        for (let i = 0; i < 30; i++) {
            run(b, 1 / 60, 1e9);
            const f = M.figureOf(b);
            most = Math.max(most, Math.abs(f.tilt - was.tilt));
            expect(Math.abs(f.sway)).toBeLessThanOrEqual(M.SWING_DEG);
            expect(Math.abs(f.tilt - was.tilt)).toBeLessThanOrEqual(M.SWING_DEG * 1.2);
            expect(Math.hypot(f.hx - was.hx, f.hy - was.hy)).toBeLessThanOrEqual(6);
            expect(Math.abs(f.a5 - was.a5)).toBeLessThanOrEqual(45);
            expect([f.turn, f.size]).toEqual([was.turn, was.size]);
        }
        expect(most).toBeGreaterThan(3);
        run(b, 3);
        expect(b.still).toBe(true);
        expect(M.figureOf(b)).toEqual(was);
    });
    test("a quick pass is felt even when no look caught the pointer over the fox, a slow or far one hardly", () => {
        const swing = force => {
            const b = M.create();
            M.come(b, "rest", "", 1);
            run(b, 2);
            M.gust(b, force);
            let most = 0;
            for (let i = 0; i < 40; i++) { run(b, 1 / 60); most = Math.max(most, Math.abs(M.figureOf(b).sway)); }
            run(b, 0.6);
            expect(b.still).toBe(true);
            return most;
        };
        expect(swing(M.breeze(1500, -70, 60, 24, 63))).toBeGreaterThan(4);
        expect(swing(M.breeze(1500, 90, 60, 24, 63))).toBeLessThan(0.5);
        expect(swing(M.breeze(80, -4, 2, 24, 63))).toBeLessThan(0.5);
        expect(M.breeze(1500, 10, 80, 0, 63)).toBe(0);
    });
    test("nothing idles: every pose comes to rest", () => {
        for (const pose of Object.keys(S.POSES)) {
            const b = M.create();
            M.come(b, pose, "", 1);
            run(b, 1.2);
            expect([pose, b.still]).toEqual([pose, true]);
        }
    });
    test("one state cutting into another swings no further than the stage has room for", () => {
        const cues = [["rest", ""], ["needs", ""], ["done", ""], ["done", "finish"]];
        for (const [from, act] of cues) for (const [to, next] of cues) for (const at of [0.12, 0.55, 1.1]) for (const side of [-1, 1]) {
            const b = M.create();
            M.come(b, from, act, 1, side);
            run(b, at);
            M.come(b, to, next, 1, side);
            let wide = 0, low = 0;
            for (let i = 0; i < 24; i++) {
                run(b, 1 / 60);
                const f = M.figureOf(b);
                for (const [x, y] of S.parts(f, M.moodOf(b), 6).concat(S.fan(f, 6)).flatMap(p => p.points)) if (y > 0) { wide = Math.max(wide, Math.abs(x)); low = Math.max(low, y); }
            }
            expect([from, to, at, side, wide <= S.SPAN / 2 + S.SWING, low <= S.TALL + S.SWING]).toEqual([from, to, at, side, true, true]);
        }
    });
    test("the open tails and the last pose are held without redrawing", () => {
        const b = M.create();
        M.come(b, "done", "finish", 1);
        let held = 0;
        for (let i = 0; i < M.FINISH_S * 60; i++) { run(b, 1 / 60); if (M.poised(b)) held++; }
        expect(held).toBeGreaterThan(25);
        expect(b.still).toBe(false);
    });
    test("a bad frame time never breaks it", () => {
        const b = M.create();
        M.come(b, "rest", "", 1);
        for (const dt of [NaN, -1, Infinity, 5, 0]) M.step(b, dt, NaN);
        run(b, 2);
        expect(Object.values(M.figureOf(b)).every(Number.isFinite)).toBe(true);
    });
});

describe("the drawing", () => {
    test("every pose has the same parts, all finite, and the ears point up", () => {
        for (const pose of S.SHOWN) {
            const parts = S.parts(S.POSES[pose], S.MOODS[pose]);
            expect(parts.length).toBe(S.PARTS);
            expect(parts.concat(S.fan(S.POSES[pose])).flatMap(p => p.points.flat()).every(Number.isFinite)).toBe(true);
            const mid = p => p.points.reduce((n, q) => n + q[1], 0) / p.points.length;
            const [ear, nose] = ["ear", "nose"].map(role => mid(parts.find(p => p.role === role)));
            expect(ear).toBeLessThan(nose);
        }
    });
    test("the exported SVGs are the module's own drawing", async () => {
        for (const look of Object.keys(S.LOOKS)) for (const pose of S.SHOWN) {
            const file = Bun.file(new URL(`../../docs/design/character/fox-${pose}-${look}.svg`, import.meta.url));
            expect((await file.text()) === S.svg(pose, look) + "\n").toBe(true);
        }
    });
});
