import { describe, expect, test } from "bun:test";
import { readFileSync } from "node:fs";
import * as Tidy from "../../shell/services/notifTidy.mjs";
import * as Triage from "../../shell/services/notifTriage.mjs";
import { functions } from "../helpers/qml.mjs";

const read = p => readFileSync(new URL("../../" + p, import.meta.url), "utf8");
const note = extra => ({ app: "Slack", title: "Ada", body: "Lunch?", popup: true, leaving: false, flung: false, waiting: false, burst: 0, seen: false,
  time: 5, screen: "DP-1", face: { snapshot: () => ({ y: 0 }) }, ...extra });

function life(items, extra = {}) {
  const said = [];
  const notifs = {
    items, held: false, muted: false, maxPopups: 3, peek: null, peekQueue: [], otpOf: () => "",
    get popups() { return this.items.filter(i => i.popup); },
    left(i) { i.popup = false; i.leaving = false; },
    dismiss(i) { said.push("closed " + i.title); i.leaving = true; },
    dropPeek() { this.peek = this.peekQueue.shift() || null; },
    remove(i) { this.items = this.items.filter(x => x !== i); },
    toastsFor: () => true, deliver(i) { said.push("told " + i.title); }, save() {},
    ...extra
  };
  const t = functions("shell/services/NotifsToast.qml", ["stays", "sendOff", "supersede", "replace", "bound", "putAway", "putAllAway", "drop", "returned", "settle"],
    { Tidy, Triage, notifs });
  t.toast = t;
  return { t, notifs, said };
}

describe("one app, one toast", () => {
  test("the newer one takes over the front card where it is, with no second entrance", () => {
    const old = note({ burst: 2 }), fresh = note({ title: "Bob", screen: "", face: null });
    const { t, notifs } = life([old]);
    const prev = t.supersede(fresh);
    notifs.items = [fresh, old];
    t.replace(prev);
    expect(fresh.from).toEqual({ y: 0 });
    expect(fresh.screen).toBe("DP-1");
    expect(fresh.burst).toBe(3);
    expect([old.popup, old.leaving]).toEqual([false, false]);
  });

  test("one that is further back leaves, and the newer one arrives in front", () => {
    const mail = note({ app: "Mail" }), old = note(), fresh = note({ title: "Bob", face: null });
    const { t } = life([mail, old]);
    t.replace(t.supersede(fresh));
    expect(fresh.from).toBeUndefined();
    expect(old.leaving).toBe(true);
    expect(mail.leaving).toBe(false);
  });

  test("a held stack keeps the card in hand; a burst while held is still one card", () => {
    const old = note(), one = note({ title: "Bob", face: null }), two = note({ title: "Cy", face: null });
    const { t, notifs } = life([old], { held: true });
    expect(t.supersede(one)).toEqual([]);
    expect(one.waiting).toBe(true);
    one.face = old.face;
    notifs.items = [one, old];
    const prev = t.supersede(two);
    expect(prev.map(p => [p.item.title, p.spot])).toEqual([["Bob", true]]);
    expect(old.leaving).toBe(false);
  });

  test("a message never replaces a question from the same app", () => {
    const ask = note({ app: "Codex", jump: "1:2", agentState: "waiting" });
    const { t } = life([ask]);
    expect(t.supersede(note({ app: "Codex", jump: "1:2", agentState: "error", face: null }))).toEqual([]);
  });

  test("too many: the oldest steps out, never a critical one, never one in hand", () => {
    const list = ["e", "d", "c", "b", "a"].map(x => note({ app: x, title: x }));
    list[4].severity = "critical";
    life(list).t.bound();
    expect(list.map(i => i.leaving)).toEqual([false, false, true, true, false]);
    const held = ["d", "c", "b", "a"].map(x => note({ app: x, title: x }));
    life(held, { held: true }).t.bound();
    expect(held.some(i => i.leaving)).toBe(false);
  });
});

describe("put away is not cleared", () => {
  test("off the screen and read, still in the list, its sender not told it was closed", () => {
    const n = note();
    const { t, notifs, said } = life([n]);
    t.putAway(n);
    expect([n.leaving, n.seen, n.discard, notifs.items.length]).toEqual([true, true, undefined, 1]);
    expect(said).toEqual([]);
    const flung = note();
    const other = life([flung]);
    other.t.drop(flung);
    expect([flung.popup, flung.seen, other.notifs.items.length]).toEqual([false, true, 1]);
  });

  test("the same one in the island goes with it; a fleeting one is closed for good", () => {
    const n = note(), q = note({ title: "Bob" });
    const { t, notifs, said } = life([n, q], { peek: n, peekQueue: [q] });
    t.putAway(n);
    expect(notifs.peek).toBe(q);
    q.fleeting = true;
    t.putAway(q);
    expect(notifs.peek).toBe(null);
    expect(said).toEqual(["closed Bob"]);
  });

  test("read everywhere: the list, the bell and the missed dot ask the same flag, and it survives a restart", () => {
    const src = read("shell/services/Notifs.qml");
    expect(src).toContain("return i.time <= lastSeen || !!i.seen ||");
    expect(src).toContain("items.filter(i => !i.discard && !i.seen).length");
    expect(read("shell/services/NotifItem.qml")).toMatch(/toJson\(\) \{[\s\S]*replyable, seen \}/);
    expect(Tidy.expired([{ time: 5, seen: true }], 5 + 3600000 * 9, 0, 8).length).toBe(1);
    expect(Tidy.expired([{ time: 5 }], 5 + 3600000 * 9, 0, 8).length).toBe(0);
  });

  test("a whole stack leaves from the back, so none is unwrapped on its way out", () => {
    const order = [];
    const list = ["c", "b", "a"].map(x => ({ set leaving(v) { if (v) order.push(x); } }));
    life([]).t.sendOff(list);
    expect(order).toEqual(["a", "b", "c"]);
  });
});

