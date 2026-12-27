import { expect, test } from "bun:test";
import { tickDelay, parse, label, clock, fromParts, toParts, remaining, fraction, pause, resume, extend, due, order, pomoStep, pomoNext, pomoPhaseName, PRESETS } from "../../shell/services/timerLogic.mjs";

test("lengths read the way people type them", () => {
    expect(parse("10m")).toBe(600);
    expect(parse("1h30m")).toBe(5400);
    expect(parse("90s")).toBe(90);
    expect(parse("1:30")).toBe(90);
    expect(parse("25")).toBe(1500);
    expect(parse("tea")).toBe(0);
});

test("the wheel's parts and a length go both ways", () => {
    expect(fromParts(1, 2, 3)).toBe(3723);
    expect(toParts(3723)).toEqual({ h: 1, m: 2, s: 3 });
    expect(toParts(-5)).toEqual({ h: 0, m: 0, s: 0 });
    expect(PRESETS).toEqual([60, 300, 600, 1500]);
    expect(PRESETS.map(label)).toEqual(["1 min", "5 min", "10 min", "25 min"]);
});

test("the clock reads minutes, or hours when there are some", () => {
    expect(clock(1414)).toBe("23:34");
    expect(clock(3723)).toBe("1:02:03");
    expect(clock(0.2)).toBe("0:01");
    expect(clock(-3)).toBe("0:00");
});

const T0 = 1_000_000;
const timer = (id, secs, extra) => Object.assign({ id, label: "t" + id, start: T0, end: T0 + secs * 1000 }, extra || {});

test("a paused timer holds its time and resumes where it was", () => {
    let list = [timer(1, 600)];
    list = pause(list, 1, T0 + 100_000);
    expect(remaining(list[0], T0 + 400_000)).toBe(500);
    expect(fraction(list[0], T0 + 400_000)).toBeCloseTo(500 / 600);
    list = resume(list, 1, T0 + 400_000);
    expect(list[0].pausedAt).toBeUndefined();
    expect(remaining(list[0], T0 + 400_000)).toBe(500);
    expect(list[0].end - list[0].start).toBe(600_000);
    expect(pause(pause(list, 1, T0 + 1), 1, T0 + 9)[0].pausedAt).toBe(T0 + 1);
});

test("a minute more moves the end, paused or not", () => {
    let list = extend([timer(1, 60)], 1, 60);
    expect(remaining(list[0], T0)).toBe(120);
    list = extend(pause(list, 1, T0 + 30_000), 1, 60);
    expect(remaining(list[0], T0 + 999_999)).toBe(150);
});

test("only running timers come due, and paused ones sort last", () => {
    const list = [timer(1, 10), timer(2, 5, { pausedAt: T0 + 1 }), timer(3, 100)];
    const r = due(list, T0 + 20_000);
    expect(r.done.map(t => t.id)).toEqual([1]);
    expect(r.left.map(t => t.id)).toEqual([2, 3]);
    expect(order(list).map(t => t.id)).toEqual([1, 3, 2]);
});

test("a pomodoro runs four focus rounds with breaks, then a long one", () => {
    expect(pomoStep(1, "work")).toEqual({ secs: 1500, name: "Focus 1/4" });
    expect(pomoStep(2, "break")).toEqual({ secs: 300, name: "Break" });
    expect(pomoStep(4, "break")).toEqual({ secs: 900, name: "Long break" });
    expect(pomoNext({ round: 1, phase: "work" })).toEqual({ round: 1, phase: "break" });
    expect(pomoNext({ round: 1, phase: "break" })).toEqual({ round: 2, phase: "work" });
    expect(pomoNext({ round: 4, phase: "break" })).toEqual({ round: 1, phase: "work" });
    expect(pomoPhaseName({ round: 4, phase: "break" })).toBe("Long break");
    expect(pomoPhaseName({ round: 2, phase: "work" })).toBe("Focus");
});

test("a dark screen waits for the first running deadline without ticking four times a second", () => {
    const list = order([timer(1, 90), timer(2, 3, { pausedAt: T0 }), timer(3, 62.1)]);
    let now = T0, beats = 0;
    while (now < list[0].end && beats < 300) {
        now += tickDelay(list[0].end, now, 5000);
        beats++;
    }
    expect(beats).toBe(13);
    expect(now).toBe(T0 + 62100);
    expect(due(list, now).done.map(t => t.id)).toEqual([3]);
    expect(tickDelay(list[0].end, now + 1000, 5000)).toBe(1);
    expect(tickDelay(list[0].end, T0, 0)).toBe(250);
});
