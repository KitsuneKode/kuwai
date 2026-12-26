import { describe, expect, test } from "bun:test";
import { readFileSync } from "node:fs";
import { functions } from "../helpers/qml.mjs";
import * as Hygiene from "../../shell/services/memoryHygiene.mjs";
import * as ClipState from "../../shell/services/clipstate.mjs";
import * as Caches from "../../shell/services/caches.mjs";

const read = p => readFileSync(new URL("../../" + p, import.meta.url), "utf8");
const MIN = 60 * 1000;

describe("idle gc policy", () => {
  const at = (over = {}) => Object.assign({ away: true, awaySince: 1_000_000, lastGcAt: 0, now: 1_000_000 + 2 * MIN }, over);

  test("never while the session is in use", () => {
    expect(Hygiene.gcDue(at({ away: false }))).toBe(false);
    expect(Hygiene.gcDue(at({ awaySince: 0 }))).toBe(false);
    expect(Hygiene.gcDue(at({ busy: true }))).toBe(false);
  });

  test("waits for the lock or the screensaver to settle before the first collection", () => {
    expect(Hygiene.gcDue(at({ now: 1_000_000 + Hygiene.GC_SETTLE_MS - 1 }))).toBe(false);
    expect(Hygiene.gcDue(at({ now: 1_000_000 + Hygiene.GC_SETTLE_MS }))).toBe(true);
  });

  test("at most once every ten minutes", () => {
    const now = 1_000_000 + 30 * MIN;
    expect(Hygiene.GC_MIN_GAP_MS).toBe(10 * MIN);
    expect(Hygiene.gcDue(at({ now, lastGcAt: now - 9 * MIN }))).toBe(false);
    expect(Hygiene.gcDue(at({ now, lastGcAt: now - 10 * MIN }))).toBe(true);
  });

  test("a day with long away stretches collects a bounded number of times", () => {
    let away = false, awaySince = 0, lastGcAt = 0, runs = 0;
    const day = 24 * 60;
    for (let m = 0; m < day; m++) {
      const want = (m % 120) >= 60;
      if (want !== away) { away = want; awaySince = away ? m * MIN : 0; }
      if (away && Hygiene.gcDue({ away, awaySince, lastGcAt, now: m * MIN })) { lastGcAt = m * MIN; runs++; }
    }
    expect(runs).toBeGreaterThan(0);
    expect(runs).toBeLessThanOrEqual(day / 10);
  });

  test("the shell asks only while away, on the shared minute, through the policy", () => {
    const shell = read("shell/shell.qml");
    expect(shell).toContain('import "services/memoryHygiene.mjs" as Hygiene');
    expect(shell).toContain("readonly property bool sessionAway: Saver.sessionAway");
    expect(shell).toContain("onSessionAwayChanged: awaySince = sessionAway ? Date.now() : 0");
    expect(shell).toMatch(/Timer \{\s*interval: Theme\.panelForgetMs\s*repeat: true\s*running: shellRoot\.sessionAway/);
    expect(shell).toMatch(/if \(!Hygiene\.gcDue\(\{[^}]*\}\)\) return;\s*shellRoot\.lastGcAt = now;\s*gc\(\);/);
  });
});

