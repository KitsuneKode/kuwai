import { describe, expect, test } from "bun:test";
import * as M from "../../shell/services/companionReactions.mjs";
import * as S from "../../shell/services/companionShape.mjs";

const NOON = new Date(2026, 11, 26, 12, 0).getTime();
const LATE = new Date(2026, 11, 26, 23, 30).getTime();
const AFTER_MIDNIGHT = new Date(2026, 11, 27, 1, 15).getTime();
const MIN = 60000;
const run = (b, secs, world) => { for (let i = 0; i < secs * 60; i++) M.step(b, 1 / 60, world); return b; };

describe("12 distinct reactions", () => {
    test("exactly 12 reactions with unique ids, poses, and non-empty vector silhouettes", () => {
        expect(M.REACTIONS.length).toBe(12);
        expect(M.REACTION_IDS.length).toBe(12);
        expect(new Set(M.REACTIONS.map(r => r.id)).size).toBe(12);
        expect(M.SILENT_DEFAULT).toBe(true);
        const signatures = new Set();
        for (const r of M.REACTIONS) {
            const f = S.POSES[r.pose];
            const mood = S.MOODS[r.pose];
            expect(f).toBeTruthy();
            expect(mood).toBeTruthy();
            expect(mood.sign.length).toBeGreaterThan(0);
            const ps = S.parts(f, mood);
            expect(ps.length).toBe(S.PARTS);
            expect(ps.flatMap(p => p.points.flat()).every(Number.isFinite)).toBe(true);
            const signPolys = ps.slice(-5).filter(p => p.points.length > 0);
            expect(signPolys.length, r.id).toBeGreaterThan(0);
            const vis = S.fan(f, 8).concat(ps).flatMap(p => p.points).filter(p => p[1] > 0);
            expect(vis.every(p => Math.abs(p[0]) <= S.SPAN / 2 - 1 && p[1] <= S.TALL - 0.5), r.id + " fits inside SPAN x TALL").toBe(true);
            const sig = JSON.stringify([mood.tone, mood.eyeMode, mood.sign, f.tilt, f.earL, f.mouth, f.fan]);
            signatures.add(sig);
        }
        expect(signatures.size).toBe(12);
    });

    test("every reaction arrives and settles cleanly within 1 second (milestone completes under 2 s)", () => {
        for (const r of M.REACTIONS) {
            const b = M.create();
            M.come(b, M.cueFor(r), { side: -1 });
            if (r.act === "finish") {
                run(b, M.FINISH_S + 0.1);
                expect(M.finished(b)).toBe(true);
            } else {
                run(b, 0.95);
                expect([r.id, b.still]).toEqual([r.id, true]);
                const f = M.figureOf(b);
                expect(f.signShow).toBeGreaterThan(0.95);
            }
        }
    });

    test("every reaction stays inside stage bounds across arrival, hold, and exit", () => {
        for (const r of M.REACTIONS) {
            const b = M.create();
            M.come(b, M.cueFor(r), { side: -1 });
            for (let i = 0; i < 240 && !M.gone(b); i++) {
                if (i === 170) M.leave(b);
                M.step(b, 1 / 120);
                const f = M.figureOf(b);
                const pts = S.fan(f, 6).concat(S.parts(f, M.moodOf(b), 6)).flatMap(p => p.points).filter(p => p[1] > 0);
                expect([r.id, i, pts.every(p => Math.abs(p[0]) <= S.SPAN / 2 + S.SWING && p[1] <= S.TALL + S.SWING)]).toEqual([r.id, i, true]);
            }
            expect(M.gone(b)).toBe(true);
        }
    });

    test("reduced motion snaps straight to settled pose with zero frames needed", () => {
        for (const r of M.REACTIONS) {
            const b = M.posed(r.id, 0, { still: true });
            expect(b.still).toBe(true);
            expect(b.act).toBe("");
            const f = M.figureOf(b);
            expect(f.signShow).toBe(1);
            expect(f.hy).toBeCloseTo(S.POSES[r.pose].hy, 6);
        }
    });

    test("switching reactions mid-flight never jumps", () => {
        const b = M.create();
        M.come(b, M.cueFor(M.BY_ID.agent_waiting), { side: -1 });
        run(b, 0.18);
        const before = M.figureOf(b);
        M.come(b, M.cueFor(M.BY_ID.agent_failed), { side: 1 });
        const after = M.figureOf(b);
        for (const k of S.KEYS) expect(after[k]).toBe(before[k]);
        expect(after.flip).toBe(before.flip);
    });
});

