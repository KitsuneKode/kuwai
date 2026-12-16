import { describe, expect, test } from "bun:test";
import { readFileSync } from "node:fs";
import { SETTINGS_JUMPS, settingsJumps } from "../../shell/modules/island/launcherModes.mjs";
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
    expect(launcher).toContain('section("Settings", Modes.settingsJumps(n).map(launcher.jumpRow))');
  });

  test("Display opens Controls without toggling it shut, with a Phosphor mark", () => {
    expect(launcher).toContain('mark: "sun", run: () => Notifs.openControls("", "key")');
    expect(launcher).toContain("mark: a.mark, brand: a.brand })");
  });

  test("a plain search puts jumps first, then pages the index finds, never the same page twice", () => {
    expect(launcher).toContain("const jumps = Modes.settingsJumps(q).map(launcher.jumpRow);");
    expect(launcher).toContain("filter(x => !jumps.some(j => j.page === x.id))");
  });

  test("a jump is a setting row, so it opens Settings on its page", () => {
    expect(launcher).toContain('function jumpRow(j) { return { kind: "setting", name: j.name, sub: j.sub, glyph: j.glyph, page: j.page }; }');
    expect(launcher).toContain("Qt.callLater(() => Island.openSettings(r.page));");
  });
});
