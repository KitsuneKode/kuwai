import { describe, expect, test } from "bun:test";
import { readFileSync } from "node:fs";
import { SETTINGS_JUMPS, settingsJumps } from "../../shell/modules/island/launcherModes.mjs";
import { functions } from "../helpers/qml.mjs";
import { surface } from "../helpers/surfaces.mjs";

const read = p => readFileSync(new URL("../../" + p, import.meta.url), "utf8");
const launcher = surface("shell/modules/island/LauncherPanel.qml");
const index = read("shell/services/SettingsIndex.qml");
const pages = new Set([...index.matchAll(/\{ id: "([a-z]+)", keys:/g)].map(m => m[1]));

describe("settings pages, one jump away", () => {
  test("every jump goes to a page Settings has", () => {
    expect(pages.size).toBeGreaterThan(10);
    for (const j of SETTINGS_JUMPS) expect(pages.has(j.page)).toBe(true);
  });

  test("the pages people reach for are there", () => {
    expect(SETTINGS_JUMPS.map(j => j.page)).toEqual(["displays", "power", "saver", "appearance", "keyboard", "shortcuts", "notifs", "updates"]);
  });

  test("no jump shares a name with an action (Notifications, Power, Keyboard shortcuts…)", () => {
    const actions = [...launcher.matchAll(/\{ name: "([^"]+)",/g)].map(m => m[1]);
    for (const j of SETTINGS_JUMPS) expect(actions).not.toContain(j.name);
  });

  test("found by name, by what's on the page, or by another word for it", () => {
    expect(settingsJumps("screensaver").map(j => j.page)).toEqual(["saver"]);
    expect(settingsJumps("idle").map(j => j.page)).toEqual(["power"]);
    expect(settingsJumps("refresh rate").map(j => j.page)).toEqual(["displays"]);
    expect(settingsJumps("keybinds").map(j => j.page)).toEqual(["shortcuts"]);
    expect(settingsJumps("toasts").map(j => j.page)).toEqual(["notifs"]);
    expect(settingsJumps("FONT").map(j => j.page)).toEqual(["appearance"]);
    expect(settingsJumps("zzz")).toEqual([]);
    expect(settingsJumps("").length).toBe(SETTINGS_JUMPS.length);
  });
});

describe("where the launcher offers them", () => {
  test("> lists every Controls jump and every settings page", () => {
    for (const name of ["Wi-Fi", "Bluetooth", "Display", "Sound", "Power", "Controls"])
      expect(launcher).toContain(`{ name: "${name}", sub:`);
    expect(launcher).toContain('section("Settings", settingRows(n))');
  });

  test("Display opens Controls without toggling it shut, with a Phosphor mark", () => {
    expect(launcher).toContain('mark: "sun", run: () => Notifs.openControls("", "key")');
    expect(launcher).toContain("mark: a.mark, brand: a.brand })");
  });

  test("both search paths preserve a specific control and avoid duplicate pages", () => {
    const row = { label: "Hover delay", group: "On hover", key: "hoverDelay" };
    const section = { id: "island", label: "Island", glyph: "pill" };
    const scope = functions("shell/modules/island/LauncherPanel.qml", ["settingRows", "jumpRow"], {
      Modes: { settingsJumps }, SettingsIndex: { find: () => [{ section, row }, { section, row: null }] }
    });
    scope.launcher = scope;
    expect(scope.settingRows("")).toHaveLength(SETTINGS_JUMPS.length);
    expect(scope.settingRows("hover delay")).toEqual([{
      kind: "setting", name: row.label, sub: "Settings · Island · On hover",
      glyph: section.glyph, page: section.id, control: row
    }]);
    expect(launcher).toContain("Island.openSettings(r.page, r.control)");
    scope.SettingsIndex.find = () => [
      { section: { id: "lock", label: "Lock Screen" }, row: { label: "Notifications" } },
      { section: { id: "notifs", label: "Notifications" }, row: null }
    ];
    expect(scope.settingRows("notifications")[0].page).toBe("notifs");
  });
  test("opening a control consumes its target once, without editing it", () => {
    const Island = { settingsRow: { label: "Hover delay", key: "hoverDelay", group: "On hover" }, settingsPage: "island" };
    const s = functions("shell/modules/island/SettingsPanel.qml", ["goTo"], {
      Island, SettingsIndex: { page: id => id }, sections: [{ id: "island" }], current: 0,
      query: "", settings: { Window: {}, inPage: () => false }, markLater: { restart() {} },
      target: "", targetKey: "", targetGroup: "", goPending: false
    });
    s.goTo("island");
    expect([s.target, s.targetKey, s.targetGroup, s.goPending]).toEqual(["Hover delay", "hoverDelay", "On hover", true]);
    expect(Island.settingsRow).toBeNull();
    s.goTo("island");
    expect([s.target, s.targetKey, s.targetGroup, s.goPending]).toEqual(["", "", "", false]);
  });
});
test("a Controls match carries its destination through the launcher", () => {
  const row = {label: "Wi-Fi", go: ["controls", "wifi"]};
  const section = {id: "@controls", label: "Controls", elsewhere: true};
  const scope = functions("shell/modules/island/LauncherPanel.qml", ["settingRows", "jumpRow"], {
    Modes: { settingsJumps }, SettingsIndex: { find: () => [{section, row}] }
  });
  scope.launcher = scope;
  const [hit] = scope.settingRows("internet");
  expect(hit.sub).toBe("Opens Controls");
  expect(hit.control.go).toEqual(["controls", "wifi"]);
  expect(launcher).toContain("SettingsIndex.openPlace(Array.from(r.control.go))");
});
