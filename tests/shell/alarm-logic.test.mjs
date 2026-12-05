import { expect, test } from "bun:test";
import { parse, nextAt, to12, to24, normalize, add, setOn, stop, snooze, rename, next, check, STALE_MS } from "../../shell/services/alarmLogic.mjs";

const NOW = new Date(2026, 11, 5, 10, 0).getTime();
const at = (day, h, m) => new Date(2026, 11, day, h, m).getTime();

test("typed times keep working: 7:30 gym, 6am, 18:05", () => {
    expect(parse("7:30 gym", NOW)).toEqual({ at: at(6, 7, 30), label: "gym", hour: 7, minute: 30 });
    expect(parse("6am", NOW)).toMatchObject({ hour: 6, minute: 0, label: "Alarm" });
    expect(parse("6pm", NOW)).toMatchObject({ at: at(5, 18, 0), hour: 18 });
    expect(parse("12am", NOW)).toMatchObject({ hour: 0 });
    expect(parse("alarm at 18:05 tea", NOW)).toMatchObject({ hour: 18, minute: 5, label: "tea" });
    expect(parse("25:00", NOW)).toBe(null);
    expect(parse("13pm", NOW)).toBe(null);
    expect(parse("gym", NOW)).toBe(null);
});

test("the next time of day comes round today or tomorrow", () => {
    expect(nextAt(11, 0, NOW)).toBe(at(5, 11, 0));
    expect(nextAt(10, 0, NOW)).toBe(at(6, 10, 0));
    expect(nextAt(9, 59, NOW)).toBe(at(6, 9, 59));
});

test("the wheel's 12-hour half and the day's hour agree", () => {
    expect(to12(0)).toEqual({ h12: 12, pm: false });
    expect(to12(12)).toEqual({ h12: 12, pm: true });
    expect(to12(19)).toEqual({ h12: 7, pm: true });
    expect(to24(12, false)).toBe(0);
    expect(to24(12, true)).toBe(12);
    expect(to24(7, true)).toBe(19);
});

test("alarms saved before toggles existed read as on, with their time of day", () => {
    expect(normalize({ id: 3, label: "Gym", at: at(6, 7, 30) }, NOW)).toEqual({ id: 3, label: "Gym", hour: 7, minute: 30, at: at(6, 7, 30), on: true });
    expect(normalize({ id: 4, at: at(6, 6, 0), on: false }, NOW).on).toBe(false);
});

test("stopping keeps the alarm, off; turning it on sets the next time", () => {
    let list = add([], 7, 30, "Gym", NOW);
    const id = list[0].id;
    expect(list[0]).toMatchObject({ label: "Gym", on: true, at: at(6, 7, 30) });
    list = stop(list, id);
    expect(list[0].on).toBe(false);
    expect(next(list)).toBe(null);
    list = setOn(list, id, true, at(6, 8, 0));
    expect(list[0]).toMatchObject({ on: true, at: at(7, 7, 30) });
    expect(add([], 9, 0, "  ", NOW)[0].label).toBe("Alarm");
    expect(rename(list, id, "Run")[0].label).toBe("Run");
});

test("snooze rings again in nine minutes and says it's snoozed", () => {
    let list = add([], 7, 30, "", NOW);
    list = snooze(list, list[0].id, 9, NOW);
    expect(list[0]).toMatchObject({ on: true, snoozed: true, at: NOW + 9 * 60000 });
    expect(stop(list, list[0].id)[0].snoozed).toBeUndefined();
});

test("off alarms sort after on ones and never come due", () => {
    let list = add(add([], 11, 0, "b", NOW), 10, 30, "a", NOW + 1);
    expect(list.map(a => a.label)).toEqual(["a", "b"]);
    list = stop(list, list[0].id);
    expect(list.map(a => a.label)).toEqual(["b", "a"]);
    expect(next(list).label).toBe("b");
    const due = check(list, at(5, 11, 1), -1);
    expect(due.due.label).toBe("b");
    expect(check(list, at(5, 11, 1), list[0].id).due).toBe(null);
});

test("an alarm missed by more than an hour is stale, not rung", () => {
    const list = add([], 7, 0, "", NOW);
    const late = list[0].at + STALE_MS + 1;
    const r = check(list, late, -1);
    expect(r.due).toBe(null);
    expect(r.stale.length).toBe(1);
});
