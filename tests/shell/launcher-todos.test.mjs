import { expect, test } from "bun:test";
import { functions } from "../helpers/qml.mjs";
import * as N from "../../shell/modules/notes/notes.mjs";
import * as Modes from "../../shell/modules/island/launcherModes.mjs";
import * as Quick from "../../shell/services/reminderQuickAdd.mjs";

const { todoRows } = functions("shell/modules/island/launcher/LauncherTodos.qml", ["todoRows"], { N });
const inbox = "# Inbox\n- [ ] Read the docs\n- [x] Plan the weekend\n~~~\n- [ ] Ignore quoted examples\n~~~\n- [ ] Read the docs\n";
const rows = q => todoRows(q, inbox, "12345", "", false, "");

test("show actionable Markdown tasks, preserve identical titles, skip code blocks", () => {
    const matches = rows("todo find docs").filter(r => r.kind === "todoDone");
    expect(matches.map(t => t.key)).toEqual(["1","6"]);
    expect(matches.map(Modes.rowKeyOf)).toEqual(["todoDone:1","todoDone:6"]);
    expect(rows("todo")[0].name).toBe("2 open · 1 completed");
    expect(rows("todo done")[1].name).toBe("Plan the weekend");
    expect(rows("todo done")[1].kind).toBe("todoReopen");
});

test("never silently add an existing item or toggle a task from an unfinished add", () => {
    expect(rows("todo Read the docs")[1].kind).toBe("todoSwitch");
    expect(rows("todo add")[0].kind).toBe("tips");
    expect(rows("todo find missing")[1].kind).toBe("tips");
    expect(rows("todo add done today")[1]).toMatchObject({kind:"todoAdd",name:"done today"});
    expect(todoRows("todo X", inbox, "", "", true, "")[0].sub).toBe("Saving…");
    expect(todoRows("todo X", inbox, "", "Inbox changed", false, "")[0].kind).toBe("todoRetry");
});

test("the menu's reminder is editable, and assistive descriptions name the action", () => {
    const reminder = Quick.parse("remind me in 30m to Read the docs", new Date(2026,8,1,10,0));
    expect(reminder.text).toBe("Read the docs");
    expect(new Date(reminder.at).getMinutes()).toBe(30);
    expect(Modes.spokenOf({rows:rows("todo"),current:1})).toContain("Enter to complete");
    expect(Modes.hints({query:"todo done",row:rows("todo done")[1]})[0]).toEqual(["↵","Reopen"]);
});

test("pins keep their order ahead of usage, even with stale IDs and duplicate desktop entries", () => {
    const apps = "ABCDEFGHIJK".split("").map(id => ({id, name:id}));
    const rows = Modes.topApps([...apps, apps[1]], ["C","missing","B","C"], id => id === "C" ? 0 : 10);
    expect(rows.map(x=>x.name)).toEqual(["C","B","A","D","E","F","G","H"]);
    expect(rows.filter(x=>x.pinned).length).toBe(2);
    expect(Modes.spokenOf({rows:[{kind:"dock",items:rows}],current:0})).toBe("C, pinned app 1 of 8");
    expect(Modes.topApps(apps,[],()=>0)).toEqual([]);
});
