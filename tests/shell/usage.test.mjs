// The Usage panel's forecast and freshness. `bun test tests/shell/usage.test.mjs`
import { describe, expect, test } from "bun:test";
import * as U from "../../shell/services/usage.mjs";
import { functions } from "../helpers/qml.mjs";
import { readFileSync } from "node:fs";

const { elapsed, runsOut, span, freshness, sourceName } = U;
const MIN = 60000, H = 60 * MIN, now = 1_800_000_000_000;
// A window `gone` into its `len`, with `used` % spent.
const win = (len, gone, used) => ({ used, durationMins: len / MIN, resetsAt: now + (len - gone) });

describe("runsOut: will it be spent before it resets?", () => {
  test("half the session used in the first fifth of it: out in 1 h, 3 h early", () => {
    const r = runsOut(win(5 * H, 1 * H, 50), now);
    expect(Math.round(r.inMs / MIN)).toBe(60);
    expect(Math.round(r.earlyMs / H)).toBe(3);
  });
  test("spending evenly, or slower, is no news", () => {
    expect(runsOut(win(5 * H, 2.5 * H, 50), now)).toBe(null);
    expect(runsOut(win(5 * H, 4 * H, 30), now)).toBe(null);
  });
  test("a little early is not worth a line (under 5 % of the window)", () => {
    // 52 % at the half-way mark: out about 12 min before a 5-hour reset.
    expect(runsOut(win(5 * H, 2.5 * H, 52), now)).toBe(null);
  });
  test("too soon to tell: the window just began, or nearly nothing is used", () => {
    expect(runsOut(win(5 * H, 5 * MIN, 20), now)).toBe(null);          // 5 minutes in
    expect(runsOut(win(7 * 24 * H, 6 * H, 9), now)).toBe(null);        // 3.6 % of a week
    expect(runsOut(win(7 * 24 * H, 2 * 24 * H, 4), now)).toBe(null);   // 4 % used
  });
  test("a week being spent twice as fast as it lasts", () => {
    const r = runsOut(win(7 * 24 * H, 2 * 24 * H, 60), now);
    expect(Math.round(r.inMs / H)).toBe(32);                           // 40 % left at 30 %/day
    expect(Math.round(r.earlyMs / H)).toBe(88);
  });
  test("spent already, or missing what a forecast needs", () => {
    expect(runsOut(win(5 * H, 1 * H, 100), now)).toBe(null);
    expect(runsOut({ used: 50 }, now)).toBe(null);
    expect(runsOut({ used: 50, resetsAt: now + H }, now)).toBe(null);
    expect(runsOut(null, now)).toBe(null);
  });
  test("elapsed is the share of the window gone", () => {
    expect(elapsed(win(5 * H, 1 * H, 0), now)).toBeCloseTo(0.2);
    expect(elapsed({ used: 1 }, now)).toBe(-1);
  });
});

describe("words", () => {
  test("span: the two largest units", () => {
    expect(span(42 * MIN)).toBe("42m");
    expect(span(3 * H + 5 * MIN)).toBe("3h 5m");
    expect(span(2 * 24 * H + 4 * H + 59 * MIN)).toBe("2d 4h");
    expect(span(-5)).toBe("0m");
    expect(span(5 * H)).toBe("5h");
    expect(span(3 * 24 * H + 20 * MIN)).toBe("3d");
  });
  test("freshness: say the age only when it matters", () => {
    expect(freshness(now - 20 * 1000, now, "t3")).toEqual({ known: true, stale: false, old: false, age: "just now" });
    expect(freshness(now - 12 * MIN, now, "t3")).toEqual({ known: true, stale: false, old: false, age: "12m ago" });
    expect(freshness(now - 45 * MIN, now, "t3")).toEqual({ known: true, stale: true, old: false, age: "45m ago" });
    expect(freshness(now - 4 * H, now, "t3")).toEqual({ known: true, stale: true, old: true, age: "4h ago" });
    expect(freshness(now - 2 * MIN, now, "t3-cached").old).toBe(true);
    expect(freshness(0, now, "t3")).toEqual({ known: false, stale: false, old: false, age: "" });
  });
  test("sourceName", () => {
    expect(sourceName("t3")).toBe("T3 Code");
    expect(sourceName("kittymux")).toBe("kittymux");
    expect(sourceName("none")).toBe("");
  });
});

const D = 24 * H, WEEK = 7 * D;
const week = (leftHours, used = 20) => win(WEEK, WEEK - leftHours * H, used);
const session = (goneHours, used = 10) => win(5 * H, goneHours * H, used);
const account = (key, ...windows) => ({ key, windows });
const reserve = account("reserve", week(168, 0), session(0, 0));
const limits = "shell/services/Limits.qml";

