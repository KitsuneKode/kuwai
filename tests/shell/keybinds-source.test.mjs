import { describe, expect, test } from "bun:test";
import { readFileSync } from "node:fs";
import { functions } from "../helpers/qml.mjs";
import * as KC from "../../shell/services/keychord.mjs";
import { CHIPS, ESSENTIALS } from "../../shell/services/shortcutMeta.mjs";

const read = (/** @type {string} */ f) => readFileSync(new URL("../../" + f, import.meta.url), "utf8");

describe("one source for every shortcut the shell names", () => {
  const binds = (entries) => functions("shell/services/KeyBinds.qml", ["keysFor", "capsFor", "chordFor", "takePalette"], {
    KC, entries, pinned: false, failed: false, loaded: false,
    get byAid() { const m = {}; for (const e of this.entries) m[e.aid] = e; return m; },
  });

  test("a moved shortcut is shown where it moved; an unknown one keeps its default", () => {
    const kb = binds([{ kind: "bind", aid: "SUPER+A", keys: "SUPER + SPACE" }, { kind: "bind", aid: "SUPER+CODE:10", keys: "SUPER + 1" }]);
    expect(kb.keysFor("SUPER+A")).toBe("SUPER + SPACE");
    expect(kb.capsFor("SUPER+A")).toEqual(["Super", "Space"]);
    expect(kb.chordFor("super + a")).toBe("Super+Space");
    expect(kb.chordFor("SUPER+1")).toBe("Super+1");
    expect(kb.capsFor("SUPER+CTRL+RETURN")).toEqual(["Super", "Ctrl", "↵"]);
    expect(kb.keysFor("SUPER+X", "")).toBe("");
  });

  test("palette.json fills the list; anything else is refused", () => {
    const kb = binds([]);
    expect(kb.takePalette('[{"kind":"bind","aid":"SUPER+N","keys":"SUPER + N"},{"kind":"feature","id":"f:x"}]')).toBe(true);
    expect(kb.entries.map(e => e.aid)).toEqual(["SUPER+N"]);
    expect(kb.loaded).toBe(true);
    expect(kb.takePalette("{broken")).toBe(false);
    expect(kb.takePalette('{"not":"a list"}')).toBe(false);
    kb.pinned = true;
    expect(kb.takePalette("[]")).toBe(false);
    expect(kb.entries.length).toBe(1);
  });

  test("KeyBinds watches the runtime palette and falls back to asking Hyprland", () => {
    const src = read("shell/services/KeyBinds.qml");
    expect(src).toContain('path: Paths.runtime + "/kuwai/palette.json"');
    expect(src).toContain("watchChanges: true");
    expect(src).toMatch(/onLoadFailed: if \(!root\.pinned && !ask\.running\) ask\.running = true/);
  });

  test("the panels name shortcuts through KeyBinds, not typed chords", () => {
    for (const f of ["shell/modules/island/WelcomePanel.qml", "shell/modules/notifications/ShortcutSheet.qml", "shell/modules/island/LauncherActions.qml",
      "shell/modules/island/ActConfirmCard.qml", "shell/modules/island/SwitcherPanel.qml", "shell/modules/island/SplitHoverCard.qml"]) {
      const src = read(f);
      expect(src).toContain("KeyBinds.");
      expect(src).not.toMatch(/"Super\+|\["Super", /);
    }
    const welcome = read("shell/modules/island/WelcomePanel.qml");
    expect(welcome).toContain("SM.ESSENTIALS.map(aid => ({ keys: KeyBinds.capsFor(aid)");
    const settings = read("shell/modules/island/SettingsDisplaysPage.qml");
    expect(settings).toContain('label: "Keys for workspaces"');
    expect(settings).toContain('KeyBinds.chordFor("SUPER+1")');
    expect(settings).not.toContain('"Super+1…9"');
    expect(ESSENTIALS.length).toBe(8);
    expect(CHIPS).toContain("Screens");
  });

  test("Mission Control's back goes the way W.back goes, and a timed-out capture lets go", () => {
    expect(read("shell/modules/overview/Overview.qml")).toContain('else Hyprland.dispatch("kuwai.ws_back()");');
    const page = read("shell/modules/island/ShortcutsPage.qml");
    expect(page).toMatch(/if \(event\.name !== "submap" \|\| !page\.captured\) return;/);
    expect(page).toContain('else if (page.captureSeen) { page.captured = false; page.captureSeen = false; page.stop(true); }');
  });
});
