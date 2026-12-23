import { describe, expect, test } from "bun:test";
import { readFileSync } from "node:fs";
import {
  MAX_HELD, READ_MS, STALE_MS, classOfCard, classOfPeek, dwell, entry, fresh, hold, keeps, louder, obscured, order, priorityOf, release, resume, yields
} from "../../shell/services/cardDeferral.mjs";

const read = (/** @type {string} */ f) => readFileSync(new URL("../../" + f, import.meta.url), "utf8");
const T0 = 1_800_000_000_000;

function island() {
  const s = {
    cover: { authShowing: false, panelOpen: false, centerOpen: false },
    card: /** @type {any} */ (null), cardAt: 0, dwellMs: 0, ticking: false,
    held: /** @type {any[]} */ ([]), now: T0,
    get hidden() { return obscured(s.cover); },
    show(/** @type {any} */ c, /** @type {number} */ ms) {
      const e = entry(c.key, classOfCard(c), s.now, ms, c, c.sticky);
      if (s.hidden) { s.held = hold(s.held, e, s.now); return true; }
      s.card = c; s.cardAt = s.now; s.dwellMs = ms; s.ticking = true;
      return true;
    },
    setCover(/** @type {any} */ c) {
      const was = s.hidden;
      Object.assign(s.cover, c);
      if (s.hidden && !was) { s.ticking = false; return; }
      if (!s.hidden && was) {
        const cur = s.card ? entry(s.card.key, classOfCard(s.card), s.cardAt, s.dwellMs, s.card, s.card.sticky) : null;
        const r = resume(cur, s.held, s.now);
        s.held = r.rest;
        if (!r.show) { s.card = null; s.ticking = false; return; }
        if (r.show.payload !== s.card) { s.card = r.show.payload; s.cardAt = s.now; }
        s.dwellMs = dwell(r.show.ms); s.ticking = true;
      }
    },
    expire() {
      s.card = null; s.ticking = false;
      if (s.hidden) return;
      const r = release(s.held, s.now);
      s.held = r.rest;
      if (r.next) s.show(r.next.payload, dwell(r.next.ms));
    },
    wait(/** @type {number} */ ms) { s.now += ms; }
  };
  return s;
}

const headphones = { key: "output:jbl", kind: "output", title: "JBL Tune", sub: "Play on headphones?" };
const buds = { key: "pixel buds", link: "bluetooth", title: "Pixel Buds", state: "Connected" };
const power = { key: "power", kind: "power", title: "Charging" };
const alarm = { key: "alarm", kind: "alarm", sticky: true, title: "Gym" };

describe("what covers the island", () => {
  test("a password prompt, a panel or the center", () => {
    expect(obscured({ authShowing: true })).toBe(true);
    expect(obscured({ panelOpen: true })).toBe(true);
    expect(obscured({ centerOpen: true })).toBe(true);
    expect(obscured({})).toBe(false);
    expect(obscured(null)).toBe(false);
  });
});