describe("window schema and pools", () => {
  test.each([[0, 0], [0.004, 0.4], [0.01, 1], [0.47, 47], [1, 100]])("fraction %p maps explicitly to %p percent", (f, pct) => {
    expect(U.usedPct(f, true)).toBeCloseTo(pct);
    expect(U.usedPct(pct)).toBe(pct);
    expect(U.leftPct({ used: pct })).toBe(100 - pct);
  });
  test.each([
    [week(168, 0), true], [week(165, 0.49), true], [week(164, 0), false],
    [week(168, 0.5), false], [session(0.5, 0), true], [session(0.51, 0), false],
    [{ used: 0, resetsAt: now + H, kind: "weekly" }, false],
    [{ used: 0, durationMins: 300 }, false],
    [{ used: 0, durationMins: Infinity, resetsAt: now + H }, false],
  ])("unstarted %j is %p", (w, idle) => expect(U.unstarted(w, now)).toBe(idle));
  test.each([
    [session(1), false, D], [win(D, H, 0), false, D],
    [{ durationMins: 2880 }, true, D], [{ durationMins: 1440, kind: "weekly" }, false, D],
    [{ kind: "weekly" }, true, D], [{ kind: "monthly" }, true, D],
    [{ kind: "session" }, false, D], [win(30 * D, D, 25), true, 3 * D],
    [win(10 * D, D, 25), true, 1.2 * D],
  ])("duration before kind %j", (w, long, horizon) => {
    expect(U.isLong(w)).toBe(long);
    expect(U.horizon(w)).toBe(horizon);
  });
  test("Cursor seven-day monthly is a week", () => {
    const w = Object.assign(week(20), { kind: "monthly" });
    expect(U.period(w)).toBe("weekly");
    expect(U.horizon(w)).toBe(D);
    expect(U.expiring([w], now).left).toBe(80);
  });
  test("Fable and shared Claude and GPT are distinct pools, neither blocks a weekly limit", () => {
    const l = functions(limits, ["poolOf", "stateOf", "windowLabel"], { U });
    const fable = Object.assign(week(7, 100), { id: "seven_day_fable", label: "Weekly" });
    const shared = Object.assign(week(12), { label: "Claude and GPT weekly" });
    const gate = week(20);
    expect(l.poolOf(fable)).toBe(l.poolOf({ label: "Fable" }));
    expect(l.poolOf(fable)).toBe("Fable");
    expect(l.windowLabel(fable)).toBe("Fable · Weekly");
    expect(U.longOf([fable, shared, gate])).toBe(gate);
    expect(U.expiring([fable, shared, gate], now).left).toBe(80);
    expect(l.poolOf(shared)).toBe("Claude & GPT");
    expect(l.poolOf(shared)).toBe(l.poolOf({ label: "Claude & GPT · Weekly" }));
    expect(l.stateOf([{ window: fable, level: "exhausted" }, { window: shared }]).partial).toBe(true);
    expect(U.accountWindows([fable, shared, gate])).toEqual([gate]);
    expect(U.accountWindows([shared, fable])).toEqual([shared]);
    expect(U.longOf([session(1), gate, win(30 * D, D, 20)]).durationMins).toBe(43200);
    expect(U.longOf([session(1)])).toBeNull();
  });
});

describe("expiring usable quota", () => {
  test.each([
    [[week(24, 47)], true], [[week(25, 0)], false], [[week(0)], false],
    [[week(1)], true], [[week(0.99)], false], [[week(16, 71)], false],
    [[week(24, 65)], false], [[week(24, 60)], true],
    [[week(3), session(2, 100)], false], [[week(4), session(2, 100)], true],
    [[week(16), { used: 100 }], false], [[week(168, 0)], false],
    [[{ kind: "monthly", used: 70, resetsAt: now + D }], true],
    [[session(2)], false], [[win(30 * D, 27 * D, 20)], true],
  ])("expiration %j is %p", (ws, expected) => expect(!!U.expiring(ws, now)).toBe(expected));
  test("subtract the longest concurrent block, never add them", () => {
    const ws = [week(15, 47), session(1, 100), session(2, 100), session(6, 100)];
    expect(U.blockedFor(ws, now)).toBe(4 * H);
    expect(U.blockedFor([{ used: 100 }], now)).toBe(Infinity);
    expect(U.blockedFor([session(6, 100)], now)).toBe(0);
    const p = U.expiring(ws, now);
    expect(p.left).toBe(53);
    expect(p.inMs).toBe(15 * H);
    expect(p.usableMs).toBe(11 * H);
    expect(p.lapse).toBeCloseTo(53 - 47 * 11 / 153);
  });
});

