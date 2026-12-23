import { expect, test } from "bun:test";
import { above, learned, moved, place } from "../../shell/components/rowWindow.mjs";

test("a row in view is made now, one near it soon, one a little further stays, and the rest go", () => {
    expect(place(100, 60, 0, 500, 0.6)).toBe("now");
    expect(place(-59, 60, 0, 500, 0.6)).toBe("now");
    expect(place(520, 60, 0, 500, 0.6)).toBe("soon");
    expect(place(800, 60, 0, 500, 0.6)).toBe("soon");
    expect(place(801, 60, 0, 500, 0.6)).toBe("keep");
    expect(place(1101, 60, 0, 500, 0.6)).toBe("far");
    expect(place(0, 60, 400, 500, 0.6)).toBe("keep");
    expect(place(0, 60, 700, 500, 0.6)).toBe("far");
});

test("the rows are looked at again before the prepared ones run out", () => {
    expect(moved(0, 99, 500, 0.6)).toBe(false);
    expect(moved(0, 100, 500, 0.6)).toBe(true);
    expect(moved(300, 100, 500, 0.6)).toBe(true);
});

test("a row that grows above what was on screen is made up for, one below it is not", () => {
    expect(above(0, 40, 500, 500)).toBe(true);
    expect(above(480, 40, 500, 500)).toBe(true);
    expect(above(500, 40, 500, 500)).toBe(false);
    expect(above(520, 40, 500, 700)).toBe(true);
    expect(above(680, 40, 500, 700)).toBe(false);
});

test("a row not made yet takes the smallest height seen for its kind", () => {
    const one = learned({}, "two1", 73);
    expect(one).toEqual({ two1: 73 });
    expect(learned(one, "two1", 60)).toEqual({ two1: 60 });
    expect(learned(one, "two1", 80)).toBe(one);
    expect(learned(one, "one1", 0)).toBe(one);
    expect(learned(one, "one1", 58)).toEqual({ two1: 73, one1: 58 });
});
