import { expect, test } from "bun:test";
import { functions } from "../helpers/qml.mjs";
import * as MeetingLogic from "../../shell/services/meeting.mjs";

const { parse } = functions("shell/services/Calendar.qml", ["parseTime", "icsText", "parse"], {
    MeetingLogic,
    Date: class extends Date { static now() { return Date.parse("2026-11-18T08:00Z"); } }
});
const event = lines => "BEGIN:VEVENT\nUID:weekly\n" + lines + "\nEND:VEVENT\n";
const series = event("SUMMARY:Original\nDTSTART:20261111T090000Z\nRRULE:FREQ=WEEKLY;COUNT=3\nLOCATION:https://meet.google.com/abc-defg-hij");
const occurrence = "RECURRENCE-ID:20261118T090000Z\n";
const moved = event(occurrence + "DTSTART:20261118T110000Z\nSUMMARY:Moved");
const removed = event(occurrence + "STATUS:CANCELLED");
const titles = text => parse(text).map(e => e.title);

test("a moved meeting removes just its old Join, independent of input order", () => {
    for (const text of [series + moved, moved + series]) {
        const events = parse(text);
        expect(events.map(e => e.title)).toEqual(["Moved", "Original"]);
        expect(events[0].call).toBeFalsy();
        expect(events[1].call).toBeTruthy();
    }
});
test("a cancellation without DTSTART consumes its occurrence and keeps COUNT", () => {
    expect(titles(series + removed)).toEqual(["Original"]);
    expect(titles(series + removed + "X-RICE-END-OF-FILE\n" + series)).toHaveLength(3);
    expect(titles(series + removed.replace("UID:weekly", "UID:other"))).toHaveLength(2);
});
test("latest sequence wins and malformed replacements cannot hide a meeting", () => {
    expect(titles(removed.replace("STATUS", "SEQUENCE:2\nSTATUS") + moved + series)).toEqual(["Original"]);
    expect(titles(series + event(occurrence + "SUMMARY:Broken"))).toEqual(["Original", "Original"]);
    expect(titles(series + moved + moved)).toEqual(["Moved", "Original"]);
});
test("a moved private event stays private even if its replacement omits CLASS", () => {
    const events = parse(moved + series.replace("SUMMARY", "CLASS:PRIVATE\nSUMMARY"));
    expect(events.every(event => event.private)).toBe(true);
});
test("a later cancellation of the series retires earlier moved instances", () => {
    const cancelled = event("STATUS:CANCELLED\nSEQUENCE:3");
    expect(titles(series + moved + cancelled)).toEqual([]);
    expect(titles(cancelled + series + moved)).toEqual([]);
    expect(titles(series + removed + "END:VCALENDAR\nBEGIN:VCALENDAR\n" + series)).toHaveLength(3);
    expect(titles(series + removed.replace("RECURRENCE-ID:", "RECURRENCE-ID;RANGE=THISANDFUTURE:"))).toEqual([]);
});
test("an invalid recurrence ID cannot replace the entire series", () => {
    expect(titles(series + removed.replace("20261118T090000Z", "invalid"))).toEqual(["Original", "Original"]);
});
