import { expect, test } from "bun:test";
import { readFileSync } from "node:fs";
import { shapeKiroUsage } from "../../bin/kuwai_kiro_usage.mjs";
import * as U from "../../shell/services/usage.mjs";
import { functions } from "../helpers/qml.mjs";

const day = 86400;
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
    "poolOf", "stateOf", "brandFor", "tintFor"], { U, providers: [provider], now, threshold: 0.8,
    Agents: { providerId: x => x }, brandDir: "brands", Theme: { brandTint: { kiro: "#9046ff" } } });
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
    "poolOf", "hintLapse", "brandFor"], { U, providers, now: clock, checkedAt: clock - 4 * day * 1000,
    source: "t3-cached", away: false, Settings: { limitLapseHints: true }, Notifs: {}, pastSleepAt: () => false,
    Agents: { providerId: x => x }, brandDir: "brands", Theme: {}, Dates: { weekdayTime: () => "Fri 12:00" },
    Moments: { show: m => shown.push(m) } });
  for (const key of ["accountsBy", "longLimits", "lapsing", "firstUse"]) l[key] = binding(service, key, l);
  expect(l.firstUse.kiro.key).toBe("kiro:1");
  expect(l.hintLapse({})).toBeTrue();
  expect(shown[0]).toMatchObject({ image: "brands/kiro.svg", label: "Kiro kiroween-20-26", value: "45% left · expires Fri 12:00" });
});