describe("which account to use", () => {
  const pick = account("pick", week(15, 47));
  const active = account("using", week(108, 10), session(1));
  const blocked = account("out", week(5), session(2, 100));
  test.each([
    [[], ""], [[reserve, pick], ""], [[blocked], "out"],
    [[active, account("newer", session(0.5, 99.5))], "using"],
    [[active, account("newer", session(0.5, 1))], "newer"],
    [[account("idle", session(2, 0.9), session(6), win(D, H, 20))], ""],
  ])("active session %j", (accounts, key) => expect(U.activeOf(accounts, now)).toBe(key));
  test.each([
    [[pick], null], [[reserve, reserve], null], [[pick, blocked], null],
    [[pick, reserve], "pick"], [[active, reserve], null], [[pick, active, blocked], "pick"],
    [[pick, account("close", week(39), session(1))], null],
    [[pick, account("far", week(41), session(1))], "pick"],
    [[pick, account("near", week(23, 5))], "near"],
    [[pick, account("later", week(24, 5))], "pick"],
    [[account("burn", week(100, 60)), reserve], null],
    [[account("low", week(2, 91)), reserve], null],
    [[account("calendar", { kind: "weekly", resetsAt: now + D, used: 90 }), reserve], "calendar"],
    [[account("old", week(-1)), reserve], null],
  ])("use first %j", (accounts, key) => {
    const r = U.useFirst(accounts, now);
    expect(r && r.key).toBe(key);
  });
  test("use first can be days away, before a lapse hint is due", () => {
    const r = U.useFirst([account("other", week(72, 10)), active], now);
    expect(r).toMatchObject({ key: "other", left: 90, inMs: 72 * H, aheadMs: 36 * H, active: "using" });
    expect(r.lapse).toBeCloseTo(82.5);
  });
});

function service() {
  const shown = [];
  const clock = new Date(2026, 11, 16, 12).getTime();
  const l = functions(limits, ["trackLapses", "hintLapse", "scan", "scheduleLapse", "pastSleepAt", "providerShort"], {
    now: clock, checkedAt: clock, source: "t3", U, shown, loaded: true, toldLoaded: true, told: {}, away: false,
    Notifs: { muted: false }, Settings: { sleepAt: "00:30", limitAlerts: true, limitLapseHints: true },
    Moments: { armed: true, show: (m, ms) => shown.push({ m, ms }) },
    Theme: { textSecondary: "secondary", markNewsMs: 4000 },
    Dates: { time: () => "09:40", weekdayTime: () => "Thu 09:40" }, brandFor: () => "logo",
    lapseWake: { start() { this.running = true; }, stop() { this.running = false; } },
    saveTold() {}, longLimits: [], lapsing: [], windows: [],
  });
  l.read = (used = 47, hours = 15, key = "work") => {
    const window = Object.assign(week(hours, used), { resetsAt: l.now + hours * H });
    const x = { window, key, level: "", acct: "codex|" + key, pid: "codex", provider: { label: "Codex" },
      account: {}, name: "Codex weekly", forecast: U.expiring([window], l.now) };
    l.longLimits = l.windows = [x];
    l.lapsing = x.forecast ? [x] : [];
    l.checkedAt = l.now;
  };
  l.read();
  return l;
}

