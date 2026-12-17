import { describe, expect, test } from "bun:test";
import { readFileSync } from "node:fs";
import { keyRows, rowKeyOf } from "../../shell/modules/island/launcherModes.mjs";
import { withKeys, shortcutRowKey, settingRowKey } from "../../shell/services/rowKeys.mjs";

const read = (/** @type {string} */ f) => readFileSync(new URL("../../" + f, import.meta.url), "utf8");

describe("searchable lists keep their rows while you type", () => {
  test("every launcher row has a stable, unique key", () => {
    const app = { kind: "app", entry: { id: "firefox.desktop" }, name: "Firefox" };
    const rows = keyRows([
      { kind: "header", name: "Top hit" }, app,
      { kind: "header", name: "Applications" }, { ...app, name: "Firefox again" },
      { kind: "window", toplevel: { address: "0xabc" }, name: "Docs" },
      { kind: "action", action: { name: "Lock" }, name: "Lock" },
      { kind: "file", path: "/home/u/a.txt", name: "a.txt" },
      { kind: "calc", name: "4" }, { kind: "dock", name: "Frequent" },
      { kind: "tips", name: "", sub: "Searching…" }, { kind: "tips", name: "", sub: "Again" },
      { kind: "proc", proc: { pid: 42 }, name: "node" },
      { kind: "emoji", ch: "😀", name: "grin" },
      { kind: "setting", page: "power", name: "Power" },
      { kind: "kura", hit: { id: 7 }, name: "shot" },
    ]);
    const keys = rows.map(r => r.rowKey);
    expect(new Set(keys).size).toBe(keys.length);
    expect(keys).toEqual(["header:Top hit", "app:firefox.desktop", "header:Applications", "app:firefox.desktop#1",
      "window:0xabc", "action:Lock", "file:/home/u/a.txt", "calc", "dock", "tips", "tips#1", "proc:42", "emoji:😀",
      "setting:power", "kura:7"]);
    expect(rowKeyOf({ kind: "web", url: "https://x" })).toBe("web:https://x");
    expect(rows[1]).not.toBe(app);
    expect(app.rowKey).toBeUndefined();
  });

  test("the same row keeps its key as the query changes", () => {
    const a = keyRows([{ kind: "header", name: "Applications" }, { kind: "app", entry: { id: "x" }, name: "X", pos: [0] }]);
    const b = keyRows([{ kind: "header", name: "Applications" }, { kind: "app", entry: { id: "x" }, name: "X", pos: [0, 1] }]);
    expect(a.map(r => r.rowKey)).toEqual(b.map(r => r.rowKey));
  });

  test("palettes and settings key their rows too", () => {
    const keys = withKeys([{ header: "Essentials" }, { id: "b3" }, { header: "Windows" }, { id: "b3" }], shortcutRowKey).map(r => r.rowKey);
    expect(keys).toEqual(["header:Essentials", "entry:b3", "header:Windows", "entry:b3#1"]);
    expect(settingRowKey({ section: { id: "power" }, row: { group: "On power", key: "idleLockAc", label: "Lock" } })).toBe("setting:power:On power/idleLockAc");
  });

  test("lists bind a keyed ScriptModel and keep old hits until new ones arrive", () => {
    const launcher = read("shell/modules/island/LauncherPanel.qml");
    expect(launcher).toContain('model: ScriptModel { values: launcher.results; objectProp: "rowKey" }');
    expect(launcher).toContain("readonly property var results: Modes.keyRows(plainResults)");
    expect(launcher).toMatch(/for \(const w of windowSnap\)/);
    expect(launcher).not.toMatch(/readonly property var plainResults: \{[\s\S]*Hyprland\.toplevels\.values[\s\S]*function topHit/);
    expect(launcher).toMatch(/if \(!wantFiles \|\| query\.trim\(\) === "" \|\| fileAsk\.length < 2\) \{ fileHits = \[\]; fileFor = ""; \}/);
    expect(read("shell/services/Kura.qml")).toContain('if (t === "" && peekHits.length) peekHits = [];');
    expect(read("shell/modules/island/KeysPanel.qml")).toContain('objectProp: "rowKey"');
    expect(read("shell/modules/island/KuraPanel.qml")).toContain('objectProp: "rowKey"');
    expect(read("shell/modules/island/SettingsPanel.qml")).toContain('objectProp: "rowKey"');
    expect(read("shell/components/FluidHighlight.qml")).toContain("if (target.y === 0 && target.index > 0 && deferrals < 3) { deferrals++; scheduleFollow(); return; }");
  });
});
