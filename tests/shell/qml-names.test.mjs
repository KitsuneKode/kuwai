import { expect, test } from "bun:test";
import { readFileSync } from "node:fs";
import { Glob } from "bun";

const apart = new Set([
  "modules/assistant/ai/ModelPickerMenu.qml row", "modules/lock/Lock.qml face", "modules/notes/NotesPanel.qml editor",
  "modules/island/UpdatesPanel.qml pkg", "modules/island/UsagePanel.qml line", "modules/island/CommandsPanel.qml row",
  "modules/island/MeetingPanel.qml row", "services/WallFx.qml after",
]);

test("an id never takes the name of a property: inside the file the id wins, and the property is never read", () => {
  const root = new URL("../../shell/", import.meta.url).pathname;
  const clashes = [];
  for (const file of new Glob("**/*.qml").scanSync(root)) {
    const src = readFileSync(root + file, "utf8").replace(/\/\/[^\n]*/g, "");
    const ids = new Set([...src.matchAll(/^\s*(?:[A-Z][\w.]* \{ )?id: (\w+)\s*(?:$|[;}])/gm)].map(m => m[1]));
    for (const m of src.matchAll(/\bproperty\s+(?!alias\b)[\w.<>]+\s+(\w+)/g))
      if (ids.has(m[1]) && !apart.has(file + " " + m[1])) clashes.push(file + " " + m[1]);
  }
  expect(clashes).toEqual([]);
});
