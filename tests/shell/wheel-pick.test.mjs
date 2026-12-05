import { expect, test } from "bun:test";
import { wrap, indexAt, delta, offsetFor, rubber, release, stepBy, notches, rowLook, slots, NOTCH, STEP_DEG } from "../../shell/components/wheelPick.mjs";

test("a looping wheel wraps both ways; a plain one stops at its ends", () => {
    expect(wrap(-1, 60)).toBe(59);
    expect(wrap(61, 60)).toBe(1);
    expect(indexAt(59.6, 60, true)).toBe(0);
    expect(indexAt(-3, 24, false)).toBe(0);
    expect(indexAt(30, 24, false)).toBe(23);
});

test("a row's distance from the centre takes the short way round", () => {
    expect(delta(0, 59, 60, true)).toBe(1);
    expect(delta(58, 1, 60, true)).toBe(-3);
    expect(delta(0, 59, 60, false)).toBe(-59);
    expect(offsetFor(2, 119, 60, true)).toBe(122);
    expect(offsetFor(30, 0, 24, false)).toBe(23);
});

test("past the ends it gives, less the further you pull", () => {
    expect(rubber(5, 10, false)).toBe(5);
    const a = rubber(-1, 10, false), b = rubber(-4, 10, false);
    expect(a).toBeLessThan(0);
    expect(a).toBeGreaterThan(-1);
    expect(b).toBeLessThan(a);
    expect(b).toBeGreaterThan(-4);
    expect(rubber(-4, 10, true)).toBe(-4);
});

test("a fling carries on with inertia and snaps to a whole row", () => {
    expect(release(3.4, 0, 60, true)).toBe(3);
    expect(release(3.6, 0, 60, true)).toBe(4);
    const far = release(3, 20, 60, true);
    expect(far).toBeGreaterThan(5);
    expect(Number.isInteger(far)).toBe(true);
    expect(release(3, -400, 60, true)).toBe(3 - 24);
    expect(release(2, 50, 5, false)).toBe(4);
    expect(release(-0.4, -30, 5, false)).toBe(0);
});

test("keys step a row, the mouse wheel a row per notch", () => {
    expect(stepBy(4.2, 1, 60, true)).toBe(5);
    expect(stepBy(0, -1, 60, true)).toBe(-1);
    expect(stepBy(0, -1, 10, false)).toBe(0);
    expect(stepBy(9, 5, 10, false)).toBe(9);
    expect(notches(0, NOTCH)).toEqual({ rows: 1, acc: 0 });
    expect(notches(60, 60)).toEqual({ rows: 1, acc: 0 });
    expect(notches(0, -40)).toEqual({ rows: 0, acc: -40 });
    expect(notches(-100, -260).rows).toBe(-3);
});

test("rows curve away from the centre: lower, flatter and fainter", () => {
    const c = rowLook(0, 36), one = rowLook(1, 36), two = rowLook(2, 36);
    expect(c).toEqual({ y: 0, scale: 1, opacity: 1, shown: true });
    expect(one.y).toBeGreaterThan(0);
    expect(one.y).toBeLessThan(36);
    expect(two.y - one.y).toBeLessThan(one.y);
    expect(two.scale).toBeLessThan(one.scale);
    expect(two.opacity).toBeLessThan(one.opacity);
    expect(rowLook(-1, 36).y).toBeCloseTo(-one.y);
    expect(rowLook(90 / STEP_DEG, 36).shown).toBe(false);
    expect(slots(4.6, 2)).toEqual([3, 4, 5, 6, 7]);
});
