import { expect, test } from "bun:test";
import { usageCard, usageGlance } from "../../shell/services/limits.mjs";

const now = 1_000_000_000_000;
const H = 3_600_000;
const acct = (id, windows) => ({ id, brand: id + ".svg", name: id, windows });
const win = (label, used, resetsIn, level = "") => ({ label, used, resetsAt: resetsIn ? now + resetsIn : 0, out: level === "out", near: level === "near" });

test("each window says what is left and when it resets", () => {
  const c = usageCard([acct("claude", [win("Session", 0.38, 2 * H + 60_000), win("Weekly", 0.2, 3 * 24 * H)])], now, 6);
  expect(c.groups[0].lines).toEqual([
    { label: "Session", left: 0.62, leftPct: 62, tone: "", reset: "2h" },
    { label: "Weekly", left: 0.8, leftPct: 80, tone: "", reset: "3d" },
  ]);
  expect(c.more).toBe(0);
});

test("the most urgent account comes first: out before near, sooner back first, then the least left", () => {
  const c = usageCard([
    acct("roomy", [win("Session", 0.1, H)]),
    acct("near", [win("Session", 0.9, H, "near")]),
    acct("outLate", [win("Weekly", 1, 30 * H, "out")]),
    acct("tight", [win("Session", 0.6, H)]),
    acct("outSoon", [win("Session", 1, 0.2 * H, "out")]),
  ], now, 6);
  expect(c.groups.map(g => g.id)).toEqual(["outSoon", "outLate", "near", "tight", "roomy"]);
  expect(c.groups[0].tone).toBe("out");
  expect(c.groups[2].tone).toBe("near");
});

test("an account's windows keep their order (Session, then Weekly), whatever is tighter", () => {
  const c = usageCard([acct("a", [win("Session", 0.1, H), win("Weekly", 0.95, H, "near")])], now, 6);
  expect(c.groups[0].lines.map(l => l.label)).toEqual(["Session", "Weekly"]);
  expect(c.groups[0].tone).toBe("near");
});

test("whole accounts only, at most six lines; the rest wait behind the click", () => {
  const many = Array.from({ length: 5 }, (_, i) => acct("a" + i, [win("Session", 0.1 * i, H), win("Weekly", 0.1, 24 * H)]));
  const c = usageCard(many, now, 6);
  expect(c.groups.length).toBe(3);
  expect(c.groups.reduce((n, g) => n + g.lines.length, 0)).toBe(6);
  expect(c.more).toBe(2);
});

test("a first account is shown even when it alone is past the budget", () => {
  const c = usageCard([acct("big", [win("A", 0.5, H), win("B", 0.5, H), win("C", 0.5, H)])], now, 2);
  expect(c.groups.length).toBe(1);
  expect(c.more).toBe(0);
});

test("a reset that has passed, or none, says nothing; nothing in, nothing out", () => {
  const c = usageCard([acct("a", [win("Session", 0.5, -H), win("Weekly", 0.5, 0)])], now, 6);
  expect(c.groups[0].lines.map(l => l.reset)).toEqual(["", ""]);
  expect(usageCard([], now, 6)).toEqual({ groups: [], more: 0 });
  expect(usageCard([acct("empty", [])], now, 6)).toEqual({ groups: [], more: 0 });
});

test("the hover glance is one row per account: its most urgent window's number, no bars", () => {
  const g = usageGlance([
    acct("roomy", [win("Session", 0.38, 2 * H), win("Weekly", 0.64, 2 * 24 * H)]),
    acct("out", [win("Session", 1, 0.2 * H, "out"), win("Weekly", 0.64, 2 * 24 * H)]),
    acct("near", [win("Session", 0.4, H), win("Weekly", 0.88, H, "near")]),
  ], now, 4);
  expect(g.rows.map(r => r.id)).toEqual(["out", "near", "roomy"]);
  expect(g.rows.map(r => r.line.label)).toEqual(["Session", "Weekly", "Weekly"]);
  expect(g.rows[0]).toEqual({ id: "out", brand: "out.svg", name: "out", tone: "out", line: { label: "Session", left: 0, leftPct: 0, tone: "out", reset: "12m" } });
  expect(g.rows.every(r => !("lines" in r))).toBe(true);
  expect(g.more).toBe(0);
});

test("the glance keeps to its rows; the rest wait behind Open Usage", () => {
  const many = Array.from({ length: 6 }, (_, i) => acct("a" + i, [win("Session", 0.1 * i, H), win("Weekly", 0.1, 24 * H)]));
  const g = usageGlance(many, now, 4);
  expect(g.rows.length).toBe(4);
  expect(g.more).toBe(2);
  expect(usageGlance([], now, 4)).toEqual({ rows: [], more: 0 });
});
