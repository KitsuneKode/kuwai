import { describe, expect, test } from "bun:test";
import { readdirSync, readFileSync } from "node:fs";
import { allowedMoment, awaySummary, dismissMoment, failedCard, forgetAnnounced, isAmbient, limitGoesTo, nextHideInterval, outlasts, shareMoment } from "../../shell/services/moments.mjs";

const H = 3600000;

describe("forgetAnnounced", () => {
  test("keeps what's still current and forgets what started over an hour ago", () => {
    const now = 1_800_000_000_000;
    const a = { [`${now - 2 * H}|Old|10`]: true, [`${now - 2 * H}|Old|0`]: true, [`${now - 10 * 60000}|Standup|0`]: true, [`${now + H}|Later|10`]: true };
    expect(forgetAnnounced(a, now)).toEqual({ [`${now - 10 * 60000}|Standup|0`]: true, [`${now + H}|Later|10`]: true });
  });
  test("nothing to forget: the same object back (no change to notify)", () => {
    const a = { "1800000000000|X|10": true };
    expect(forgetAnnounced(a, 1_800_000_000_000)).toBe(a);
  });
  test("a day of events stays a handful of keys", () => {
    let a = {};
    const start = 1_800_000_000_000;
    for (let i = 0; i < 1000; i++) {
      const t = start + i * 30 * 60000;
      a = forgetAnnounced(a, t);
      a = { ...a, [`${t}|E${i}|10`]: true, [`${t}|E${i}|0`]: true };
    }
    expect(Object.keys(a).length).toBeLessThanOrEqual(6);
  });
});

describe("moment hide and dismiss rules", () => {
  test("sticky moment preserves its long interval after unhover", () => {
    expect(nextHideInterval({ sticky: true }, 600000, false)).toBe(600000);
    expect(nextHideInterval({ sticky: false }, 5000, false)).toBe(2000);
    expect(nextHideInterval({ sticky: false }, 1200, false)).toBe(1200);
    expect(nextHideInterval({ sticky: false }, 5000, true)).toBe(5000);
  });
  test("dismissMoment clears now and held and requests gap when queue non-empty", () => {
    const d = dismissMoment({ now: { kind: "agent" }, held: true, queue: [{ m: { kind: "copied" }, ms: 1400 }] });
    expect(d.now).toBeNull();
    expect(d.held).toBe(false);
    expect(d.startGap).toBe(true);
  });
});

describe("while you were away", () => {
  test("nothing new is no recap", () => {
    expect(awaySummary({ waiting: 0, done: 0, alerts: 0 })).toBe(null);
  });
  test("waiting on you leads, then finished, then alerts", () => {
    expect(awaySummary({ waiting: 2, done: 3, alerts: 1 })).toEqual({ label: "While you were away", value: "2 need you · 3 finished · 1 alert", tone: "attention", opens: "agents" });
    expect(awaySummary({ waiting: 1, done: 0, alerts: 0 }).value).toBe("1 needs you");
  });
  test("only alerts open the notification center", () => {
    expect(awaySummary({ waiting: 0, done: 0, alerts: 2 })).toEqual({ label: "While you were away", value: "2 alerts", tone: "caution", opens: "center" });
    expect(awaySummary({ waiting: 0, done: 4, alerts: 0 }).tone).toBe("done");
  });
  test("what failed or hit a limit is said, after what needs you", () => {
    expect(awaySummary({ waiting: 1, done: 2, alerts: 0, failed: 1, limited: 2 }).value).toBe("1 needs you · 1 failed · 2 hit a limit · 2 finished");
    expect(awaySummary({ waiting: 0, done: 0, alerts: 0, limited: 1 })).toEqual({ label: "While you were away", value: "1 hit a limit", tone: "caution", opens: "agents" });
  });
});

describe("usage limits keep to the budget", () => {
  test("a limit is ambient, like an agent finishing", () => {
    expect(isAmbient("limit:claude:personal:weekly")).toBe(true);
    expect(isAmbient("update")).toBe(true);
    expect(isAmbient("copied")).toBe(false);
    expect(isAmbient("battery")).toBe(false);
  });
  test("over a fullscreen window a limit waits; what you did still shows", () => {
    const limit = { kind: "limit:codex::5-hour" };
    expect(allowedMoment(limit, { muted: false, fullscreen: true })).toBe(false);
    expect(allowedMoment(limit, { muted: false, fullscreen: false })).toBe(true);
    expect(allowedMoment(limit, { muted: true, fullscreen: false })).toBe(false);
    expect(allowedMoment({ kind: "copied" }, { muted: false, fullscreen: true })).toBe(true);
    expect(allowedMoment({ kind: "agent", sticky: true }, { muted: false, fullscreen: true })).toBe(true);
  });
  test("with the split island the right capsule says it, not the centre", () => {
    expect(limitGoesTo(true)).toBe("capsule");
    expect(limitGoesTo(false)).toBe("notch");
  });
});

describe("what went wrong is never lost", () => {
  test("a question or a failure waits behind an open panel, an answer to a key press doesn't", () => {
    expect(outlasts({ kind: "agent", sticky: true })).toBe(true);
    expect(outlasts({ kind: "device", waits: true })).toBe(true);
    expect(outlasts({ kind: "error" })).toBe(true);
    expect(outlasts({ kind: "copied" })).toBe(false);
    expect(outlasts(null)).toBe(false);
  });
  test("a failure says what happened, what still stands, and offers one way on beside Close", () => {
    let again = 0;
    const c = failedCard({ key: "note", label: "Couldn’t save note", still: "Not lost: milk", act: ["Try again", () => { again++; }] }, 7);
    expect([c.title, c.sub, c.ok, c.failed]).toEqual(["Couldn’t save note", "Not lost: milk", false, true]);
    expect([c.act.secondary?.[0], c.act.primary[0]]).toEqual(["Try again", "Close"]);
    c.act.secondary?.[1]();
    expect(again).toBe(1);
  });
  test("every failure in the services says what still stands, and none names a helper, a status or a path", () => {
    const dir = new URL("../../shell/services/", import.meta.url);
    let found = 0;
    for (const f of readdirSync(dir).filter(x => x.endsWith(".qml"))) {
      const src = readFileSync(new URL(f, dir), "utf8");
      for (const part of src.split("Moments.failed(").slice(1)) {
        const call = part.slice(0, part.indexOf(");"));
        found++;
        expect(call, f).toContain("still:");
        for (const words of call.match(/"[^"]*"/g) || []) expect(words, f).not.toMatch(/exit|kuwai-|awww|\bcode \d|\/usr/i);
      }
    }
    expect(found).toBeGreaterThanOrEqual(8);
  });
});

test("a share is announced once when it starts and once when it ends", () => {
    expect(shareMoment(true, false)).toBeNull();
    expect(shareMoment(false, false)).toEqual({ kind: "focus", glyph: "screencast", label: "Sharing ended", value: "Notifications are back" });
    expect(shareMoment(false, true).value).toBe("Do Not Disturb is still on");
});
