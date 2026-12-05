import { expect, test } from "bun:test";
import { gridDays, shiftMonth, navigate, isoWeek, marks, tone, eventsOn, countsFor, sameDay, MAX_DOTS } from "../../shell/services/calendarGrid.mjs";

const d = (y, m, day) => new Date(y, m - 1, day);
const ymd = x => [x.getFullYear(), x.getMonth() + 1, x.getDate()];

test("the grid is six weeks from the locale's first day, the 1st after its lead", () => {
    const days = gridDays(d(2026, 12, 1), 1);
    expect(days.length).toBe(42);
    expect(ymd(days[0])).toEqual([2026, 11, 30]);
    expect(ymd(days[1])).toEqual([2026, 12, 1]);
    expect(ymd(days[41])).toEqual([2027, 1, 10]);
    expect(ymd(gridDays(d(2026, 2, 1), 0)[0])).toEqual([2026, 2, 1]);
});

test("turning the month keeps the day, clamped to the month's last", () => {
    const r = shiftMonth(d(2026, 1, 1), d(2026, 1, 31), 1);
    expect(ymd(r.month)).toEqual([2026, 2, 1]);
    expect(ymd(r.selected)).toEqual([2026, 2, 28]);
    const back = shiftMonth(d(2026, 1, 1), d(2026, 1, 15), -1);
    expect(ymd(back.month)).toEqual([2025, 12, 1]);
    expect(ymd(back.selected)).toEqual([2025, 12, 15]);
    expect(ymd(shiftMonth(d(2028, 1, 1), d(2028, 1, 30), 1).selected)).toEqual([2028, 2, 29]);
});

test("arrows walk days and weeks across month edges, T comes home", () => {
    const today = d(2026, 12, 5);
    let r = navigate("left", d(2026, 12, 1), d(2026, 12, 1), today);
    expect(ymd(r.selected)).toEqual([2026, 11, 30]);
    expect(ymd(r.month)).toEqual([2026, 11, 1]);
    r = navigate("down", d(2026, 12, 1), d(2026, 12, 28), today);
    expect(ymd(r.selected)).toEqual([2027, 1, 4]);
    expect(ymd(r.month)).toEqual([2027, 1, 1]);
    r = navigate("right", d(2026, 12, 1), d(2026, 12, 10), today);
    expect(ymd(r.month)).toEqual([2026, 12, 1]);
    r = navigate("up", d(2026, 12, 1), d(2026, 12, 10), today);
    expect(ymd(r.selected)).toEqual([2026, 12, 3]);
    r = navigate("nextMonth", d(2026, 12, 1), d(2026, 12, 31), today);
    expect(ymd(r.selected)).toEqual([2027, 1, 31]);
    r = navigate("today", d(2027, 3, 1), d(2027, 3, 9), today);
    expect(ymd(r.selected)).toEqual([2026, 12, 5]);
    expect(ymd(r.month)).toEqual([2026, 12, 1]);
});

test("ISO weeks, including the year's edges", () => {
    expect(isoWeek(d(2026, 12, 5))).toBe(49);
    expect(isoWeek(d(2026, 1, 1))).toBe(1);
    expect(isoWeek(d(2027, 1, 1))).toBe(53);
    expect(isoWeek(d(2024, 12, 30))).toBe(1);
});

test("a day shows up to three dots; more becomes a count", () => {
    expect(marks(0)).toEqual({ dots: 0, count: "" });
    expect(marks(1)).toEqual({ dots: 1, count: "" });
    expect(marks(MAX_DOTS)).toEqual({ dots: 3, count: "" });
    expect(marks(4)).toEqual({ dots: 0, count: "4" });
    expect(marks(12)).toEqual({ dots: 0, count: "12" });
});

test("an event's tone follows the panel's clock", () => {
    const now = d(2026, 12, 5).getTime() + 10 * 3600000;
    expect(tone({ start: now - 7200000, end: now - 3600000 }, now)).toBe("past");
    expect(tone({ start: now - 600000, end: now + 600000 }, now)).toBe("now");
    expect(tone({ start: now + 600000, end: now + 1200000 }, now)).toBe("later");
    expect(tone({ start: now - 600000, end: now + 600000, allDay: true }, now)).toBe("allDay");
});

test("events land on every day they overlap, counted per cell", () => {
    const day = d(2026, 12, 5);
    const at = h => day.getTime() + h * 3600000;
    const events = [
        { start: at(9), end: at(10) },
        { start: at(23), end: at(26) },
        { start: at(-24), end: at(0) },
    ];
    expect(eventsOn(events, day).length).toBe(2);
    expect(eventsOn(events, d(2026, 12, 6)).length).toBe(1);
    expect(countsFor(events, [d(2026, 12, 4), day, d(2026, 12, 6)])).toEqual([1, 2, 1]);
    expect(sameDay(new Date(at(23)), day)).toBe(true);
});
