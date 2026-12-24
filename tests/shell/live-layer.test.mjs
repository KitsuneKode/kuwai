import { describe, expect, test } from "bun:test";
import { readFileSync } from "node:fs";
import { functions } from "../helpers/qml.mjs";
import * as L from "../../shell/services/liveThings.mjs";

const NAMES = ["thing", "take", "shift", "landed", "start", "show", "peek", "press", "letGo", "move", "go", "nth", "settleOn", "edge", "endOf", "factsOf", "settle", "untick", "answered", "copyCalc", "drag", "drop", "scroll", "notch", "canCycle", "openCurrent", "act", "space", "touch", "cancel", "finish", "expectAnswer", "forget", "forgetDone", "tellFailed"];

function layer(ids, o = {}) {
    const log = [];
    let live = ids.map(id => ({ id, kind: id.split(":")[0], tier: L.KINDS[id.split(":")[0]].tier, open: L.KINDS[id.split(":")[0]].open, act: { word: "Pause" }, ask: null }));
    let now = 1000;
    const timer = () => ({ running: false, restart() { this.running = true; }, stop() { this.running = false; } });
    const s = {
        L, log, staged: null, up: false, row: { keys: [], at: "", ended: false }, known: {}, leaving: "", turn: 0, ring: false, seen: 0, cardW: 400, screen: "", byKey: false,
        over: false, pressing: false, keyDown: false, downAt: 0, openedAt: 0, movedAt: 0, acted: false, rung: {}, did: null, asked: "", ticked: {}, fading: false, turned: "", dragging: false, from: 0, raw: 0, samples: [], flung: 0, touches: 0, nothingShown: 0, tried: null, late: false, answerBy: timer(),
        get outcome() { return s.tried ? L.outcomeOf(s.tried, s.collect().find(t => t.id === s.tried.id) || null) : ""; }, get failed() { return s.late && s.outcome === "same" ? L.unanswered(s.tried.kind) : ""; },
        Moments: { show: m => log.push("say " + m.label) },
        goodbye: timer(), lift: timer(), idle: timer(), didFor: timer(), turnedFor: timer(), tickedFor: timer(), fadedFor: timer(),
        Theme: { swipeThreshold: 45, swipeFlick: 0.5, orange: "", undoMs: 6000 }, Screens: { focusedName: "A" }, Date: { now: () => now },
        Island: { panel: "", previewing: false, authShowing: false, screen: "A",
            open(p) { this.panel = p; this.previewing = false; log.push("open " + p); }, preview(p) { this.panel = p; this.previewing = true; log.push("preview " + p); }, close() { this.panel = ""; log.push("close"); } },
        collect: () => L.byNeed(live), nothing() { s.nothingShown++; }, shifted: by => log.push("shift " + by), bumped: d => log.push("bump " + d), reaching() {},
        openThing: t => log.push("go to " + t.id), actOn: k => log.push("act " + k),
        get keys() { return s.row.keys; }, get count() { return s.row.keys.length; }, get index() { return Math.max(0, s.row.keys.indexOf(s.row.at)); },
        get things() { return s.up ? s.collect() : []; }, get current() { return s.known[s.row.at] || null; }, get ending() { return s.row.ended && s.current ? s.endOf(s.current) : s.turned !== "" ? L.endingOf("timer", { rang: true }) : null; }, get finger() { return L.band(s.raw, s.count); },
        get speed() { const a = s.samples[0], b = s.samples[s.samples.length - 1]; return a && b && b.t > a.t ? (b.x - a.x) / (b.t - a.t) * 1000 : 0; },
        Clipboard: {}, DictationLive: {}, Notifs: {}, hidden: false, Updates: {},
        ...o,
    };
    functions("shell/services/Live.qml", NAMES, s);
    s.pass = ms => { now += ms; };
    s.set = list => { live = list.map(id => ({ id, kind: id.split(":")[0], tier: L.KINDS[id.split(":")[0]].tier, open: L.KINDS[id.split(":")[0]].open, act: { word: "Pause" }, ask: null })); s.take(); };
    s.land = () => { s.seen = s.turn; s.landed(); };
    return s;
}

