import { expect, test } from "bun:test";
import { readFileSync } from "node:fs";
import { join } from "node:path";
import { functions } from "../helpers/qml.mjs";

const PANEL = "shell/modules/island/CalendarPanel.qml";
const src = readFileSync(join(import.meta.dir, "..", "..", PANEL), "utf8");
const TABS = ["calendar", "timers", "alarms", "reminders"];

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

const timersSrc = readFileSync(join(import.meta.dir, "..", "..", "shell/modules/island/CalendarTimers.qml"), "utf8");
const alarmsSrc = readFileSync(join(import.meta.dir, "..", "..", "shell/modules/island/CalendarAlarms.qml"), "utf8");
const monthSrc = readFileSync(join(import.meta.dir, "..", "..", "shell/modules/island/CalendarMonth.qml"), "utf8");

test("a timer is set on the wheel, a preset starts at once, and the label is optional", () => {
    const started = [];
    const field = { text: " tea ", cleared: 0, clear() { this.cleared++; } };
    const wheel = { shown: [], show(s) { this.shown.push(s); } };
    const s = functions("shell/modules/island/CalendarTimers.qml", ["startTimer", "startPreset"], { length: 300, Timers: { start: (a, b) => started.push([a, b]) }, nameField: field, wheel });
    s.startTimer();
    s.length = 0;
    s.startTimer();
    s.startPreset(60);
    expect(started).toEqual([[300, "tea"], [60, "tea"]]);
    expect(wheel.shown).toEqual([60]);
    expect(s.length).toBe(60);
    expect(timersSrc).toMatch(/DurationWheel \{/);
    expect(timersSrc).toMatch(/model: Timers\.presets/);
});

test("an alarm comes from the wheel, or from a time typed in the label field", () => {
    const added = [];
    const field = { text: "", clear() { this.text = ""; } };
    const Alarms = { addAt: (h, m, n) => added.push([h, m, n]) };
    const s = functions("shell/modules/island/CalendarAlarms.qml", ["addAlarm"], { typed: null, hour: 6, minute: 45, Alarms, field });
    field.text = "Run";
    s.addAlarm();
    s.typed = { hour: 7, minute: 30, label: "gym" };
    s.addAlarm();
    s.typed = { hour: 6, minute: 0, label: "Alarm" };
    s.addAlarm();
    expect(added).toEqual([[6, 45, "Run"], [7, 30, "gym"], [6, 0, ""]]);
    expect(alarmsSrc).toMatch(/TimeWheel \{/);
    expect(alarmsSrc).toMatch(/Toggle \{/);
    expect(alarmsSrc).toMatch(/Alarms\.setOn\(/);
    expect(alarmsSrc).toMatch(/"No alarms yet"/);
});

test("the month draws plain numbers: no ring on every day, today filled, dots for events", () => {
    expect(monthSrc).not.toMatch(/FocusRing \{ focusOf: cal/);
    expect(monthSrc).toMatch(/FocusRing \{ focusOf: null; cursor: day\.isSel && mv\.keyFocus \}/);
    expect(monthSrc).toMatch(/day\.isToday \? Theme\.accentFill/);
    expect(monthSrc).not.toMatch(/border\.width: day\./);
    expect(monthSrc).toMatch(/G\.marks\(count\)/);
    expect(monthSrc).toMatch(/DayPeek \{/);
});

test("the island stays open while a tab other than the calendar is in use", () => {
    expect(src).toMatch(/readonly property bool holdOpen: tab !== "calendar"/);
    expect(src).toMatch(/readonly property Item clockItem: calClock/);
    expect(src).toMatch(/IslandClock \{\s*id: calClock/);
    expect(src.indexOf("id: calClock")).toBeLessThan(src.indexOf("id: tabStrip"));
    expect(src).toMatch(/implicitWidth: Math\.max\(cell \* 7 \+ Theme\.s4 \* 2, Theme\.sp\(430\)\)/);
});

test("tabs carry counts and the agenda uses the services' own actions", () => {
    expect(src).toMatch(/badge: Timers\.timers\.length/);
    expect(src).toMatch(/badge: Alarms\.armed\.length, alert: Alarms\.ringing !== null/);
    expect(src).toMatch(/badge: Reminders\.items\.length/);
    const all = src + timersSrc + alarmsSrc;
    for (const call of ["Timers.startPomo()", "Timers.stopPomo()", "Timers.nextPhase()", "Timers.cancel(", "Timers.toggle(", "Alarms.cancel(", "Alarms.snooze(Alarms.snoozeMinutes)", "Alarms.stop()", "Reminders.snooze(", "Reminders.settle(", "Reminders.cancel(", "Alarms.canWake"])
        expect(all).toContain(call);
    expect(src).toMatch(/k >= Qt\.Key_1 && k <= Qt\.Key_4\) pick\(tabs\[k - Qt\.Key_1\], "key"\)/);
    expect(src).toMatch(/else if \(tab !== "calendar" \|\| Nav\.chorded\(event\.modifiers\)/);
    expect(src).toMatch(/letters: tab === "calendar" \? \[\{ k: "T", t: "Today"/);
    expect(src).toMatch(/\[Qt\.Key_PageUp\]: "prevMonth"/);
});