describe("the same notification updated", () => {
  test("counting up is quiet, new words are news", () => {
    expect(Tidy.changeOf({ title: "Copying", body: "12 of 90" }, { title: "Copying", body: "13 of 90" })).toBe("quiet");
    expect(Tidy.changeOf({ title: "Copying", body: "12%" }, { title: "Copied", body: "90 files" })).toBe("news");
    expect(Tidy.changeOf({ title: "Copying" }, { title: "Verifying" }, true)).toBe("quiet");
    expect(Tidy.changeOf({ title: "A", body: "b" }, { title: "A", body: "<b>b</b>" })).toBe("same");
  });

  test("news brings it back to the top once; on screen it stays where it is", () => {
    const off = note({ popup: false }), on = note({ title: "Bob" });
    const { t, notifs, said } = life([on, off]);
    t.returned(on);
    expect(said).toEqual([]);
    t.returned(off);
    expect(notifs.items[0]).toBe(off);
    expect(off.popup).toBe(true);
    expect(said).toEqual(["told Ada"]);
  });
});

describe("a question waits for its answer", () => {
  test("auth, an agent's question and critical ones wait; a call only offers its buttons", () => {
    const ask = { app: "Codex", jump: "1:2", agentState: "waiting" };
    expect(Triage.waitsForYou(ask)).toBe(true);
    expect(Triage.waitsForYou({ app: "Battery", severity: "critical" })).toBe(true);
    expect(Triage.waitsForYou({ app: "Slack", replyable: true })).toBe(false);
    expect(Triage.waitsForYou({ category: "call.incoming" })).toBe(false);
    expect(Triage.offersNow({ category: "call.incoming" })).toBe(true);
  });

  test("answered elsewhere, it leaves the screen by itself", () => {
    const ask = note({ app: "Codex", jump: "1:2", agentState: "waiting" });
    const { t, notifs } = life([ask]);
    t.settle(ask);
    expect([ask.leaving, notifs.items.length]).toEqual([true, 1]);
  });
});

describe("only the list counts as seeing them", () => {
  test("the Controls and Sound tabs neither read nor swallow notifications", () => {
    const src = read("shell/services/Notifs.qml");
    expect(src).toContain('readonly property bool listOpen: centerOpen && centerTab === "notifications"');
    expect(src).toContain("centerOpen: listOpen, covered: islandCovered");
    expect(read("shell/services/NotifsCenter.qml")).not.toContain("markSeen");
  });
});

describe("the card's motion", () => {
  const card = read("shell/modules/notifications/NotifCard.qml");
  test("place, height and depth run on one spring; nothing eases on its own clock", () => {
    expect(card).toContain("Spring { id: tall; tier: place.tier;");
    expect(card).toContain("Spring { id: depth; tier: place.tier;");
    expect(card).not.toMatch(/Behavior on (y|height|scale) \{ (enabled: !card|NumberAnimation \{ duration: card)/);
  });
  test("reduced motion: no pulse, no ring, no drop", () => {
    expect(card).toContain("if (!Theme.reduceMotion) bump.restart();");
    expect(card).toContain("if (critical && !Theme.reduceMotion) arrival.start();");
    expect(card).toContain("if (front && !Theme.reduceMotion) place.value = -naturalHeight;");
  });
});

describe("progress and pictures", () => {
  test("a value hint is a share of the whole; anything else is no progress", () => {
    expect(Tidy.partOf({ value: 42 })).toBe(0.42);
    expect(Tidy.partOf({ value: 140 })).toBe(1);
    expect(Tidy.partOf({ value: "7" })).toBe(0.07);
    for (const h of [null, {}, { value: "" }, { value: -1 }, { value: "x" }]) expect(Tidy.partOf(h)).toBe(-1);
  });
  test("a picture named as an icon is looked up by its own path or name, so a missing one falls back to the app", () => {
    expect(Tidy.pictureOf("image://icon//home/a/pic.png")).toBe("/home/a/pic.png");
    expect(Tidy.pictureOf("image://icon/firefox")).toBe("firefox");
    expect(Tidy.pictureOf("image://qsimage/3/1")).toBe("image://qsimage/3/1");
    expect(Tidy.pictureOf(undefined)).toBe("");
  });
});
