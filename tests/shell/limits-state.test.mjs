import { expect, test } from "bun:test";
import { functions } from "../helpers/qml.mjs";
import * as U from "../../shell/services/usage.mjs";
import { shouldPinLimit, carouselLimits, SHORT_WINDOW_MINS, RESET_SOON_PILL_MS } from "../../shell/services/limits.mjs";

const L = functions("shell/services/Limits.qml", ["poolOf", "stateOf"], { U });
const w = (label, level) => ({ window: { label }, level });

test("every pool exhausted, some in two windows, is out", () => {
  const s = L.stateOf([w("Gemini · 5-hour", "exhausted"), w("Gemini · Weekly", "exhausted"), w("Claude · Weekly", "exhausted")]);
  expect(s.out).toBe(true);
  expect(s.partial).toBe(false);
});

test("one pool of two exhausted is partly out", () => {
  const s = L.stateOf([w("Gemini · Weekly", "exhausted"), w("Claude · Weekly", "ok")]);
  expect(s.out).toBe(false);
  expect(s.partial).toBe(true);
  expect(s.pool).toBe("Gemini");
});

test("an exhausted limit that caps everything is out", () => {
  expect(L.stateOf([w("Session", "exhausted"), w("Gemini · Weekly", "ok")]).out).toBe(true);
});

test("weekly/monthly approaching quotas days away are NOT pinned to the split limitsPill", () => {
  const now = Date.parse("2026-12-16T12:00:00Z");
  const fiveDays = now + 5 * 86400000;
  const weeklyApproaching = {
    key: "claude:w", id: "claude", brand: "claude.svg", tint: "#d97757", name: "Claude",
    account: "", resetsAt: fiveDays, durationMins: 7 * SHORT_WINDOW_MINS, kind: "weekly",
    windowLabel: "Weekly", usedPct: 86, source: "quota"
  };
  const agyApproaching = {
    key: "agy:w", id: "antigravity", brand: "antigravity.svg", tint: "#8c7bd1", name: "Antigravity",
    account: "", resetsAt: fiveDays, durationMins: 7 * SHORT_WINDOW_MINS, kind: "weekly",
    windowLabel: "Weekly", usedPct: 82, source: "quota"
  };
  expect(shouldPinLimit(weeklyApproaching, now, 80)).toBe(false);
  expect(shouldPinLimit(agyApproaching, now, 80)).toBe(false);
  expect(carouselLimits([], [weeklyApproaching, agyApproaching], [], now, 15 * 60000, 80)).toEqual([]);
});

test("limitsPill promotes exhausted (>=99.5%), short-window approaching (<=24h), or resetting within <=2h", () => {
  const now = Date.parse("2026-12-16T12:00:00Z");
  const sessionNear = {
    key: "claude:5h", id: "claude", brand: "claude.svg", tint: "#d97757", name: "Claude",
    account: "", resetsAt: now + 4 * 3600000, durationMins: 300, kind: "session",
    windowLabel: "5-hour", usedPct: 84, source: "quota"
  };
  const weeklyResetSoon = {
    key: "codex:w", id: "openai", brand: "openai.svg", tint: "#e8e8ea", name: "Codex",
    account: "", resetsAt: now + RESET_SOON_PILL_MS - 60000, durationMins: 10080, kind: "weekly",
    windowLabel: "Weekly", usedPct: 85, source: "quota"
  };
  const exhaustedNow = {
    key: "agy:ex", id: "antigravity", brand: "antigravity.svg", tint: "#8c7bd1", name: "Antigravity",
    account: "", resetsAt: now + 3 * 3600000, durationMins: 10080, kind: "weekly",
    windowLabel: "Weekly", usedPct: 99.5, source: "quota"
  };
  const belowThreshold = {
    key: "gemini:5h", id: "gemini", brand: "googlegemini.svg", tint: "#7aa2f7", name: "Gemini",
    account: "", resetsAt: now + 30 * 60000, durationMins: 300, kind: "session",
    windowLabel: "5-hour", usedPct: 70, source: "quota"
  };
  const expired = Object.assign({}, exhaustedNow, { resetsAt: now - 1000 });

  expect(shouldPinLimit(sessionNear, now, 80)).toBe(true);
  expect(shouldPinLimit(weeklyResetSoon, now, 80)).toBe(true);
  expect(shouldPinLimit(exhaustedNow, now, 80)).toBe(true);
  expect(shouldPinLimit(belowThreshold, now, 80)).toBe(false);
  expect(shouldPinLimit(expired, now, 80)).toBe(false);

  const list = carouselLimits([], [sessionNear, weeklyResetSoon, belowThreshold], [], now, 15 * 60000, 80);
  expect(list.map(x => x.id)).toEqual(["openai", "claude"]);
});