describe("the key", () => {
    test("opens on what matters most, goes on, and goes round", () => {
        const s = layer(["caffeine", "music", "rec"]);
        s.press(1); s.pass(80); s.letGo();
        expect(s.row).toEqual({ keys: ["rec", "music", "caffeine"], at: "rec", ended: false });
        s.press(1); s.letGo();
        expect(s.row.at).toBe("music");
        s.press(1); s.press(1);
        expect(s.row.at).toBe("rec");
        expect(s.turn).toBe(3);
        s.land();
        expect(s.turn).toBe(0);
        expect(s.log).toContain("shift -3");
        s.press(-1);
        expect(s.row.at).toBe("caffeine");
        expect(s.log.filter(x => x.startsWith("open"))).toEqual(["open live"]);
    });
    test("Shift opens at the end", () => {
        const s = layer(["rec", "music", "caffeine"]);
        s.press(-1);
        expect(s.row.at).toBe("caffeine");
    });
    test("a tap leaves it up, a hold opens what you stopped on, and a recording only closes", () => {
        const tap = layer(["music", "timer:1"]);
        tap.press(1); tap.pass(299); tap.letGo();
        expect(tap.up).toBe(true);
        const hold = layer(["music", "timer:1"]);
        hold.press(1); hold.pass(200); hold.press(1); hold.pass(200); hold.letGo();
        expect(hold.log).toEqual(["open live", "close", "go to music"]);
        const rec = layer(["rec", "music"]);
        rec.press(1); rec.pass(500); rec.letGo();
        expect(rec.log).toEqual(["open live", "close"]);
    });
    test("acting while held is not opening", () => {
        const s = layer(["music", "timer:1"]);
        s.press(1); s.pass(400); s.act(); s.letGo();
        expect(s.up).toBe(true);
        expect(s.log).toEqual(["open live", "act timer"]);
    });
    test("one thing: the same key closes it; none: it only says so", () => {
        const s = layer(["music"]);
        s.press(1); s.letGo(); s.press(1);
        expect(s.up).toBe(false);
        const none = layer([]);
        none.press(1);
        expect([none.up, none.nothingShown, none.Island.panel]).toEqual([false, 1, ""]);
    });
});

describe("arrows", () => {
    test("stop at both ends with a nudge", () => {
        const s = layer(["rec", "music"]);
        s.show("", "");
        s.move(-1, false);
        expect([s.row.at, s.log.pop()]).toEqual(["rec", "bump -1"]);
        s.move(1, false); s.move(1, false);
        expect([s.row.at, s.log.pop()]).toEqual(["music", "bump 1"]);
    });
    test("Space waits until the layer has been seen, and never repeats", () => {
        const s = layer(["music", "timer:1"]);
        s.show("", "");
        s.pass(100);
        expect(s.space(false, true)).toBe("");
        s.pass(200);
        expect(s.space(true, true)).toBe("");
        expect(s.space(false, true)).toBe("act");
    });
});

describe("numbers", () => {
    test("go straight there; one past the end only nudges", () => {
        const s = layer(["rec", "music", "caffeine"]);
        s.show("", "");
        s.nth(3);
        expect([s.row.at, s.turn]).toEqual(["caffeine", 2]);
        s.nth(7);
        expect([s.row.at, s.log.pop()]).toEqual(["caffeine", "bump 1"]);
    });
});