describe("classes and priority", () => {
  test("alarm > OTP > output and devices > the rest", () => {
    expect(classOfCard(alarm)).toBe("alarm");
    expect(classOfCard({ kind: "reminder" })).toBe("alarm");
    expect(classOfCard({ kind: "timer" })).toBe("alarm");
    expect(classOfCard(headphones)).toBe("output");
    expect(classOfCard(buds)).toBe("device");
    expect(classOfCard(power)).toBe("device");
    expect(classOfCard({ key: "drive:/dev/sdb1" })).toBe("device");
    expect(classOfCard({ key: "update", kind: "update" })).toBe("normal");
    expect(classOfCard(null)).toBe("normal");
    expect(classOfPeek({}, true)).toBe("otp");
    expect(classOfPeek({ critical: true }, false)).toBe("alarm");
    expect(classOfPeek({}, false)).toBe("normal");
    expect(priorityOf("alarm")).toBeLessThan(priorityOf("otp"));
    expect(priorityOf("otp")).toBeLessThan(priorityOf("output"));
    expect(priorityOf("output")).toBe(priorityOf("device"));
    expect(priorityOf("device")).toBeLessThan(priorityOf("normal"));
  });
  test("held cards come back most urgent first, then oldest first", () => {
    let q = [];
    q = hold(q, entry("n", "normal", T0, 4000, "n"), T0);
    q = hold(q, entry("d", "device", T0 + 1, 4000, "d"), T0);
    q = hold(q, entry("o", "otp", T0 + 2, 5000, "o"), T0);
    q = hold(q, entry("a", "alarm", T0 + 3, 8000, "a"), T0);
    expect(q.map(e => e.key)).toEqual(["a", "o", "d", "n"]);
    expect(order([entry("x", "device", T0 + 5, 0, 0), entry("y", "device", T0, 0, 0)]).map(e => e.key)).toEqual(["y", "x"]);
  });
  test("the queue is bounded and drops the least urgent", () => {
    let q = [];
    for (let i = 0; i < 6; i++) q = hold(q, entry("n" + i, "normal", T0 + i, 4000, i), T0);
    q = hold(q, entry("otp", "otp", T0 + 9, 5000, "otp"), T0);
    expect(q.length).toBe(MAX_HELD);
    expect(q[0].key).toBe("otp");
    expect(q.map(e => e.key)).not.toContain("n5");
  });
  test("the same key again replaces what was held", () => {
    let q = hold([], entry("output:jbl", "output", T0, 12000, 1), T0);
    q = hold(q, entry("output:jbl", "output", T0 + 10, 12000, 2), T0 + 10);
    expect(q.length).toBe(1);
    expect(q[0].payload).toBe(2);
  });
});

describe("a password prompt holds the cards", () => {
  test("Play on headphones during polkit, then cancel: it appears with a full dwell", () => {
    const s = island();
    s.setCover({ authShowing: true });
    s.show(headphones, 12000);
    expect(s.card).toBe(null);
    s.wait(8000);
    s.setCover({ authShowing: false });
    expect(s.card).toBe(headphones);
    expect(s.ticking).toBe(true);
    expect(s.dwellMs).toBe(12000);
  });
  test("a short device card gets at least a readable dwell after submit", () => {
    const s = island();
    s.setCover({ authShowing: true });
    s.show(buds, 2600);
    s.wait(15000);
    s.setCover({ authShowing: false });
    expect(s.card).toBe(buds);
    expect(s.dwellMs).toBe(READ_MS);
  });
  test("a card already showing pauses, then gets a fresh dwell", () => {
    const s = island();
    s.show(power, 2500);
    s.wait(1000);
    s.setCover({ panelOpen: true });
    expect(s.ticking).toBe(false);
    s.wait(20000);
    s.setCover({ panelOpen: false });
    expect(s.card).toBe(power);
    expect(s.ticking).toBe(true);
    expect(s.dwellMs).toBe(READ_MS);
  });
  test("an alarm held behind a panel goes before the paused device card", () => {
    const s = island();
    s.show(buds, 4000);
    s.setCover({ panelOpen: true });
    s.show(alarm, 8000);
    s.setCover({ panelOpen: false });
    expect(s.card).toBe(alarm);
    expect(s.held.map(e => e.key)).toEqual(["pixel buds"]);
    s.expire();
    expect(s.card).toBe(buds);
  });
  test("every cover must clear first", () => {
    const s = island();
    s.setCover({ authShowing: true, centerOpen: true });
    s.show(headphones, 12000);
    s.setCover({ authShowing: false });
    expect(s.card).toBe(null);
    s.setCover({ centerOpen: false });
    expect(s.card).toBe(headphones);
  });
});

