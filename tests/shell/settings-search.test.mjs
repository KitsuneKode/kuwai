import { describe, expect, test } from "bun:test";
import { readFileSync } from "node:fs";
import { functions } from "../helpers/qml.mjs";

const lib = readFileSync(new URL("../../shell/services/settingsSearch.js", import.meta.url), "utf8").replace(/^\.pragma library\s*$/m, "");
const { search } = new Function(lib + "\nreturn { search };")();
const schema = JSON.parse(readFileSync(new URL("../../shell/config/settings-schema.json", import.meta.url), "utf8"));
const contractLib = readFileSync(new URL("../../shell/config/settingsSchema.js",import.meta.url), "utf8").replace(/^\.pragma library\s*$/m, "");
const { rows: schemaRows } = new Function(contractLib + "\nreturn {rows};")();
const panel = readFileSync(new URL("../../shell/modules/island/SettingsPanel.qml", import.meta.url), "utf8");
const indexSrc = readFileSync(new URL("../../shell/services/SettingsIndex.qml", import.meta.url), "utf8");

const pages = Function("return " + /readonly property var pages:\s*\((\{[^}]*\})\)/.exec(indexSrc)[1])();
const sections = [...indexSrc.matchAll(/\{ id: "(\w+)", keys: "([^"]*)", label: "([^"]+)"/g)].map(m => ({ id: m[1], keys: m[2], label: m[3] }));
const rows = schemaRows(schema);
const first = q => search(sections, rows, q)[0];

describe("the index", () => {
  test("every page in the panel is mapped", () => {
    const ids = [...panel.matchAll(/\bid:\s*(\w+Page)\b/g)].map(m => m[1]).filter(id => id !== "kbPage");
    for (const id of ids) expect(pages[id]).toBeTruthy();
  });
  test("indexes most of the panel's rows", () => expect(rows.length).toBeGreaterThan(55));
  test("an option's label isn't taken for the row's", () => expect(rows.some(r => r.label === "Waybar")).toBe(false));
  test("a row knows its group", () => expect(rows.find(r => r.label === "Hover delay").group).toBe("On hover"));
  test("an untitled group doesn't inherit the title above", () => expect(rows.find(r => r.label === "Who handles idle").group).toBe(""));
  test("a row knows its page", () => expect(rows.find(r => r.label === "Hover delay").page).toBe("bar"));
});

describe("searching", () => {
  test("a row by its name", () => expect(first("hover delay").row.label).toBe("Hover delay"));
  test("a row by a word of its detail", () => expect(search(sections, rows, "waybar").some(r => r.row && r.row.label === "Top bar")).toBe(true));
  test("a row by one of its choices", () => expect(search(sections, rows, "notch").some(r => r.row && r.row.label === "Shape")).toBe(true));
  test("a page by its name comes first", () => {
    const r = first("keyboard");
    expect(r.section.id).toBe("keyboard");
    expect(r.row).toBe(null);
  });
  test("a page by its keywords", () => expect(search(sections, rows, "hypridle").some(r => r.section.id === "power")).toBe(true));
  test("every word must match", () => expect(search(sections, rows, "hover zzzz")).toEqual([]));
  test("one letter isn't a search", () => expect(search(sections, rows, "a")).toEqual([]));
  test("case doesn't matter", () => expect(first("HOVER DELAY").row.label).toBe("Hover delay"));
  test("words across the row and its page: lock screen → On the lock screen, then Lock", () => {
    expect(first("lock screen").row.label).toBe("On the lock screen");
    expect(search(sections, rows, "lock screen").slice(0, 3).some(r => r.row && r.row.label === "Lock")).toBe(true);
  });
  test("one word never lists a whole page", () => expect(search(sections, rows, "hover").every(r => !r.row || /hover/i.test(r.row.label + r.row.detail + r.row.group))).toBe(true));
  test("capped", () => expect(search(sections, rows, "the", 5).length).toBeLessThanOrEqual(5));
  test("the desktop suite is found on About", () => {
    for (const q of ["suite", "apps", "luciole", "install", "file manager"])
      expect(search(sections, rows, q).some(r => r.section.id === "about" && r.row === null)).toBe(true);
  });
});

describe("the found row is the setting, not a label that matches", () => {
  const { foundRow } = functions("shell/modules/island/SettingsPanel.qml", ["foundRow"], {});
  const row = (key, label, group) => ({ row: { key, label }, group });
  test("a result carries its setting's key", () => expect(first("hover delay").row.key).toBe("hoverDelay"));
  test("a row whose label differs from the index is found by its key", () => {
    const rows = [row("other", "Hover delay", "On hover"), row("hoverDelay", "Delay before it opens", "On hover")];
    expect(foundRow(rows, "Hover delay", "hoverDelay", "On hover").key).toBe("hoverDelay");
  });
  test("of two rows with one key, the one in the group", () => {
    const rows = [row("idleLockAc", "Lock", "On power"), row("idleLockAc", "Lock", "On battery")];
    expect(foundRow(rows, "Lock", "idleLockAc", "On battery")).toBe(rows[1].row);
    expect(foundRow(rows, "Lock", "idleLockAc", "Elsewhere")).toBe(rows[0].row);
  });
  test("a row without a key is found by its label", () => {
    expect(foundRow([row("", "Top bar", "")], "Top bar", "", "").label).toBe("Top bar");
    expect(foundRow([row("", "Top bar", "")], "", "", "")).toBe(null);
  });
});

test("hardware rows follow the same devices in search as in Settings", () => {
  const Battery = { present: false };
  const PowerMode = { available: false, gpu: { integrated: "amd", nvidiaPci: "" } };
  const index = functions("shell/services/SettingsIndex.qml", ["find"], {
    Battery, PowerMode, hasTrackpad: false, sections, rows, Find: { search }
  });
  const matches = q => index.find(q, 40).filter(r => r.row).map(r => r.row.label);
  expect(matches("tap to click")).not.toContain("Tap to click");
  expect(matches("drawn by")).not.toContain("Drawn by");
  expect(matches("on battery")).not.toContain("On battery");
  expect(matches("switch by itself")).not.toContain("Switch by itself");
  Battery.present = true;
  PowerMode.available = true;
  PowerMode.gpu.nvidiaPci = "0000:01:00.0";
  index.hasTrackpad = true;
  expect(matches("tap to click")).toContain("Tap to click");
  expect(matches("drawn by")).toContain("Drawn by");
  expect(matches("on battery")).toContain("On battery");
  expect(matches("switch by itself")).toContain("Switch by itself");
});
