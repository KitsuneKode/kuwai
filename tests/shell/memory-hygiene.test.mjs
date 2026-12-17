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

  test("snoozing past SNOOZED_CAP releases the oldest snooze", () => {
    const released = [];
    const notifs = {
      items: [], snoozed: Array.from({ length: Hygiene.SNOOZED_CAP }, (_, i) => ({ id: i })),
      save() {}, release(i) { released.push(i); },
    };
    const s = functions("shell/services/NotifsHold.qml", ["snooze"], { hold: { notifs }, Hygiene });
    const item = { id: "new" };
    s.snooze(item, 123);
    expect(notifs.snoozed).toHaveLength(Hygiene.SNOOZED_CAP);
    expect(notifs.snoozed[notifs.snoozed.length - 1]).toBe(item);
    expect(released.map(i => i.id)).toEqual([0]);
    expect(item.snoozedUntil).toBe(123);
  });

  test("notification history stays inside its caps", () => {
    const n = read("shell/services/Notifs.qml");
    expect(n).toContain("readonly property int maxItems: 200");
    expect(n).toContain("readonly property int perApp: 50");
    expect(n).toContain("readonly property int liveMax: 24");
  });
});
