import { expect, test } from "bun:test";
import { readFileSync } from "node:fs";
import { shapeKiroUsage } from "../../bin/kuwai_kiro_usage.mjs";
import * as R from "../../shell/config/agentRegistry.mjs";
import * as U from "../../shell/services/usage.mjs";
import { functions } from "../helpers/qml.mjs";

const day = 86400;
const art = { mark: n => R.iconOf(n) && "brands/" + R.iconOf(n) + ".svg", ink: n => R.tints()[R.agentId(n)] || "" };
const now = 1797500000000;
const bonus = { bonusCode: "season", displayName: " kiroween-20-26 ", status: "ACTIVE",
  currentUsage: 2193.32, usageLimit: 4000, expiresAt: 1798790400, redeemedAt: 1794794102.615 };
const trial = { bonusCode: "trial", bonusType: "FIRST_UPGRADE_TRIAL", displayName: "Trial credits", status: "ACTIVE",
  currentUsage: 0, usageLimit: 500, expiresAt: 1826000904.26, redeemedAt: 1794464934.819 };
const monthly = { resourceType: "CREDIT", usageLimitWithPrecision: 50, currentUsageWithPrecision: 0, bonuses: [bonus, trial] };
const payload = { nextDateReset: 1798761600, subscriptionInfo: { subscriptionTitle: "KIRO FREE" },
  usageBreakdownList: [{ resourceType: "OTHER", usageLimit: 1 }, monthly] };
const shape = (overrides, profile, time = now) =>
  shapeKiroUsage({ ...payload, usageBreakdownList: [{ ...monthly, ...overrides }] }, profile, time);

test("Kiroween leads Monthly and an untouched trial only contributes to the note", () => {
  const a = shapeKiroUsage(payload, { key: "one", name: "Kiro" }, now);
  expect(a).toMatchObject({ driver: "kiro", key: "one", name: "Kiro", plan: "Free", checkedAt: now,
    note: "1,807 bonus · 50 monthly · 500 trial left" });
  expect(a.windows.map(w => w.label)).toEqual(["kiroween-20-26", "Monthly"]);
  expect(a.windows[0]).toMatchObject({ id: "bonus:season", kind: "monthly", resetsAt: 1798790400000 });
  expect(a.windows[0].used).toBeCloseTo(54.833, 6);
  expect(a.windows[0].durationMins).toBeCloseTo((bonus.expiresAt - bonus.redeemedAt) / 60, 6);
  expect(a.windows[1]).toMatchObject({ used: 0, resetsAt: 1798761600000, durationMins: 43200 });
});

test.each([["KIRO PRO", "Pro"], ["KIRO PRO+", "Pro+"], ["KIRO POWER", "Power"], ["  kiRo TEAM PLAN ", "Team Plan"]])(
  "normalizes %s", (subscriptionTitle, expected) => {
    expect(shapeKiroUsage({ subscriptionInfo: { subscriptionTitle }, usageBreakdown: [{ usageLimit: 50 }] }, {}, now).plan).toBe(expected);
  });

test("only the first large expiring pool jumps ahead of Monthly, regardless of duration", () => {
  const small = { ...bonus, bonusCode: "small", displayName: "", usageLimit: 50, currentUsage: 0, expiresAt: now / 1000 + day };
  const spentTrial = { ...trial, currentUsage: 5 };
  const a = shape({ bonuses: [spentTrial, small, bonus] });
  expect(a.windows.map(w => w.label)).toEqual(["kiroween-20-26", "Monthly", "Bonus", "Trial credits"]);
  expect(U.accountWindows(a.windows)).toEqual([a.windows[0]]);
  expect(U.longOf(a.windows)).toBe(a.windows[0]);
  expect(shape({ bonuses: [small] }).windows.map(w => w.label)).toEqual(["Monthly", "Bonus"]);
  expect(shape({ bonuses: [spentTrial] }).windows[0].label).toBe("Trial credits");
});