describe("quiet lapse moments", () => {
  test("the main alert loop leaves lapse history intact through restarts, midnight and provider updates", () => {
    const l = service();
    l.scan();
    expect(l.shown).toEqual([{ m: { kind: "lapse:work", label: "Codex weekly", image: "logo", glyph: "gauge",
      value: "53% left · resets 09:40", ring: 0.53, tone: "secondary" }, ms: 4000 }]);
    l.told = JSON.parse(JSON.stringify(l.told));
    l.scan();
    expect(l.told.work).toBeUndefined();
    expect(l.told["lapse:work"].used).toBe(47);
    l.read(47, 12, "second");
    l.scan();
    l.now += 12 * H;
    l.read(47, 3);
    l.scan();
    expect(l.shown).toHaveLength(1);
  });
  test("two ignored periods silence the account until five more points are used", () => {
    const l = service(), ignored = "lapse-ignored:codex|work";
    for (const n of [1, 2]) {
      l.scan();
      expect(l.shown).toHaveLength(n);
      l.read(51.99);
      l.scan();
      l.now += D;
      l.read(47, 40);
      l.scan();
      expect(l.told[ignored]).toEqual({ n });
      l.now += D;
      l.read(47, 16);
    }
    l.scan();
    expect(l.shown).toHaveLength(2);
    expect(l.lapsing).toHaveLength(1);
    l.read(52, 16);
    l.scan();
    expect(l.told[ignored]).toEqual({ n: 0 });
    expect(l.shown).toHaveLength(3);
  });
  test("responding to the hint clears the streak before the reading rolls over", () => {
    const l = service(), ignored = "lapse-ignored:codex|work";
    l.told[ignored] = { n: 1 };
    l.scan();
    l.read(52);
    l.scan();
    l.now += D;
    l.read(1, 120);
    l.scan();
    expect(l.told[ignored]).toEqual({ n: 0 });
  });
  test.each(["muted", "fullscreen", "away", "alerts", "hints", "armed", "cached", "old", "account", "sleep"])("no hint under %s", gate => {
    const l = service();
    if (gate === "muted") l.Notifs.muted = true;
    if (gate === "fullscreen") l.Notifs.fullscreenNow = true;
    if (gate === "away") l.away = true;
    if (gate === "armed") l.Moments.armed = false;
    if (gate === "alerts") l.Settings.limitAlerts = false;
    if (gate === "hints") l.Settings.limitLapseHints = false;
    if (gate === "cached") l.source = "t3-cached";
    if (gate === "old") l.checkedAt -= 3 * H + 1;
    if (gate === "account") l.lapsing[0].account.checkedAt = l.now - 4 * H;
    if (gate === "sleep") l.Settings.sleepAt = "11:30";
    l.scan();
    expect(l.shown).toHaveLength(0);
    expect(l.told["lapse:work"]).toBeUndefined();
  });
  test("one wake at the next horizon, never a loop inside it", () => {
    const l = service();
    for (const [hours, wait] of [[72, 6 * H], [25, H], [24.00001, 1000], [24, 0], [15, 0], [168, 0]]) {
      l.read(0, hours);
      l.scheduleLapse();
      expect(l.lapseWake.running ? l.lapseWake.interval : 0).toBe(wait);
    }
  });
  test("schema exposes the separate opt out", () => {
    const schema = JSON.parse(readFileSync(new URL("../../shell/config/settings-schema.json", import.meta.url)));
    expect(schema.settings.find(s => s.key === "limitLapseHints")).toMatchObject({ type: "boolean", default: true, label: "Unused quota hints" });
  });
});

function binding(path, name, scope) {
  const source = readFileSync(new URL("../../" + path, import.meta.url), "utf8");
  const body = source.split("readonly property var " + name + ": {")[1].split("\n    }")[0];
  return new Function("scope", "with(scope) {" + body + "\n}")(scope);
}

test("the use-first scene folds reserves while keeping the active and expiring sections", () => {
  const scenes = JSON.parse(readFileSync(new URL("../ui/scenes.json", import.meta.url), "utf8"), (_, v) =>
    typeof v === "string" && v.startsWith("@now") ? now + Number(v.slice(4, -2)) : v).scenes;
  const providers = scenes.find(s => s.id === "usage/use-first").set.find(row => row[1] === "providers")[2];
  const l = functions(limits, ["accountKey", "accountLabel", "label", "alertKey", "providerShort", "shortName", "windowLabel", "poolOf", "stateOf"],
    { U, providers, now, threshold: 0.8, Agents: { providerId: x => x }, brandFor: () => "", tintFor: () => "" });
  const panel = "shell/modules/island/UsagePanel.qml";
  const scope = functions(panel, ["pid", "isClaude"], { Limits: l, Usage: U });
  function group() {
    for (const key of ["windows", "accountsBy", "longLimits", "lapsing", "firstUse"]) l[key] = binding(limits, key, l);
    return binding(panel, "groups", scope)[0];
  }
  const g = group();
  expect(g.rank).toBe(0);
  expect(g.lapse.forecast.left).toBe(53);
  expect(g.reserve).toEqual(["Codex-3", "Codex-4"]);
  expect(g.sections.map(s => s.tip)).toEqual(["Resets in 15h, 3d 21h before Codex-2", ""]);
  Object.assign(providers[0].accounts[1].windows[1], week(15, 47));
  group();
  expect(l.lapsing).toHaveLength(1);
  providers[0].accounts.splice(0, 2);
  const untouched = group();
  expect(untouched.sections).toHaveLength(2);
  expect(untouched.reserve).toEqual([]);
});