describe("the launcher made ready before its first opening", () => {
  const at = (over = {}) => Object.assign({ panel: "", away: false, met: false }, over);

  test("once, with nothing open, while the session is in use", () => {
    expect(Hygiene.launcherDue(at())).toBe(true);
    expect(Hygiene.launcherDue(at({ panel: "calendar" }))).toBe(false);
    expect(Hygiene.launcherDue(at({ away: true }))).toBe(false);
    expect(Hygiene.launcherDue(at({ met: true }))).toBe(false);
  });

  test("in the background, given back at once, and never beside an open panel", () => {
    const shell = read("shell/shell.qml");
    expect(shell).toContain("launcherAhead.loading = true");
    expect(shell).not.toContain("launcherAhead.active = true");
    expect(shell).toMatch(/onPanelChanged\(\) \{\s*if \(Island\.panel === ""\) return;\s*launcherAhead\.active = false;/);
    expect(shell).toMatch(/shellRoot\.launcherMet = true;\s*Qt\.callLater\(\(\) => \{ launcherAhead\.active = false; \}\);/);
    expect(shell).toMatch(/repeat: true\s*running: !shellRoot\.launcherMet/);
  });
});

describe("active-idle gc", () => {
  const at = (over = {}) => Object.assign({ idle: true, busy: false, lastGcAt: 1_000_000, now: 1_000_000 + 20 * MIN }, over);

  test("only after a pause in input, with nothing open", () => {
    expect(Hygiene.ACTIVE_GC_IDLE_S).toBe(45);
    expect(Hygiene.activeGcDue(at())).toBe(true);
    expect(Hygiene.activeGcDue(at({ idle: false }))).toBe(false);
    expect(Hygiene.activeGcDue(at({ busy: true }))).toBe(false);
  });

  test("at most once every fifteen minutes; the first pause after start may collect", () => {
    expect(Hygiene.ACTIVE_GC_GAP_MS).toBe(15 * MIN);
    expect(Hygiene.activeGcDue(at({ now: 1_000_000 + 15 * MIN - 1 }))).toBe(false);
    expect(Hygiene.activeGcDue(at({ now: 1_000_000 + 15 * MIN }))).toBe(true);
    expect(Hygiene.activeGcDue(at({ lastGcAt: 0 }))).toBe(true);
  });

  test("a ten-hour working day with a pause every few minutes collects a bounded number of times", () => {
    let lastGcAt = 0, runs = 0;
    for (let m = 0; m < 600; m++)
      if (m % 3 === 0 && Hygiene.activeGcDue({ idle: true, busy: m % 30 === 0, lastGcAt, now: (m + 1) * MIN })) { lastGcAt = (m + 1) * MIN; runs++; }
    expect(runs).toBeGreaterThan(10);
    expect(runs).toBeLessThanOrEqual(600 / 15 + 1);
  });

  test("the shell watches for a pause with an idle monitor, no polling timer, and skips while away or busy", () => {
    const shell = read("shell/shell.qml");
    const block = shell.slice(shell.indexOf("IdleMonitor {"), shell.indexOf("property string _fontSyncSig"));
    expect(block).toContain("timeout: Hygiene.ACTIVE_GC_IDLE_S");
    expect(block).toContain("respectInhibitors: false");
    expect(block).toContain("idle: isIdle && !shellRoot.sessionAway");
    expect(block).toContain('busy: Island.panel !== "" || Clipboard.open || Notifs.centerOpen');
    expect(block).toMatch(/if \(!Hygiene\.activeGcDue\(\{[^}]*\}\)\) return;\s*shellRoot\.lastGcAt = now;\s*gc\(\);/);
    expect(block).not.toContain("Timer");
  });
});

describe("capped caches on insert", () => {
  test("putCapped keeps the new key and the newest others, dropping gone ones first", () => {
    const live = ["5", "4", "3", "2", "1"];
    expect(Hygiene.putCapped({ a: 1 }, "b", 2, [], 3)).toEqual({ a: 1, b: 2 });
    const m = { "1": "one", "2": "two", "3": "three", gone: "x" };
    const out = Hygiene.putCapped(m, "5", "five", live, 3);
    expect(Object.keys(out).sort()).toEqual(["2", "3", "5"]);
    expect(out["5"]).toBe("five");
    expect(m).toEqual({ "1": "one", "2": "two", "3": "three", gone: "x" });
    expect(Hygiene.putCapped({ x: 1 }, "y", 2, [], 1)).toEqual({ y: 2 });
    expect(Hygiene.putCapped({}, "only", 1, [], 0)).toEqual({ only: 1 });
  });

  test("the clipboard holds file details for at most FILE_INFO_CAP entries the moment one arrives", () => {
    const owner = {};
    const raw = Array.from({ length: 200 }, (_, i) => ({ id: String(200 - i), pin: "" }));
    let reply = null;
    const fileInfo = {};
    for (const e of raw.slice(0, Hygiene.FILE_INFO_CAP)) fileInfo[e.id] = [];
    const s = functions("shell/services/Clipboard.qml", ["files", "ref"], {
      Hygiene, fileInfo, previewOwners: { "1": owner }, liveRefs: () => raw.map(e => e.id), capture: (args, cb) => { reply = cb; },
    });
    const got = [];
    s.files({ id: "1", pin: "" }, d => got.push(d));
    reply(JSON.stringify([{ path: "/x" }]));
    expect(Object.keys(s.fileInfo)).toHaveLength(Hygiene.FILE_INFO_CAP);
    expect(s.fileInfo["1"]).toEqual([{ path: "/x" }]);
    expect(s.fileInfo["200"]).toBeDefined();
    expect(got).toEqual([[{ path: "/x" }]]);
  });
});

describe("closed island panels are unloaded", () => {
  const body = read("shell/modules/island/IslandBody.qml");
  const loader = body.slice(body.indexOf("id: panelLoader"));
  const expr = loader.match(/\n\s*active: ([^\n]+)/)[1];
  const active = (panelHere, shownPanel, panel, pv) =>
    new Function("win", "Island", "pv", "return " + expr)({ panelHere, shownPanel }, { panel }, { value: pv });

  test("the loader follows the open panel and the closing spring only", () => {
    expect(active(true, "usage", "usage", 1)).toBe(true);
    expect(active(false, "usage", "", 0.5)).toBe(true);
    expect(active(false, "usage", "", 0.005)).toBe(false);
    expect(active(false, "settings", "", 0)).toBe(false);
  });

  test("the panel's measured size outlives the panel, so it reopens at its size", () => {
    const bar = read("shell/modules/island/IslandBar.qml");
    expect(bar).toContain("property var panelSizes: ({})");
    expect(bar).toMatch(/if \(panelSizes\[name\]\) return panelSizes\[name\];/);
  });
});