test("the 45 day boundary includes active free trials and precision beats rounded fields", () => {
  const freeTrialInfo = { freeTrialStatus: "ACTIVE", usageLimitWithPrecision: 100, currentUsageWithPrecision: 0,
    freeTrialExpiry: now / 1000 + 45 * day };
  const a = shape({ bonuses: [], freeTrialInfo, currentUsage: 50, currentUsageWithPrecision: 42.65, overageCharges: 1.2 });
  expect(a.note).toBe("7.4 monthly · 100 trial left · $1.20 overage");
  expect(a.windows[0]).toMatchObject({ label: "Trial credits", durationMins: 43200, used: 0 });
  expect(shape({ bonuses: [], freeTrialInfo }, {}, now - 1).windows).toHaveLength(1);
  expect(shape({ bonuses: [], freeTrialInfo: { ...freeTrialInfo, freeTrialStatus: "EXPIRED" } }).note).toBe("50 monthly left");
});

test("no invented quota and a spent bonus does not block the base", () => {
  expect(shapeKiroUsage({}, {}, now)).toBeNull();
  expect(shape({ usageLimitWithPrecision: 0, bonuses: [null, { ...bonus, status: "EXPIRED" }, { ...bonus, usageLimit: 0 }] })).toBeNull();
  const a = shape({ nextDateReset: -1, bonuses: [{ ...bonus, currentUsage: 4500 }] });
  expect(a.windows[0].used).toBe(100);
  expect(a.windows[1].resetsAt).toBeNull();
  expect(U.blockedFor(a.windows, now)).toBe(0);
  expect(U.longOf(a.windows)).toBe(a.windows[1]);
});

test("a reset or expiry reads the same as epoch seconds, epoch milliseconds or an ISO date", () => {
  const iso = new Date(1798761600000).toISOString();
  for (const nextDateReset of [1798761600, 1798761600000, "1798761600", iso])
    expect(shape({ nextDateReset }).windows.find(w => w.id === "kiro:monthly").resetsAt).toBe(1798761600000);
  for (const nextDateReset of [0, -5, "", "soon", true])
    expect(shape({ nextDateReset, bonuses: [] }).windows[0].resetsAt).toBeNull();
  const ms = { ...bonus, expiresAt: bonus.expiresAt * 1000, redeemedAt: new Date(bonus.redeemedAt * 1000).toISOString() };
  const a = shape({ bonuses: [ms] });
  expect(a.windows[0]).toMatchObject({ id: "bonus:season", resetsAt: 1798790400000 });
  expect(a.windows[0].durationMins).toBeCloseTo((bonus.expiresAt - bonus.redeemedAt) / 60, 2);
});

test("a free trial counts with plain usageLimit / currentUsage as well as the precise fields", () => {
  const freeTrialInfo = { freeTrialStatus: "ACTIVE", usageLimit: 100, currentUsage: 40, freeTrialExpiry: now / 1000 + 10 * day };
  const a = shape({ bonuses: [], freeTrialInfo });
  expect(a.note).toBe("50 monthly · 60 trial left");
  expect(a.windows[0]).toMatchObject({ label: "Trial credits", id: "bonus:free-trial", used: 40 });
  expect(shape({ bonuses: [], freeTrialInfo: { ...freeTrialInfo, usageLimit: 0 } }).note).toBe("50 monthly left");
});

test("two active bonuses with the same code keep separate windows", () => {
  const near = { ...bonus, currentUsage: 10, usageLimit: 20, expiresAt: now / 1000 + day };
  const a = shape({ bonuses: [bonus, near] });
  const ids = a.windows.map(w => w.id);
  expect(new Set(ids).size).toBe(ids.length);
  expect(ids).toContain("bonus:season");
  expect(ids).toContain("bonus:season:1");
  const nameless = { ...near, bonusCode: "", displayName: "" };
  const b = shape({ bonuses: [nameless, { ...nameless, currentUsage: 5 }] });
  expect(b.windows.map(w => w.id).filter(id => id.startsWith("bonus:"))).toEqual(["bonus:0", "bonus:1"]);
});

test("only a credit breakdown is read: an unrelated resource is never taken for the quota", () => {
  const other = { resourceType: "OTHER", usageLimit: 999, currentUsage: 1 };
  expect(shapeKiroUsage({ usageBreakdownList: [other] }, {}, now)).toBeNull();
  expect(shapeKiroUsage({ usageBreakdownList: [other, { resourceType: "SPEC", usageLimit: 5 }] }, {}, now)).toBeNull();
  expect(shapeKiroUsage({ usageBreakdown: other }, {}, now)).toBeNull();
  const vibe = { resourceType: "AGENTIC_REQUEST", unit: "INVOCATIONS", usageLimit: 50, currentUsage: 5, nextDateReset: 1798761600 };
  expect(shapeKiroUsage({ usageBreakdownList: [other, vibe] }, {}, now).note).toBe("45 monthly left");
  const credit = { resourceType: "CREDIT", usageLimit: 20, currentUsage: 0 };
  expect(shapeKiroUsage({ usageBreakdownList: [vibe, credit] }, {}, now).note).toBe("20 monthly left");
  expect(shapeKiroUsage({ usageBreakdownList: [null, "x", credit] }, {}, now).note).toBe("20 monthly left");
  expect(shapeKiroUsage({ usageBreakdown: [{ usageLimit: 50 }] }, {}, now).note).toBe("50 monthly left");
});

