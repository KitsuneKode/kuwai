import { expect, test } from "bun:test";
import { readFileSync } from "node:fs";
import { join } from "node:path";
import { functions } from "../helpers/qml.mjs";

const PANEL = "shell/modules/island/CalendarPanel.qml";
const src = readFileSync(join(import.meta.dir, "..", "..", PANEL), "utf8");
const TABS = ["calendar", "timers", "alarms", "reminders"];

function parseLength(s) {
    s = String(s || "").trim().toLowerCase();
    let m = /^(\d+):(\d{1,2})$/.exec(s);
    if (m) return +m[1] * 60 + +m[2];
    if (/^\d+(\.\d+)?$/.test(s)) return Math.round(+s * 60);
    let total = 0, any = false;
    const rx = /(\d+(?:\.\d+)?)\s*(h|hr|hrs|hours?|m|min|mins|minutes?|s|sec|secs|seconds?)/g;
    for (let r = rx.exec(s); r; r = rx.exec(s)) { any = true; const u = r[2][0]; total += +r[1] * (u === "h" ? 3600 : u === "m" ? 60 : 1); }
    return any ? Math.round(total) : 0;
}

test("Tab and Shift+Tab cycle the four tabs and wrap", () => {
    const s = functions(PANEL, ["nextTab"], { tabs: TABS });
    expect(s.nextTab("calendar", 1)).toBe("timers");
    expect(s.nextTab("reminders", 1)).toBe("calendar");
    expect(s.nextTab("calendar", -1)).toBe("reminders");
    expect(s.nextTab("nope", 1)).toBe("timers");
});

test("picking a tab replays the swap and ignores unknown or current tabs", () => {
    let replays = 0, focused = 0;
    const s = functions(PANEL, ["pick"], { tabs: TABS, tab: "calendar", swap: { replay() { replays++; } }, Qt: { callLater(f) { f(); } }, focusTab() { focused++; } });
    s.pick("alarms");
    expect([s.tab, replays, focused]).toEqual(["alarms", 1, 1]);
    s.pick("alarms");
    s.pick("weather");
    expect([s.tab, replays]).toEqual(["alarms", 1]);
});

test("a custom timer reads its length and an optional name", () => {
    const s = functions(PANEL, ["timerSpec"], { Timers: { parse: parseLength } });
    expect(s.timerSpec("12m tea")).toEqual({ secs: 720, name: "tea" });
    expect(s.timerSpec("1h30m")).toEqual({ secs: 5400, name: "" });
    expect(s.timerSpec("1:30 eggs boil")).toEqual({ secs: 90, name: "eggs boil" });
    expect(s.timerSpec("25")).toEqual({ secs: 1500, name: "" });
    expect(s.timerSpec("90 sec")).toEqual({ secs: 90, name: "" });
    expect(s.timerSpec("tea")).toBe(null);
    expect(s.timerSpec("")).toBe(null);
    expect(s.timerSpec("0m")).toBe(null);
});

test("starting a timer from the field clears it only when it read", () => {
    const started = [];
    const field = { text: "5m pasta", cleared: 0, clear() { this.cleared++; } };
    const s = functions(PANEL, ["timerSpec", "startTimer"], { Timers: { parse: parseLength, start: (a, b) => started.push([a, b]) }, timerField: field });
    s.startTimer();
    field.text = "soon";
    s.startTimer();
    expect(started).toEqual([[300, "pasta"]]);
    expect(field.cleared).toBe(1);
});

test("the island stays open while a tab other than the calendar is in use", () => {
    expect(src).toMatch(/readonly property bool holdOpen: tab !== "calendar"/);
    expect(src).toMatch(/readonly property Item clockItem: calClock/);
    expect(src).toMatch(/IslandClock \{\s*id: calClock/);
    expect(src.indexOf("id: calClock")).toBeLessThan(src.indexOf("id: tabStrip"));
    expect(src).toMatch(/implicitWidth: Math\.max\(cell \* 7 \+ 44, Theme\.sp\(430\)\)/);
});

test("tabs carry counts and the agenda uses the services' own actions", () => {
    expect(src).toMatch(/badge: Timers\.timers\.length/);
    expect(src).toMatch(/badge: Alarms\.items\.length, alert: Alarms\.ringing !== null/);
    expect(src).toMatch(/badge: Reminders\.items\.length/);
    for (const call of ["Timers.start(preset.modelData.secs", "Timers.startPomo()", "Timers.stopPomo()", "Timers.cancel(", "Alarms.cancel(", "Alarms.snooze(9)", "Alarms.stop()", "Reminders.snooze(", "Reminders.settle(", "Reminders.cancel(", "Alarms.canWake"])
        expect(src).toContain(call);
    expect(src).toMatch(/k >= Qt\.Key_1 && k <= Qt\.Key_4\) pick\(tabs\[k - Qt\.Key_1\]\)/);
    expect(src).toMatch(/else if \(tab !== "calendar"\) return;/);
});
