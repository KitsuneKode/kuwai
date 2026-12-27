import { describe, expect, test } from "bun:test";
import { readFileSync } from "node:fs";
import * as Defer from "../../shell/services/cardDeferral.mjs";
import * as Triage from "../../shell/services/notifTriage.mjs";
import * as Tidy from "../../shell/services/notifTidy.mjs";
import * as Otp from "../../shell/services/otp.mjs";
import * as Privacy from "../../shell/services/notifPrivacy.mjs";
import * as Calls from "../../shell/services/calls.mjs";
import { functions } from "../helpers/qml.mjs";

const read = (/** @type {string} */ f) => readFileSync(new URL("../../" + f, import.meta.url), "utf8");
const T0 = 1_800_000_000_000;
const MIN = 60_000;

describe("peeks wait while nobody can see them", () => {
  test("the lock, the saver and dark screens cover the island like a panel does", () => {
    expect(Defer.obscured({ away: true })).toBe(true);
    expect(Defer.obscured({ away: false })).toBe(false);
  });

  test("a peek held for an hour behind the lock still shows once you are back", () => {
    const awayAt = T0;
    const held = Defer.entry("42", "normal", T0 + MIN, 5000, { nid: 42 });
    const back = T0 + 60 * MIN;
    expect(Defer.resume(held, [], back).show).toBe(null);
    const r = Defer.resume(held, [], Defer.judgedAt(back, awayAt));
    expect(r.show && r.show.payload.nid).toBe(42);
  });

  test("time spent away never counts against a peek; time under a panel still does", () => {
    expect(Defer.judgedAt(T0 + 10 * MIN, T0)).toBe(T0);
    expect(Defer.judgedAt(T0, 0)).toBe(T0);
    expect(Defer.judgedAt(T0, T0 + MIN)).toBe(T0);
  });

  test("Notifs covers peeks while away and judges them from when you left", () => {
    const src = read("shell/services/Notifs.qml");
    expect(src).toMatch(/readonly property bool away: Saver\.sessionAway/);
    expect(src).toMatch(/peekObscured: Defer\.obscured\(\{[^}]*away: away \}\)/);
    expect(src).toMatch(/const at = Defer\.judgedAt\(Date\.now\(\), peekAwayAt\);/);
    expect(src).toMatch(/peekEntry\), at, 2\)/);
  });

  test("toasts stop counting down while away and pick up where they were", () => {
    const item = read("shell/services/NotifItem.qml");
    expect(item).toMatch(/counting: popup && !leaving && !flung && expireMs > 0 && !Notifs\.held && !Notifs\.away/);
    let now = 100;
    const expiry = { running: false, interval: 0, restart() { this.running = true; }, stop() { this.running = false; } };
    const m = functions("shell/services/NotifItem.qml", ["syncExpiry", "timeLeft"], {
      Date: { now: () => now }, Theme: { toastLingerMs: 1600 }, expiry, expirySince: 0, remaining: 5500, expireMs: 5500, counting: true
    });
    m.syncExpiry();
    expect(expiry.interval).toBe(5500);
    now += 1250;
    m.counting = false;
    m.syncExpiry();
    expect(expiry.running).toBe(false);
    now += 60000;
    m.counting = true;
    m.syncExpiry();
    expect(expiry.interval).toBe(4250);
    now += 4200;
    expect(m.timeLeft()).toBe(50);
  });
});

