import { expect, test } from "bun:test";
import { readFileSync } from "node:fs";
import { step, untilEdge, windowStart } from "../../shell/services/quietHours.mjs";

const at = (d, h, m = 0) => new Date(2026, 11, d, h, m);
const idle = { dnd: false, own: false, handled: 0 };
const night = (was, now, on = true) => step(was, on, now, "22:00", "07:00");

test("a window over midnight belongs to the evening it began", () => {
  expect(windowStart(at(23, 21, 59), "22:00", "07:00")).toBe(0);
  expect(windowStart(at(23, 22), "22:00", "07:00")).toBe(at(23, 22).getTime());
  expect(windowStart(at(24, 6, 59), "22:00", "07:00")).toBe(at(23, 22).getTime());
  expect(windowStart(at(24, 7), "22:00", "07:00")).toBe(0);
  expect(windowStart(at(24, 0, 30), "00:00", "07:00")).toBe(at(24, 0).getTime());
  expect(windowStart(at(24, 7), "07:00", "07:00")).toBe(0);
  expect(windowStart(at(24, 7), "25:00", "07:00")).toBe(0);
});

test("it turns on once and off again by itself", () => {
  const on = night(idle, at(23, 22));
  expect(on).toEqual({ dnd: true, own: true, handled: at(23, 22).getTime() });
  expect(night(on, at(24, 3))).toEqual(on);
  expect(night(on, at(24, 7))).toMatchObject({ dnd: false, own: false });
});

test("turning it off by hand lasts until the next night", () => {
  const off = { ...night(idle, at(23, 22)), dnd: false, own: false };
  expect(night(off, at(24, 1))).toMatchObject({ dnd: false });
  expect(night(night(off, at(24, 8)), at(24, 22))).toMatchObject({ dnd: true, own: true });
});

test("Do Not Disturb somebody turned on stays on in the morning", () => {
  const mine = night({ dnd: true, own: false, handled: 0 }, at(23, 22));
  expect(mine).toMatchObject({ dnd: true, own: false });
  expect(night(mine, at(24, 9))).toMatchObject({ dnd: true });
});

test("switching quiet hours off ends them, and on again starts them", () => {
  const off = night(night(idle, at(23, 22)), at(23, 23), false);
  expect(off).toEqual({ dnd: false, own: false, handled: 0 });
  expect(night(off, at(23, 23, 5))).toMatchObject({ dnd: true, own: true });
});

test("the next look is at the nearer edge", () => {
  expect(untilEdge(at(23, 21), "22:00", "07:00")).toBe(3600000);
  expect(untilEdge(at(23, 23), "22:00", "07:00")).toBe(8 * 3600000);
  expect(untilEdge(at(23, 22), "22:00", "22:00")).toBe(24 * 3600000);
});

test("a locked session keeps its quiet hours", () => {
  const qml = readFileSync(new URL("../../shell/services/QuietHours.qml", import.meta.url), "utf8");
  expect(qml).toContain("onSessionAwayChanged() { root.check(); }");
  expect(qml).not.toContain("TickListener");
});