describe("stale cards", () => {
  test("a card held over 90 s is dropped, not replayed", () => {
    const s = island();
    s.setCover({ panelOpen: true });
    s.show(buds, 4000);
    s.wait(STALE_MS + 1);
    s.setCover({ panelOpen: false });
    expect(s.card).toBe(null);
    expect(s.held).toEqual([]);
  });
  test("a paused card older than 90 s goes too, the fresh one shows", () => {
    const s = island();
    s.show(power, 2500);
    s.setCover({ panelOpen: true });
    s.wait(60000);
    s.show(headphones, 12000);
    s.wait(40000);
    s.setCover({ panelOpen: false });
    expect(s.card).toBe(headphones);
  });
  test("a sticky alarm never goes stale", () => {
    const s = island();
    s.setCover({ authShowing: true });
    s.show(alarm, 8000);
    s.wait(10 * 60000);
    s.setCover({ authShowing: false });
    expect(s.card).toBe(alarm);
  });
  test("fresh() and release() skip what's stale", () => {
    const old = entry("o", "otp", T0, 5000, "o");
    const now = entry("n", "normal", T0 + STALE_MS, 5000, "n");
    expect(fresh([old, now], T0 + STALE_MS + 1).map(e => e.key)).toEqual(["n"]);
    expect(release([old, now], T0 + STALE_MS + 1).next?.key).toBe("n");
    expect(release([], T0).next).toBe(null);
  });
});

describe("OTP peeks", () => {
  test("an OTP arriving during a panel shows when it closes, before an ordinary peek", () => {
    const peekNormal = entry("chat", classOfPeek({}, false), T0, 5000, "chat");
    const peekCode = entry("code", classOfPeek({}, true), T0 + 2000, 5000, "code");
    const r = resume(peekNormal, [peekCode], T0 + 9000);
    expect(r.show?.key).toBe("code");
    expect(r.rest.map(e => e.key)).toEqual(["chat"]);
    expect(dwell(r.show?.ms || 0)).toBe(5000);
  });
  test("a copy-code peek is never lost to an 8 s password prompt", () => {
    const code = entry("code", "otp", T0, 5000, "code");
    expect(resume(code, [], T0 + 8000).show?.key).toBe("code");
  });
});

describe("the services use it", () => {
  const moments = read("shell/services/Moments.qml");
  const notifs = read("shell/services/Notifs.qml");
  test("Moments holds cards while the island is covered", () => {
    expect(moments).toContain('import "cardDeferral.mjs" as Defer');
    expect(moments).toMatch(/covered: Defer\.obscured\(\{ authShowing: Island\.authShowing, panelOpen: Notifs\.islandCovered/);
    expect(moments).toContain("readonly property bool cardObscured: covered || Alerts.showing || Notifs.peekShowing");
    expect(moments).toContain("Defer.hold(");
    expect(moments).toContain("Defer.resume(");
    expect(moments).toContain("Defer.release(");
  });
  test("Notifs pauses the peek and resumes it with a fresh dwell", () => {
    expect(notifs).toContain('import "cardDeferral.mjs" as Defer');
    expect(notifs).toMatch(/peekObscured: Defer\.obscured\(/);
    expect(notifs).toContain("Defer.resume(");
    expect(notifs).toContain("Defer.dwell(");
  });
});

describe("failures and warnings behind a panel", () => {
  const failed = { key: "failed:note", kind: "update", failed: true, title: "Couldn’t save note" };
  test("a failure outlives the time a device card is given", () => {
    const old = entry(failed.key, classOfCard(failed), T0, 8000, failed, keeps(failed));
    const usb = entry(buds.key, classOfCard(buds), T0, 4000, buds, keeps(buds));
    const r = resume(null, [usb, old], T0 + STALE_MS * 4);
    expect(r.show?.payload).toBe(failed);
    expect(r.rest).toEqual([]);
  });
  test("a failure goes before a device and after an alarm", () => {
    expect(priorityOf(classOfCard(failed))).toBeLessThan(priorityOf(classOfCard(buds)));
    expect(priorityOf(classOfCard(failed))).toBeGreaterThan(priorityOf(classOfCard(alarm)));
  });
  test("a critical warning keeps the island from a lesser one", () => {
    const crit = { level: "crit" }, warn = { level: "warn" };
    expect(louder(crit, warn)).toBe(crit);
    expect(louder(warn, crit)).toBe(crit);
    expect(louder(crit, { level: "crit" })).not.toBe(crit);
    expect(louder(null, warn)).toBe(warn);
  });
});

test("a call or a question goes before a warning, never before a critical one", () => {
  expect(yields({ level: "warn" }, true)).toBe(true);
  expect(yields({ level: "crit" }, true)).toBe(false);
  expect(yields({ level: "warn" }, false)).toBe(false);
  expect(yields(null, true)).toBe(false);
});