describe("what an action answers", () => {
    test("Copy answers on its own button while the layer is up, and in the notch otherwise", () => {
        const copied = [], shown = [];
        const s = layer(["calc", "music"], { Clipboard: { copyText: t => copied.push(t) }, Moments: { show: m => shown.push(m.label) } });
        s.Island.calcPin = { value: "1,284.50", expr: "2569 / 2" };
        s.Theme = { ...s.Theme, copiedMs: 1600, textPrimary: "" };
        s.show("calc", "");
        s.showing = true;
        s.copyCalc();
        expect([copied, s.did, shown]).toEqual([["1284.50"], { kind: "calc", word: "Copied" }, []]);
        s.showing = false;
        s.copyCalc();
        expect(shown).toEqual(["Copied"]);
    });
    test("a busy action can't be pressed again", () => {
        const s = layer(["updates", "music"]);
        s.show("updates", "");
        s.pass(500);
        s.known.updates.act = { word: "Checking", busy: true };
        expect(s.space(false, true)).toBe("");
        s.act();
        expect(s.log).toEqual(["open live"]);
    });
    test("a button that did nothing says so on its card, until it works", () => {
        const s = layer(["music", "rec"]);
        s.show("music", "");
        s.expectAnswer("music", s.current);
        expect([s.tried, s.answerBy.running, s.failed]).toEqual([{ id: "music", kind: "music", word: "Pause" }, true, ""]);
        s.late = true;
        const before = s.touches;
        s.tellFailed();
        expect([s.failed, s.touches, s.up]).toEqual(["The player didn’t answer", before + 1, true]);
        s.collect = () => [{ id: "music", kind: "music", act: { word: "Play" } }];
        s.forgetDone();
        expect([s.failed, s.tried, s.late]).toEqual(["", null, false]);
    });
    test("with the layer closed the notch says it once", () => {
        const s = layer(["music"]);
        s.expectAnswer("music", null);
        s.late = true;
        s.tellFailed();
        s.tellFailed();
        expect(s.log).toEqual(["say The player didn’t answer"]);
    });
    test("closing keeps waiting for an answer, and forgets one already told", () => {
        const s = layer(["music", "rec"]);
        s.show("music", "");
        s.expectAnswer("music", s.current);
        s.finish();
        expect(s.tried.id).toBe("music");
        s.show("music", "");
        s.late = true;
        s.finish();
        expect(s.tried).toBe(null);
    });
    test("what can't fail, or is already under way, is not waited for", () => {
        const s = layer(["timer:1", "limits"]);
        s.show("timer:1", "");
        s.expectAnswer("timer", s.current);
        expect(s.tried).toBe(null);
        s.expectAnswer("limits", { id: "limits", kind: "limits", act: { word: "Refreshing", busy: true } });
        expect(s.tried).toBe(null);
    });
    test("a timer that rings out of view ticks its mark, then the row closes up", () => {
        const s = layer(["rec", "timer:1", "timer:2", "music"]);
        s.show("music", "");
        s.rung = { "timer:1": true };
        s.set(["rec", "music"]);
        expect(s.keys).toEqual(["rec", "timer:1", "music"]);
        expect(s.ticked["timer:1"]).toMatchObject({ word: "Time’s up", icon: "check-circle", tone: "done" });
        expect([s.row.at, s.row.ended, s.tickedFor.running]).toEqual(["music", false, true]);
        s.go("timer:1");
        expect([s.row.ended, s.goodbye.running, s.ending.word]).toEqual([true, true, "Time’s up"]);
        s.go("music");
        s.landed();
        s.untick();
        expect([s.keys, s.ticked, s.row.at]).toEqual([["rec", "music"], {}, "music"]);
    });
    test("a mark that comes back drops its tick, and closing forgets them all", () => {
        const s = layer(["rec", "timer:1", "music"]);
        s.show("music", "");
        s.rung = { "timer:1": true };
        s.set(["rec", "music"]);
        s.set(["rec", "timer:1", "music"]);
        expect(s.ticked).toEqual({});
        s.set(["rec", "music"]);
        s.finish();
        expect([s.ticked, s.tickedFor.running]).toEqual([{}, false]);
    });
    test("while a focus session turns to its break, Space does nothing", () => {
        const s = layer(["timer:focus", "music"]);
        s.show("timer:focus", "");
        s.pass(1000);
        expect(s.space(false, true)).toBe("act");
        s.turned = "Focus";
        expect(s.space(false, true)).toBe("");
        s.act();
        expect(s.log).not.toContain("act timer");
        expect(s.row).toEqual({ keys: ["timer:focus", "music"], at: "timer:focus", ended: false });
    });
    test("a timer that rang is told from one that was cancelled", () => {
        const s = layer(["timer:1", "timer:2"], { Updates: {} });
        s.show("", "");
        s.rung = { "timer:1": true };
        expect([s.factsOf({ kind: "timer", id: "timer:1" }), s.factsOf({ kind: "timer", id: "timer:2" })]).toEqual([{ rang: true }, { rang: false }]);
    });
    test("while you share, how a dictation ended stays private", () => {
        const s = layer(["vox"], { Updates: {}, hidden: true, DictationLive: { onStage: true, said: "Typed into Notes", phase: "delivered" }, D: { tone: () => "done" } });
        expect(s.factsOf({ kind: "vox", id: "vox" })).toEqual({});
        s.hidden = false;
        expect(s.factsOf({ kind: "vox", id: "vox" })).toEqual({ said: "Typed into Notes", tone: "done" });
    });
});

