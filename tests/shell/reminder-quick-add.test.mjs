import { expect, test } from "bun:test";
import { readFileSync } from "node:fs";
import { join } from "node:path";
import { parse } from "../../shell/services/reminderQuickAdd.mjs";
import { callLink } from "../../shell/services/meeting.mjs";
import { safeLink } from "../../shell/services/links.mjs";

const now = new Date(2026, 11, 16, 11, 45);
for (const [input, text, day, hour, minute = 0] of [
    ["tomorrow 5pm", "Reminder", 17, 17],
    ["tomorrow 9:30", "Reminder", 17, 9, 30],
    ["monday 9am", "Reminder", 21, 9],
    ["next monday 9am", "Reminder", 21, 9],
    ["next wednesday 5pm", "Reminder", 23, 17],
    ["call mum at 5", "call mum", 16, 17],
    ["call mum at 5pm", "call mum", 16, 17],
    ["call mom tomorrow 5pm", "call mom", 17, 17],
    ["submit PR in 2h", "submit PR", 16, 13, 45],
    ["in 2h", "Reminder", 16, 13, 45],
    ["standup fri 10:30", "standup", 18, 10, 30],
    ["pay rent 2026-12-20 9am", "pay rent", 20, 9],
    ["  Send  report   Friday at 12 pm ", "Send report", 18, 12],
    ["remind me at 5 to call mum", "call mum", 16, 17],
    ["in 1h30m tea", "tea", 16, 13, 15],
    ["in 2 hours to rest", "rest", 16, 13, 45],
    ["meeting in 1.5 hours", "meeting", 16, 13, 15],
    ["5pm tomorrow review", "review", 17, 17],
    ["at 17:30 standup", "standup", 16, 17, 30],
    ["tomorrow 9am dentist", "dentist", 17, 9],
    ["wake up wed 9am", "wake up", 23, 9],
    ["lunch wed 12pm", "lunch", 16, 12],
    ["midnight at 12am", "midnight", 17, 0],
    ["in 20m", "Reminder", 16, 12, 5],
]) test(input, () => expect(parse(input, now)).toEqual({ text, at: new Date(2026, 11, day, hour, minute).getTime() }));

test("invalid or past explicit times never roll over", () => {
    for (const input of ["", "nothing", "in 0s tea", "pay in 3", "rent 2026-02-30 9am", "2026-02-30 9am",
        "rent 2026-12-15 9am", "rent 2026-13-01 8am", "today 10am tea", "tea 25:30",
        "tea tomorrow 14pm", "tea 12:60", "tea fri 0pm", "buy 2", "in 2horses"])
        expect(parse(input, now), input).toBeNull();
});

test("year boundaries and leap days use local calendar time", () => {
    expect(parse("rest tomorrow 8am", new Date(2026, 11, 31)).at).toBe(+new Date(2027, 0, 1, 8));
    expect(parse("leap 2028-02-29 8am", now).at).toBe(+new Date(2028, 1, 29, 8));
});

test("calendar accepts meeting providers without credentials or authority tricks and passes safeLink", () => {
    for (const host of ["meet.google.com", "us02.zoom.us", "teams.microsoft.com", "cal.com", "app.cal.com", "whereby.com", "meet.jit.si", "jitsi.org"]) {
        const url = "https://" + host + "/room?key=abc";
        expect(callLink("Join " + url)).toBe(url);
        expect(safeLink(url)).toBe(true);
        expect(callLink("https://" + host + ":443@other.example/room")).toBe("");
    }
    expect(safeLink("javascript:alert(1)")).toBe(false);
    expect(safeLink("file:///etc/passwd")).toBe(false);
    expect(callLink("http://meet.google.com/insecure")).toBe("");
});

test("calendar overflow expands on click and reminder parser is type-checked", () => {
    const root = join(import.meta.dir, "..", "..");
    const cal = readFileSync(join(root, "shell/modules/island/CalendarPanel.qml"), "utf8");
    const peek = readFileSync(join(root, "shell/modules/island/DayPeek.qml"), "utf8");
    expect(cal).toContain("property bool dayExpanded: false");
    expect(cal).toContain("onClicked: cal.dayExpanded = true");
    expect(cal).toContain("Links.safeLink(url)");
    expect(peek).toContain("onClicked: { peek.expanded = true; peek.expandDay(peek.day); }");
    expect(readFileSync(join(root, "tsconfig.check.json"), "utf8")).toContain('"shell/services/reminderQuickAdd.mjs"');
});
