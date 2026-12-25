import { describe, expect, test } from "bun:test";
import { readFileSync } from "node:fs";
import { STARTER, starterOf, ESSENTIALS, CHIPS, GROUP_ORDER, iconOf, glyphNames } from "../../shell/services/shortcutMeta.mjs";
import { TRACKPAD_GESTURES, MAC_KEY_SUMMARY, gestureAction, gesturePaletteEntries, toggleLayout } from "../../shell/services/inputCatalog.mjs";
import { entries as phosphor } from "../../shell/config/icons.mjs";

const read = p => readFileSync(new URL("../../" + p, import.meta.url), "utf8");

describe("starter shortcut set", () => {
  test("stays under 40 shortcuts and keeps Essentials intact", () => {
    expect(STARTER.length).toBeGreaterThan(20);
    expect(STARTER.length).toBeLessThan(40);
    expect(new Set(STARTER).size).toBe(STARTER.length);
    for (const id of ESSENTIALS) expect(STARTER).toContain(id);
  });

  test("resolves live moved chords by default aid", () => {
    const entries = [
      { kind: "bind", aid: "SUPER+A", group: "Shell", text: "Launcher", keys: "SUPER + space" },
      { kind: "bind", aid: "SUPER+Q", group: "Windows", text: "Close window", keys: "SUPER + Q" },
      { kind: "bind", aid: "SUPER+CTRL+ALT+Z", group: "Screens", text: "Note a frozen window", keys: "SUPER + CTRL + ALT + Z" }
    ];
    const s = starterOf(entries);
    expect(s.map(e => e.aid)).toEqual(["SUPER+A", "SUPER+Q"]);
    expect(s[0].keys).toBe("SUPER + space");
    expect(s[0].starter).toBe(true);
  });
});

describe("gestures and input catalog", () => {
  test("Gestures chip and icon are wired in shortcutMeta", () => {
    expect(CHIPS).toContain("Gestures");
    expect(GROUP_ORDER).toContain("Gestures");
    expect(phosphor[iconOf({ kind: "gesture", group: "Gestures", text: "Open Mission Control" }).glyph]).toBeDefined();
    for (const g of glyphNames()) expect(phosphor[g], g).toBeDefined();
  });

  test("gesturePaletteEntries reflects live state overrides and disabled gestures", () => {
    const def = gesturePaletteEntries({});
    expect(def.some(e => e.id === "g:3h" && e.text.includes("Switch workspace"))).toBe(true);
    expect(def.find(e => e.id === "g:notch-wheel")?.text).toBe("Turn through what’s live");
    expect(def.some(e => e.id === "g:notch-drop")).toBe(true);

    const custom = gesturePaletteEntries({ "gest.3h": "off", "gest.3v": "volume", "mouse.edge-tile": "off" }, { notchWheelVolume: true });
    expect(custom.some(e => e.id === "g:3h")).toBe(false);
    expect(custom.find(e => e.id === "g:3v")?.text).toBe("Adjust volume");
    expect(custom.find(e => e.id === "g:notch-wheel")?.text).toBe("Volume up and down");
    expect(custom.some(e => e.id === "g:edge-tile")).toBe(false);
  });

  test("every trackpad gesture has a valid diagram kind and default choice", () => {
    for (const g of TRACKPAD_GESTURES) {
      expect(["swipe-h", "swipe-v", "pinch"]).toContain(g.diagram);
      expect(g.choices.some(c => c.id === g.defaultAction)).toBe(true);
      expect(gestureAction({}, g)).toBe(g.defaultAction);
    }
    expect(MAC_KEY_SUMMARY.length).toBeGreaterThanOrEqual(7);
  });

  test("Shortcuts.qml dispatches macKeys live to Hyprland", () => {
    const src = read("shell/modules/Shortcuts.qml");
    expect(src).toContain("Settings.macKeys");
    expect(src).toContain("kuwai.mac_keys(true)");
    expect(src).toContain("kuwai.mac_keys(false)");
  });
});

test("adding or removing a layout keeps the variants of the others", () => {
  expect(toggleLayout("us,de", "intl,nodeadkeys", "fr")).toEqual({ layout: "us,de,fr", variant: "intl,nodeadkeys," });
  expect(toggleLayout("us,de", "intl,nodeadkeys", "us")).toEqual({ layout: "de", variant: "nodeadkeys" });
  expect(toggleLayout("us,de", ",nodeadkeys", "de")).toEqual({ layout: "us", variant: "" });
  expect(toggleLayout("de", "nodeadkeys", "de")).toEqual({ layout: "us", variant: "" });
  expect(toggleLayout(undefined, undefined, "de")).toEqual({ layout: "us,de", variant: "" });
});