describe("what changes under you", () => {
    test("a new thing that matters more goes to the end, and you stay where you are", () => {
        const s = layer(["rec", "music", "caffeine"]);
        s.show("music", "");
        s.set(["rec", "music", "caffeine", "ask:1"]);
        expect(s.row).toEqual({ keys: ["rec", "music", "caffeine", "ask:1"], at: "music", ended: false });
    });
    test("one before you ends: the card doesn't move, its place does", () => {
        const s = layer(["rec", "music", "caffeine"]);
        s.show("music", "");
        s.set(["music", "caffeine"]);
        expect([s.row.at, s.turn, s.log.pop()]).toEqual(["music", 0, "shift -1"]);
    });
    test("yours ends: it stays to say so, and is gone once you've moved off it", () => {
        const s = layer(["rec", "music", "caffeine"]);
        s.show("music", "");
        s.set(["rec", "caffeine"]);
        expect(s.row).toEqual({ keys: ["rec", "music", "caffeine"], at: "music", ended: true });
        expect(s.goodbye.running).toBe(true);
        expect(s.space(false, true)).toBe("");
        s.openCurrent("key");
        expect(s.log).toEqual(["open live"]);
        s.go(L.neighbour(s.keys, ["rec", "caffeine"], "music"));
        expect([s.row.at, s.goodbye.running]).toEqual(["caffeine", false]);
        s.land();
        expect([s.row.keys, s.turn]).toEqual([["rec", "caffeine"], 1]);
    });
    test("an ending starts the idle clock again, once, so the layer never closes on it", () => {
        const s = layer(["rec", "music"]);
        s.show("", "");
        const before = s.touches;
        s.set(["music"]); s.set(["music"]);
        expect([s.row.ended, s.touches - before]).toEqual([true, 1]);
    });
    test("the last one ends: it says so before the layer goes", () => {
        const s = layer(["music"]);
        s.show("", "");
        s.set([]);
        expect(s.row.ended).toBe(true);
    });
});

describe("the finger", () => {
    test("opens without the keyboard and follows 1:1", () => {
        const s = layer(["rec", "music", "caffeine"]);
        expect(s.scroll(40, "music", "A")).toBe(true);
        expect(s.log).toEqual(["preview live"]);
        expect(s.row.at).toBe("music");
        expect(s.finger).toBeCloseTo(1.1);
        s.scroll(160, "music", "A");
        expect(s.finger).toBeCloseTo(1.5);
        expect(s.row.at).toBe("caffeine");
    });
    test("a new touch takes the slide over where it is", () => {
        const s = layer(["rec", "music", "caffeine"]);
        s.show("", "");
        s.move(1, false);
        s.seen = 0.4;
        s.drag(20);
        expect(s.finger).toBeCloseTo(0.45);
        s.pass(200); s.drop();
        expect([s.turn, s.row.at]).toEqual([1, "music"]);
    });
    test("a flick goes one on, a slow small pull goes back", () => {
        const s = layer(["rec", "music", "caffeine"]);
        s.show("", "");
        s.drag(5); s.pass(10); s.drag(15); s.drop();
        expect(s.turn).toBe(1);
        s.land();
        s.drag(5); s.pass(300); s.drag(10); s.pass(200); s.drop();
        expect(s.turn).toBe(1);
    });
    test("with one thing there is nothing to go through", () => {
        const s = layer(["music"]);
        expect(s.scroll(40, "music", "A")).toBe(false);
        expect(s.notch(1, "music", "A")).toBe(false);
        expect(s.up).toBe(false);
    });
    test("over an open panel it stays out of the way", () => {
        const s = layer(["rec", "music"]);
        s.Island.panel = "agents";
        expect(s.notch(1, "music", "A")).toBe(false);
        expect(s.log).toEqual([]);
    });
});

describe("one source", () => {
    const read = f => readFileSync(f, "utf8");
    const split = read("shell/modules/island/IslandSplit.qml");
    test("names and icons come from the list, not the capsules", () => {
        expect(split).toContain('function iconFor(k) { return k === "caffeine" ? Caffeine.icon : LiveLogic.iconOf(k) || "eye"; }');
        expect(split).not.toContain("glyphFor");
    });
    test("the capsules hold still while the layer is up", () => expect(split).toContain("card: split.hoverCardOut || Live.up"));
    test("an agent's request is always held, and never offered while sharing", () => {
        expect(read("shell/modules/island/LiveCard.qml")).toContain("held: true");
        expect(read("shell/services/Live.qml")).toContain("const ask = hidden ? null : askOf(s);");
        expect(read("shell/components/ui/AskAnswer.qml")).toMatch(/risky: .*\|\| held/);
    });
});