describe("opt-in, guards, and non-occlusion", () => {
    test("off by default never fires any reaction", () => {
        for (const r of M.REACTIONS) {
            const res = M.decide(false, M.blank(), { kind: r.id, key: "k", seconds: 900, verified: true }, "", NOON);
            expect(res.cue).toBeNull();
            expect(res.why).toBe("off");
        }
    });

    test("sharing, recording, film, away, muted, voice, and asking block without spending memory", () => {
        for (const why of ["sharing", "recording", "film", "away", "muted", "voice", "asking"]) {
            expect(M.blocked({ [why]: true })).toBe(why);
            const mem = M.blank();
            const res = M.decide(true, mem, { kind: "agent_waiting", key: "a" }, why, NOON);
            expect(res.cue).toBeNull();
            expect(res.memory).toBe(mem);
        }
        expect(M.atOnce("asking")).toBe(true);
        expect(M.atOnce("sharing")).toBe(true);
        expect(M.atOnce("muted")).toBe(false);
    });

    test("busy hides whenever a panel, hover card, peek, actConfirm, or auth prompt is up", () => {
        const calm = { outNow: true };
        expect(M.busy(calm)).toBe(false);
        for (const key of ["panelHere", "notchMenuOpen", "cardHere", "grown", "hoverCard", "voxWords", "voxSat", "recSat", "dropShelf", "authShowing", "actConfirm"]) {
            expect(M.busy({ ...calm, [key]: true }), key).toBe(true);
        }
        expect(M.busy({ outNow: false })).toBe(true);
    });

    test("never hangs over a window; moves to strip or refuses when no room", () => {
        const o = { lip: 34, mid: 560, edge: 700, wide: 1120, high: 640, stripH: 36, unit: 1, windows: [] };
        expect(M.seat(o)).toBe("under");
        expect(M.seat({ ...o, windows: [{ x: 0, y: 36, w: 1120, h: 900 }] })).toBe("strip");
        expect(M.seat({ ...o, windows: [{ x: 0, y: 36, w: 1120, h: 900 }], edge: 1090 })).toBe("");
        expect(M.seat({ ...o, windows: null })).toBe("strip");
    });
});