describe("bounded lists and maps", () => {
  test("capOldest keeps the newest and hands back what it drops", () => {
    const list = Array.from({ length: 120 }, (_, i) => i);
    const c = Hygiene.capOldest(list, 50);
    expect(c.kept).toHaveLength(50);
    expect(c.kept[0]).toBe(70);
    expect(c.dropped).toHaveLength(70);
    const small = [1, 2];
    expect(Hygiene.capOldest(small, 50).kept).toBe(small);
    expect(Hygiene.capOldest(small, 50).dropped).toEqual([]);
  });

  test("keepLive leaves an unchanged map alone and forgets gone keys", () => {
    const m = { a: 1, b: 2 };
    expect(Hygiene.keepLive(m, ["a", "b", "c"])).toBe(m);
    expect(Hygiene.keepLive(m, ["b"])).toEqual({ b: 2 });
  });

  test("the clipboard keeps file details for at most FILE_INFO_CAP entries and no retry clock for a gone one", () => {
    const s = functions("shell/services/Clipboard.qml", ["setRaw", "liveRefs", "pruneCaches", "ref"], {
      ClipState, Caches, Hygiene, raw: [], items: [], holds: ClipState.empty(), pins: [],
      renders: {}, thumbs: {}, pending: {}, fileInfo: {}, thumbRetryAt: {}, renderCap: 100,
    });
    const entries = Array.from({ length: 750 }, (_, i) => ({ id: String(750 - i), pin: "", preview: "f" + i, kind: "files" }));
    for (const e of entries) s.fileInfo[e.id] = [{ path: "/x/" + e.id }];
    s.thumbRetryAt = { gone: 1, "750": 2 };
    s.setRaw(entries);
    expect(Object.keys(s.fileInfo).length).toBe(Hygiene.FILE_INFO_CAP);
    expect(s.fileInfo["750"]).toBeDefined();
    expect(s.thumbRetryAt).toEqual({ "750": 2 });
  });

  test("at SNOOZED_CAP a new snooze is refused: no reminder is ever dropped, the notification stays put", () => {
    const released = [], shown = [];
    const waiting = Array.from({ length: Hygiene.SNOOZED_CAP }, (_, i) => ({ id: i }));
    const item = { id: "new", popup: true };
    const notifs = { items: [item], snoozed: waiting.slice(), saved: 0, save() { this.saved++; }, release(i) { released.push(i); } };
    const Moments = { show(m) { shown.push(m); } };
    const s = functions("shell/services/NotifsHold.qml", ["snooze"], { hold: { notifs }, Hygiene, Moments, Theme: { textPrimary: "#fff" } });
    expect(s.snooze(item, 123)).toBe(false);
    expect(notifs.snoozed).toEqual(waiting);
    expect(notifs.items).toEqual([item]);
    expect(item.popup).toBe(true);
    expect(item.snoozedUntil).toBeUndefined();
    expect(released).toEqual([]);
    expect(notifs.saved).toBe(0);
    expect(shown).toHaveLength(1);
    expect(shown[0].label).toBe("Can't snooze");
  });

  test("under the cap a snooze lands, and snoozing an already snoozed one again only moves it", () => {
    const notifs = { items: [], snoozed: Array.from({ length: Hygiene.SNOOZED_CAP - 1 }, (_, i) => ({ id: i })), save() {}, release() {} };
    const s = functions("shell/services/NotifsHold.qml", ["snooze"], { hold: { notifs }, Hygiene, Moments: { show() {} }, Theme: {} });
    const item = { id: "new" };
    notifs.items = [item];
    expect(s.snooze(item, 123)).toBe(true);
    expect(notifs.snoozed).toHaveLength(Hygiene.SNOOZED_CAP);
    expect(notifs.snoozed[notifs.snoozed.length - 1]).toBe(item);
    expect(notifs.items).toEqual([]);
    expect(item.snoozedUntil).toBe(123);
    const again = notifs.snoozed[0];
    expect(s.snooze(again, 456)).toBe(true);
    expect(notifs.snoozed).toHaveLength(Hygiene.SNOOZED_CAP);
    expect(notifs.snoozed[notifs.snoozed.length - 1]).toBe(again);
    expect(Hygiene.snoozeFits(Hygiene.SNOOZED_CAP - 1)).toBe(true);
    expect(Hygiene.snoozeFits(Hygiene.SNOOZED_CAP)).toBe(false);
  });

  test("snoozeHour only says Snoozed when the snooze landed", () => {
    const n = read("shell/services/Notifs.qml");
    expect(n).toContain("if (!snooze(item, first.until)) return;");
    expect(n).toContain("function snooze(item, until) { return holdCtl.snooze(item, until); }");
  });

  test("notification history stays inside its caps", () => {
    const n = read("shell/services/Notifs.qml");
    expect(n).toContain("readonly property int maxItems: 200");
    expect(n).toContain("readonly property int perApp: 50");
    expect(n).toContain("readonly property int liveMax: 24");
  });
});