const service = "shell/services/Limits.qml";
const panel = "shell/modules/island/UsagePanel.qml";
function binding(path, prop, scope) {
  const source = readFileSync(new URL("../../" + path, import.meta.url), "utf8");
  const body = source.split("readonly property var " + prop + ": {")[1].split("\n    }")[0];
  return new Function("scope", "with(scope) {" + body + "\n}")(scope);
}

test("the Kiro card, use-first choice and lapse refer to the expiring profile and pool", () => {
  const near = { ...bonus, expiresAt: now / 1000 + day, redeemedAt: now / 1000 - 12 * day };
  const accounts = [shape({}, { key: "a", name: "Kiro" }), shape({ bonuses: [near, trial] }, { key: "b", name: "Kiro-2" })];
  for (const account of accounts) account.direct = true;
  const provider = { driver: "kiro", label: "Kiro", accounts };
  const l = functions(service, ["accountKey", "accountLabel", "label", "alertKey", "providerShort", "shortName", "windowLabel",
    "poolOf", "stateOf", "brandFor", "tintFor"], { U, R, providers: [provider], now, threshold: 0.8,
    Agents: { providerId: x => x }, AgentArt: art, Theme: {} });
  expect(l.providerShort(provider)).toBe("Kiro");
  expect(l.brandFor(provider)).toBe("brands/kiro.svg");
  expect(l.tintFor(provider)).toBe("#9046ff");
  expect(U.useFirst(accounts, now)?.key).toBe("b");
  expect(U.lapse(U.longOf(accounts[1].windows), now)?.left).toBeCloseTo(45.167, 5);
  for (const key of ["windows", "accountsBy", "longLimits", "lapsing", "firstUse"]) l[key] = binding(service, key, l);
  const g = binding(panel, "groups", functions(panel, ["pid", "isClaude"], { Limits: l, Usage: U }))[0];
  expect(g.sections.map(s => s.name)).toEqual(["Kiro", "Kiro-2"]);
  expect(g.sections[1].tip).toContain("Expires first");
  expect(g.sections[0].rows[0].label).toBe("kiroween-20-26");
  expect(g.sections[1].note).toBe(accounts[1].note);
  expect(g.lapse.account.name).toBe("Kiro-2");
});

test("the staged profile still gets a bonus expiry moment when T3 is cached", () => {
  const clock = new Date(2026, 11, 17, 12).getTime();
  const scenes = JSON.parse(readFileSync(new URL("../ui/scenes.json", import.meta.url), "utf8"), (_, v) =>
    typeof v === "string" && v.startsWith("@now") ? clock + Number(v.slice(4, -2)) : v).scenes;
  const providers = scenes.find(s => s.id === "usage/kiro").set.find(row => row[1] === "providers")[2];
  const shown = [];
  const l = functions(service, ["accountKey", "accountLabel", "label", "alertKey", "providerShort", "shortName", "windowLabel",
    "poolOf", "hintLapse", "brandFor"], { U, R, providers, now: clock, checkedAt: clock - 4 * day * 1000,
    source: "t3-cached", away: false, Settings: { limitLapseHints: true }, Notifs: {}, pastSleepAt: () => false,
    Agents: { providerId: x => x }, AgentArt: art, Theme: {}, Dates: { weekdayTime: () => "Fri 12:00" },
    Moments: { show: m => shown.push(m) } });
  for (const key of ["accountsBy", "longLimits", "lapsing", "firstUse"]) l[key] = binding(service, key, l);
  expect(l.firstUse.kiro.key).toBe("kiro:1");
  expect(l.hintLapse({})).toBeTrue();
  expect(shown[0]).toMatchObject({ image: "brands/kiro.svg", label: "Kiro kiroween-20-26", value: "45% left · expires Fri 12:00" });
});