describe("event followers", () => {
    test("agents: waiting, done, failed, and all_quiet", () => {
        const s0 = M.followAgents(null, [{ key: "a", state: "working" }], NOON);
        expect(s0.news).toEqual([]);
        const s1 = M.followAgents(s0.state, [{ key: "a", state: "needs" }], NOON + MIN);
        expect(s1.news).toEqual([{ kind: "agent_waiting", key: "a" }]);
        const s2 = M.followAgents(s1.state, [{ key: "a", state: "working" }], NOON + 2 * MIN);
        expect(s2.news).toEqual([]);
        const s3 = M.followAgents(s2.state, [{ key: "a", state: "done" }], NOON + 5 * MIN);
        expect(s3.news.map(n => n.kind)).toEqual(["agent_done", "all_quiet"]);
        const s4 = M.followAgents(s3.state, [{ key: "b", state: "error" }], NOON + 6 * MIN);
        expect(s4.news).toEqual([{ kind: "agent_failed", key: "b" }]);
    });

    test("volume: up, down, muted, unmuted, fine 1% steps accumulate and ignore tiny jitter", () => {
        const v0 = M.followVolume(null, 0.5, false);
        expect(v0.news).toBeNull();
        const jitter = M.followVolume(v0.state, 0.504, false);
        expect(jitter.news).toBeNull();
        expect(jitter.state.volume).toBe(0.5);
        const fine = M.followVolume(jitter.state, 0.51, false);
        expect(fine.news).toEqual({ kind: "volume_up", level: 0.51 });
        const acc1 = M.followVolume(fine.state, 0.515, false);
        expect(acc1.news).toBeNull();
        const acc2 = M.followVolume(acc1.state, 0.52, false);
        expect(acc2.news).toEqual({ kind: "volume_up", level: 0.52 });
        const v1 = M.followVolume(acc2.state, 0.72, false);
        expect(v1.news).toEqual({ kind: "volume_up", level: 0.72 });
        const v2 = M.followVolume(v1.state, 0.4, false);
        expect(v2.news).toEqual({ kind: "volume_down", level: 0.4 });
        const v3 = M.followVolume(v2.state, 0.4, true);
        expect(v3.news).toEqual({ kind: "volume_muted", level: 0 });
        const v4 = M.followVolume(v3.state, 0.4, false);
        expect(v4.news).toEqual({ kind: "volume_up", level: 0.4 });
        const v5 = M.followVolume(v4.state, 0, false);
        expect(v5.news).toEqual({ kind: "volume_muted", level: 0 });
    });

    test("idleTimeout stays safely ahead of AC and battery lock defaults", () => {
        expect(M.idleTimeout(300, 180, false)).toBe(120);
        expect(M.idleTimeout(300, 180, true)).toBe(108);
        expect(M.idleTimeout(60, 60, true)).toBe(36);
        expect(M.idleTimeout(0, 0, false)).toBe(120);
    });

    test("posed clamps non-finite and oversized timestamps cleanly", () => {
        const inf = M.posed("agent_waiting", Infinity);
        expect(inf.pose).toBe("agent_waiting");
        expect(inf.clock).toBe(0);
        const hugeWait = M.posed("agent_waiting", 1e9);
        expect(hugeWait.still).toBe(true);
        expect(hugeWait.clock).toBeLessThanOrEqual(M.MAX_POSE_S);
        const hugeMile = M.posed("agent_milestone", 1e9);
        expect(M.finished(hugeMile)).toBe(true);
        expect(hugeMile.clock).toBeLessThanOrEqual(M.MAX_POSE_S);
        const bad = M.posed("agent_done", NaN);
        expect(bad.pose).toBe("agent_done");
    });

    test("battery: plugged in, low, and critical", () => {
        const b0 = M.followBattery(null, { kind: "battery", level: "normal" });
        expect(b0.news).toBeNull();
        const b1 = M.followBattery(b0.state, { kind: "battery", level: "low" });
        expect(b1.news).toEqual({ kind: "battery_low", critical: false });
        const b2 = M.followBattery(b1.state, { kind: "battery", level: "critical" });
        expect(b2.news).toEqual({ kind: "battery_low", critical: true });
        const b3 = M.followBattery(b2.state, { kind: "charging", level: "normal" }, "in");
        expect(b3.news).toEqual({ kind: "battery_plugged" });
    });

    test("late night triggers at most once per night cycle across midnight", () => {
        expect(M.nightCheck(NOON, "23:00").late).toBe(false);
        const n1 = M.nightCheck(LATE, "23:00");
        const n2 = M.nightCheck(AFTER_MIDNIGHT, "23:00");
        expect(n1.late).toBe(true);
        expect(n2.late).toBe(true);
        expect(n1.cycleDay).toBe(n2.cycleDay);
        const r1 = M.decide(true, M.blank(), { kind: "late_night", key: n1.cycleDay }, "", LATE);
        expect(r1.cue.reaction).toBe("late_night");
        const r2 = M.decide(true, r1.memory, { kind: "late_night", key: n2.cycleDay }, "", AFTER_MIDNIGHT);
        expect(r2.cue).toBeNull();
    });

    test("memory round-trips cleanly and handles corrupt input", () => {
        const r = M.decide(true, M.blank(), { kind: "agent_milestone", seconds: 600, verified: true }, "", NOON);
        expect(M.recall(JSON.stringify(r.memory))).toEqual(r.memory);
        for (const bad of ["", "{", "[]", "null"]) expect(M.recall(bad)).toEqual(M.blank());
    });
});