describe("one rule for what is worth a look", () => {
  const n = (/** @type {any} */ extra) => functions("shell/services/Notifs.qml", ["isRead", "urgent", "notable"], Object.assign({
    lastSeen: 0, Triage, Kittymux: { answered: () => false }, NotificationUrgency: { Critical: 2 }
  }, extra));
  test("unread and urgent, a warning, or something to do; never a quiet center-only one", () => {
    const s = n({});
    expect(s.notable({ time: 5, severity: "critical" })).toBe(true);
    expect(s.notable({ time: 5, urgency: 2 })).toBe(true);
    expect(s.notable({ time: 5, severity: "warning" })).toBe(true);
    expect(s.notable({ time: 5, hasDefault: true })).toBe(true);
    expect(s.notable({ time: 5, actions: [{ id: "a" }] })).toBe(true);
    expect(s.notable({ time: 5, actions: [] })).toBe(false);
    expect(s.notable({ time: 5, severity: "critical", quiet: true })).toBe(false);
    expect(s.notable({ time: 5, severity: "critical", discard: true })).toBe(false);
    expect(n({ lastSeen: 10 }).notable({ time: 5, severity: "critical" })).toBe(false);
    expect(s.notable(null)).toBe(false);
  });
  test("the lock, the island's missed dot and the saver's dot all ask it", () => {
    expect(read("shell/services/Notifs.qml")).toMatch(/readonly property var missed: items\.filter\(i => notable\(i\) && !i\.popup/);
    expect(read("shell/modules/lock/LockNotifs.qml")).toMatch(/function notable\(i\) \{ return Notifs\.notable\(i\); \}/);
    expect(read("shell/services/Notifs.qml")).toMatch(/awayNews: away && awaySince > 0 && items\.some\(i => i\.time >= awaySince && notable\(i\)\)/);
    expect(read("shell/modules/screensaver/SaverClock.qml")).toMatch(/visible: Notifs\.awayNews && !face\.dark/);
  });
});

describe("a card tapped on the lock opens only that card, only now", () => {
  const lock = (/** @type {any[]} */ items) => functions("shell/modules/lock/Lock.qml", ["revOf", "pendingOpen"], {
    openAfter: null, openAfterRev: "", Notifs: { items }
  });
  const mail = () => ({ nid: 7, time: T0, count: 1, rev: 0, app: "Mail", discard: false });

  test("the same notification, unchanged: it opens", () => {
    const m = mail();
    const s = lock([m]);
    s.openAfter = m; s.openAfterRev = s.revOf(m);
    expect(s.pendingOpen()).toBe(m);
  });
  test("a live refresh invalidates a tap even when time, count and id stay the same", () => {
    const path = "shell/services/NotifItem.qml";
    const source = read(path);
    expect(source).toContain("property int rev: 0");
    const fields = Array.from(source.matchAll(/property \w+ (\w+)/g), m => [m[1], undefined]);
    const notification = { id: 7, actions: [], hints: { value: 40 }, body: "Original" };
    const m = functions(path, ["apply", "refresh", "absorb"], {
      ...Object.fromEntries(fields), ...mail(), notification, bumps: 0, running: true, Triage, Tidy, Calls, syncExpiry() {},
      NotifAdapters: { adapt: n => ({ app: "Mail", body: n.body }), lastingIcon: () => "" },
      Notifs: { otpOf: () => "" }
    });
    m.item = m;
    m.refresh();
    const s = lock([m]);
    s.openAfter = m;
    s.openAfterRev = s.revOf(m);
    expect(s.pendingOpen()).toBe(m);
    notification.body = "Updated";
    m.refresh();
    expect(m.body).toBe("Updated");
    expect([m.nid, m.time, m.count]).toEqual([7, T0, 1]);
    expect(s.pendingOpen()).toBe(null);
    s.openAfterRev = s.revOf(m);
    notification.actions = [{ identifier: "default" }];
    m.refresh();
    expect(m.hasDefault).toBe(true);
    expect(s.pendingOpen()).toBe(null);
    const rev = m.rev;
    m.absorb(notification, { app: "Mail", title: "Replacement" });
    expect(m.rev).toBeGreaterThan(rev);
  });
  test("replaced in place since the tap, dismissed, or gone: nothing opens", () => {
    const m = mail();
    const s = lock([m]);
    s.openAfter = m; s.openAfterRev = s.revOf(m);
    m.count = 2; m.time = T0 + 1;
    expect(s.pendingOpen()).toBe(null);
    const d = mail(); d.discard = true;
    const s2 = lock([d]); s2.openAfter = d; s2.openAfterRev = s2.revOf(d);
    expect(s2.pendingOpen()).toBe(null);
    const g = mail();
    const s3 = lock([]); s3.openAfter = g; s3.openAfterRev = s3.revOf(g);
    expect(s3.pendingOpen()).toBe(null);
    expect(lock([]).pendingOpen()).toBe(null);
  });

  test("Esc, the pill settling, a miss, resting and dark screens all forget the tap", () => {
    const view = read("shell/modules/lock/LockView.qml");
    expect(view).toMatch(/onAskingChanged: if \(!asking\) dropTap\(\)/);
    expect(view).toMatch(/onDismissed: \{ view\.dropTap\(\); view\.asking = false; \}/);
    expect(view).toMatch(/onTapped: item => view\.tap\(item\)/);
    const src = read("shell/modules/lock/Lock.qml");
    expect(src).toMatch(/onOpenAfterChanged: openAfterRev = revOf\(openAfter\)/);
    expect(src).toMatch(/const go = root\.pendingOpen\(\);\s*root\.openAfter = null;\s*if \(go\) Notifs\.activate\(go\);/);
    expect(src).toMatch(/function onLockRestingChanged\(\) \{ if \(Idle\.lockResting && !root\.leaving\) root\.openAfter = null; \}/);
    expect(src).toMatch(/if \(Saver\.screensOff && !root\.leaving\) root\.openAfter = null;/);
    const pam = src.slice(src.indexOf("PamContext {"), src.indexOf("One lock surface per screen"));
    expect(pam.match(/root\.openAfter = null;/g).length).toBe(2);
    expect(pam).toMatch(/\} else \{\s*const failed = PamTurn\.failure\([^\n]*\n\s*root\.password = "";\s*root\.openAfter = null;\s*if \(result === PamResult\.Error\) \{/);
    expect(pam).toMatch(/onError: err => \{[\s\S]*?root\.openAfter = null;/);
    expect(src).not.toMatch(/Notifs\.activate\(root\.openAfter\)/);
  });

  test("one screen settling never drops a tap made on another", () => {
    const shared = { openAfter: null, leaving: false };
    const view = () => functions("shell/modules/lock/LockView.qml", ["dropTap", "tap"], { tapped: null, view: { lock: shared }, ask() {} });
    const a = view(), b = view();
    const card = { nid: 1 };
    a.tap(card);
    expect(shared.openAfter).toBe(card);
    b.dropTap();
    expect(shared.openAfter).toBe(card);
    a.dropTap();
    expect(shared.openAfter).toBe(null);
    a.tap(card);
    shared.leaving = true;
    a.dropTap();
    expect(shared.openAfter).toBe(card);
  });
});

describe("lock cards measured as they are drawn", () => {
  const stack = (/** @type {number} */ scale, /** @type {any[]} */ items) => {
    const line = (/** @type {number} */ px) => Math.ceil(px * scale * 1.3);
    const ctx = { sharing: false, place: "lock", mode: "lock", privateSenders: "" };
    return functions("shell/modules/lock/LockNotifs.qml", ["key", "isCode", "preview", "guarded", "members", "guardNote", "cardHeight", "fits"], {
      Theme: { sp: (/** @type {number} */ n) => Math.round(n * scale) },
      probeSub: { implicitHeight: line(13) }, probeHead: { implicitHeight: line(15) }, probeBody: { implicitHeight: line(14) },
      Privacy, items,
      Notifs: {
        items, otpOf: Otp.otpOf, otpLikely: Otp.otpLikely, codeShaped: Otp.codeShaped,
        lockHidden: (/** @type {any} */ i) => Privacy.hidden(i, ctx),
        urgent: (/** @type {any} */ i) => !!i && (i.severity === "critical" || i.urgency === 2)
      }
    });
  };
  const tall = (/** @type {number} */ n) => ({ nid: n, time: n, app: "Pager", title: "Prod " + n, body: "API 500s", status: "Paging", severity: "critical", groupKey: "p" + n });

  test("a card with a status, a guard note and a stack behind it is taller than a plain one", () => {
    const items = [tall(1), tall(11), { nid: 2, time: 2, app: "CI", title: "Done", body: "ok", groupKey: "ci" }];
    for (const it of items) if (it.groupKey === "p11") it.groupKey = "p1";
    const s = stack(1, items);
    const big = s.cardHeight({ k: "p1", item: items[0], count: 2 });
    const plain = s.cardHeight({ k: "ci", item: items[2], count: 1 });
    expect(big).toBeGreaterThan(plain + 30);
  });

  test("at twice the text size the stack never runs into the unlock hint", () => {
    const items = [tall(1), tall(2), tall(3), tall(4)];
    for (const scale of [1, 1.5, 2]) {
      const s = stack(scale, items);
      const heights = items.slice(0, 3).map(i => s.cardHeight({ k: i.groupKey, item: i, count: 2 }));
      const note = Math.ceil(14 * scale * 1.3) + 8;
      for (const room of [300, 450, 600, 800]) {
        const n = s.fits(items.length, room, heights, 8, note);
        const used = heights.slice(0, n).reduce((a, b) => a + b, 0) + Math.max(0, n - 1) * 8 + (n < items.length ? 8 + note : 0);
        expect(n === 0 || used <= room).toBe(true);
      }
    }
    const s2 = stack(2, items);
    const h2 = items.slice(0, 3).map(i => s2.cardHeight({ k: i.groupKey, item: i, count: 2 }));
    expect(s2.fits(items.length, 620, 180, 8, 45)).toBe(3);
    expect(s2.fits(items.length, 620, h2, 8, 45)).toBeLessThan(3);
  });

  test("the room ends at the password pill as well as the hint", () => {
    expect(read("shell/modules/lock/LockView.qml")).toContain("floor: unlockBox.y + Math.min(hint.y, entry.y)");
    expect(read("shell/modules/lock/LockFace.qml")).toContain("room: face.floor - cards.y - ");
  });
});

describe("the lock's island", () => {
  const island = (/** @type {any} */ o) => {
    const ctx = { sharing: false, place: "lock", mode: "lock", privateSenders: "" };
    const swells = { n: 0 };
    const s = functions("shell/modules/lock/LockIsland.qml", ["offer", "peekTitle", "swellOnce"], Object.assign({
      preview: false, resting: false, hush: false, peeked: null,
      Saver: { screensOff: false },
      peekFor: { restart() {} }, bump: { restart() { swells.n++; } }, Theme: { reduceMotion: false },
      Notifs: {
        muted: false, otpOf: Otp.otpOf, otpLikely: Otp.otpLikely,
        lockHidden: (/** @type {any} */ i) => Privacy.hidden(i, ctx),
        urgent: (/** @type {any} */ i) => !!i && (i.severity === "critical" || i.urgency === 2),
        notable: (/** @type {any} */ i) => !!i && !i.quiet && (i.severity === "critical" || !!i.hasDefault)
      }
    }, o));
    s.swells = swells;
    return s;
  };
  const chat = { app: "Signal", title: "Anna", body: "lunch?", hasDefault: true };
  const build = { app: "CI", title: "Build failed", body: "2 tests", hasDefault: true };
  const fire = { app: "Smoke alarm", title: "Kitchen", body: "Smoke", severity: "critical" };

  test("a peek says who, and what only when the lock would show it", () => {
    const s = island({});
    expect(s.peekTitle(build)).toBe("Build failed");
    expect(s.peekTitle(chat)).toBe("");
    expect(s.peekTitle({ app: "Bank", title: "Your code is 482913", body: "" })).toBe("");
    expect(s.peekTitle(null)).toBe("");
  });

  test("it peeks at what matters; resting or on Do Not Disturb only urgent ones come through", () => {
    const s = island({});
    s.offer({ app: "Bot", title: "x", quiet: true });
    expect(s.peeked).toBe(null);
    s.offer(build);
    expect(s.peeked).toBe(build);
    const r = island({ resting: true });
    r.offer(build);
    expect(r.peeked).toBe(null);
    r.offer(fire);
    expect(r.peeked).toBe(fire);
    const m = island({});
    m.Notifs.muted = true;
    m.offer(build);
    expect(m.peeked).toBe(null);
    const h = island({ hush: true });
    h.offer(build);
    expect(h.peeked).toBe(null);
    h.offer(fire);
    expect(h.peeked).toBe(fire);
    const p = island({ preview: true });
    p.offer(fire);
    expect(p.peeked).toBe(null);
    const off = island({ Saver: { screensOff: true } });
    off.offer(fire);
    expect(off.peeked).toBe(null);
    expect(off.swells.n).toBe(0);
  });

  test("side toasts never map or stay mounted while screensaver, lock, or DPMS-off is active", () => {
    const notifs = read("shell/services/Notifs.qml");
    expect(notifs).toMatch(/function toastsFor\(i\) \{\s*if \(away\) return false;/);
    expect(notifs).toContain("if (!item.popup && !away && interrupts(item)) item.popup = true;");
    expect(notifs).toContain("if (away) { toastsPinned = false; for (const i of popups.slice()) left(i); }");
    const popups = read("shell/modules/notifications/Popups.qml");
    expect(popups).toContain("readonly property bool active: !Saver.sessionAway && stack.length > 0");
    expect(popups).toContain("Screens.present(name) && (!Notifs.listOpen || Notifs.centerScreen !== name || fadeOut.running)");
    expect(popups).toContain("if (placing || Saver.sessionAway) return;");
  });

  test("reduced motion never swells the pill", () => {
    const s = island({ Theme: { reduceMotion: true } });
    s.offer(fire);
    expect(s.swells.n).toBe(0);
    const t = island({});
    t.offer(fire);
    expect(t.swells.n).toBe(1);
    const src = read("shell/modules/lock/LockIsland.qml");
    expect(src.match(/bump\.restart\(\)/g).length).toBe(1);
  });

  test("it hangs from the edge as the notch in notch style, and draws above the rest", () => {
    const src = read("shell/modules/lock/LockIsland.qml");
    expect(src).toMatch(/NotchShape \{ visible: pill\.notch; x: -ear; w: pill\.width; h: pill\.height;/);
    expect(src).not.toMatch(/radius: 18/);
    expect(src).not.toMatch(/y: Settings\.islandStyle === "notch" \? -20/);
    expect(src).toMatch(/Alarms\.ringing \? "alarm" : peek \? "notif" : timer \? "timer"/);
    expect(src).toMatch(/readonly property bool lifts: !!done \|\| \(!!peek && Notifs\.urgent\(peek\)\)/);
    expect(src).toMatch(/function onArrived\(item\) \{ island\.offer\(item\); \}/);
    const view = read("shell/modules/lock/LockView.qml");
    expect(view).toMatch(/resting: view\.resting && !face\.night && !view\.lock\.leaving && !Alarms\.ringing && !lockIsland\.lifts/);
    expect(view.indexOf("LockRest { id: rest;")).toBeLessThan(view.indexOf("LockIsland { id: lockIsland;"));
    const notifs = read("shell/services/Notifs.qml");
    expect(notifs).toMatch(/signal arrived\(var item\)/);
    expect(notifs).toMatch(/\n        arrived\(item\);\n    \}/);
    expect(notifs.match(/arrived\(/g).length).toBe(2);
  });
});

describe("press, keys and origin", () => {
  test("Pressable: the shell's press, ring, keys and role in one place", () => {
    const src = read("shell/components/Pressable.qml");
    expect(src).toMatch(/row \? Theme\.pressScaleRow : Theme\.pressScale/);
    expect(src).toMatch(/duration: press\.down \? Theme\.pressMs : Theme\.pressReleaseMs/);
    expect(src).toMatch(/Nav\.press\(/);
    expect(src).toMatch(/FocusRing \{ cornerRadius: press\.cornerRadius \}/);
    expect(src).toMatch(/Accessible\.role: Accessible\.Button/);
    expect(src).not.toMatch(/\/\/|\/\*/);
    const cards = read("shell/modules/lock/LockNotifs.qml");
    expect(cards).toMatch(/Pressable \{\s*id: face\s*row: true/);
    expect(cards).toMatch(/onActivated: if \(!stack\.fresh\) stack\.tapped\(card\.item\)/);
  });

  const tray = (/** @type {boolean} */ reduce) => {
    const slides = { n: 0 };
    const s = functions("shell/components/TrayMenu.qml", ["originFor", "slideIn"], { Theme: { reduceMotion: reduce }, slide: { restart() { slides.n++; } } });
    s.slides = slides;
    return s;
  };

  test("the menu grows from its icon, even where the screen edge pushed it aside", () => {
    const s = tray(false);
    expect(s.originFor(1000, 260, 2000)).toBe(118);
    expect(s.originFor(1980, 260, 2000)).toBeGreaterThan(200);
    expect(s.originFor(1980, 260, 2000)).toBeLessThanOrEqual(236);
    expect(s.originFor(20, 260, 2000)).toBe(8);
    expect(s.originFor(1000, 260, 0)).toBe(118);
    expect(s.originFor(NaN, 260, 2000)).toBe(118);
    const src = read("shell/components/TrayMenu.qml");
    expect(src).toMatch(/originX: tm\.originX/);
    const card = read("shell/components/ui/MenuCard.qml");
    expect(card).toMatch(/transform: Scale \{ origin\.x: card\.originX; origin\.y: card\.originY; xScale: card\.grow; yScale: card\.grow \}/);
    expect(card).toMatch(/grow: Theme\.reduceMotion \? 1 : 0\.96 \+ 0\.04 \* k/);
  });

  test("a submenu swaps in place without a slide under reduced motion", () => {
    const still = tray(true);
    still.slideIn();
    expect(still.slides.n).toBe(0);
    const moving = tray(false);
    moving.slideIn();
    expect(moving.slides.n).toBe(1);
    expect(read("shell/components/TrayMenu.qml").match(/slide\.restart\(\)/g).length).toBe(1);
  });
});

describe("motion tokens", () => {
  const theme = read("shell/config/Theme.qml");
  const int = (/** @type {string} */ name) => Number((theme.match(new RegExp("readonly property int " + name + ": (\\d+)")) || [])[1]);
  test("the unlock hands over quicker, and at once with reduced motion", () => {
    expect(int("unlockLeadMs")).toBeLessThan(60);
    expect(theme).toMatch(/readonly property int unlockMs: reduceMotion \? durInstant : (\d+)/);
    expect(Number(theme.match(/unlockMs: reduceMotion \? durInstant : (\d+)/)[1])).toBeLessThan(460);
    expect(theme).toMatch(/unlockReleaseMs: \(reduceMotion \? 0 : unlockLeadMs\) \+ unlockMs \+ 20/);
  });
  test("the saver's veil and the lock's peek come from Theme", () => {
    expect(int("saverVeilInMs")).toBe(900);
    expect(int("saverVeilOutMs")).toBe(220);
    expect(int("lockPeekMs")).toBeGreaterThanOrEqual(6000);
    expect(int("lockPeekMs")).toBeLessThanOrEqual(8000);
    expect(read("shell/modules/screensaver/Screensaver.qml")).toMatch(/duration: root\.showing \? Theme\.saverVeilInMs : Theme\.saverVeilOutMs/);
    expect(read("shell/modules/lock/LockIsland.qml")).toMatch(/interval: Theme\.lockPeekMs/);
  });
});
