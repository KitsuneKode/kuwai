import { describe, expect, test } from "bun:test";
import { readFileSync } from "node:fs";
import { arrange, flightReach, heights, keyScreen, laneOf, laneScreen, offsetOf, placeOn, pointerOver, unplaced } from "../../shell/modules/notifications/toastLanes.mjs";
import { hudScreen } from "../../shell/modules/osd/state.mjs";

const SCREENS = ["eDP-1", "DP-2"];
const read = p => readFileSync(new URL("../../" + p, import.meta.url), "utf8");

describe("a new toast goes to the focused screen", () => {
  test("Hyprland's answer if it's a screen, else the focused one, else any", () => {
    expect(placeOn("DP-2", "eDP-1", SCREENS)).toBe("DP-2");
    expect(placeOn("HDMI-A-1", "eDP-1", SCREENS)).toBe("eDP-1");
    expect(placeOn("", "gone", SCREENS)).toBe("eDP-1");
    expect(placeOn("", "", [])).toBe("");
  });

  test("only toasts without a screen are placed, leaving ones too (so they can finish leaving)", () => {
    const a = { screen: "eDP-1" }, b = { screen: "" }, c = { leaving: true };
    expect(unplaced([a, b, c])).toEqual([b, c]);
  });
});

describe("a toast already showing stays where it came up", () => {
  const old = { screen: "eDP-1", cardHeight: 80 };
  const fresh = { screen: "DP-2", cardHeight: 60 };
  const waiting = { screen: "", cardHeight: 70 };

  test("each screen shows its own lane; an unplaced toast shows nowhere yet", () => {
    const stack = [fresh, old, waiting];
    expect(laneOf(stack, "eDP-1", "DP-2", SCREENS)).toEqual([old]);
    expect(laneOf(stack, "DP-2", "DP-2", SCREENS)).toEqual([fresh]);
    expect(laneOf(stack, "", "DP-2", SCREENS)).toEqual([]);
  });

  test("focus moving does not move a lane", () => {
    expect(laneOf([old], "eDP-1", "DP-2", SCREENS)).toEqual([old]);
    expect(laneOf([old], "DP-2", "DP-2", SCREENS)).toEqual([]);
  });

  test("a screen that went away hands its toasts to the focused one", () => {
    const orphan = { screen: "HDMI-A-1", cardHeight: 50 };
    expect(laneScreen(orphan.screen, "DP-2", SCREENS)).toBe("DP-2");
    expect(laneOf([orphan, fresh], "DP-2", "DP-2", SCREENS)).toEqual([orphan, fresh]);
    expect(laneScreen("", "DP-2", SCREENS)).toBe("");
  });

  test("the keyboard goes to the focused screen's lane, else the newest toast's", () => {
    expect(keyScreen([fresh, old], "eDP-1", SCREENS)).toBe("eDP-1");
    expect(keyScreen([fresh, old], "DP-2", SCREENS)).toBe("DP-2");
    expect(keyScreen([old], "DP-2", SCREENS)).toBe("eDP-1");
    expect(keyScreen([{ screen: "DP-2", leaving: true }, old], "DP-2", SCREENS)).toBe("eDP-1");
    expect(keyScreen([waiting], "DP-2", SCREENS)).toBe("");
  });
});

describe("each lane is laid out on its own", () => {
  const lane = [{ cardHeight: 80 }, { cardHeight: 60 }, { cardHeight: 70 }, { cardHeight: 90 }];

  test("offsets add the heights in front plus a gap", () => {
    expect(offsetOf(lane, 0, 14)).toBe(0);
    expect(offsetOf(lane, 2, 14)).toBe(80 + 14 + 60 + 14);
    expect(offsetOf(lane, 9, 14)).toBe(80 + 60 + 70 + 90 + 4 * 14);
  });

  test("only the first three take room", () => {
    expect(heights(lane, 3, 14)).toEqual({ front: 80, shown: 3, collapsed: 80 + 28, expanded: 80 + 14 + 60 + 14 + 70 });
    expect(heights([], 3, 14)).toEqual({ front: 0, shown: 0, collapsed: 0, expanded: 0 });
    expect(heights([{ cardHeight: 40 }], 3, 14)).toEqual({ front: 40, shown: 1, collapsed: 40, expanded: 40 });
  });
});

describe("the order of the stack", () => {
  const a = { id: "a" }, b = { id: "b" }, c = { id: "c" };

  test("newest first while nobody is on it", () => {
    expect(arrange([a], [c, b, a], false)).toEqual([c, b, a]);
  });

  test("held: what is there keeps its place and a new one waits below", () => {
    expect(arrange([b, a], [c, b, a], true)).toEqual([b, a, c]);
    expect(arrange([], [a], true)).toEqual([a]);
  });

  test("held: one that left closes up without reordering the rest", () => {
    expect(arrange([c, b, a], [c, a], true)).toEqual([c, a]);
  });

  test("let go: the one that waited comes to the front", () => {
    expect(arrange(arrange([b, a], [c, b, a], true), [c, b, a], false)).toEqual([c, b, a]);
  });
});

describe("where the pointer counts", () => {
  test("a flung card can be caught as far down as it hung", () => {
    expect(flightReach([{ flung: true, reach: 180 }, { reach: 900 }])).toBe(180);
    expect(flightReach([{ cardHeight: 80 }])).toBe(0);
  });

  test("only a pointer already where the toast lands lets clicks through", () => {
    const land = { right: 1600, top: 0, width: 440, height: 110 };
    expect(pointerOver({ ...land, x: 1500, y: 60 })).toBe(true);
    expect(pointerOver({ ...land, x: 1100, y: 60 })).toBe(false);
    expect(pointerOver({ ...land, x: 1500, y: 140 })).toBe(false);
  });
});

describe("the toasts' surface", () => {
  const popups = read("shell/modules/notifications/Popups.qml");
  const card = read("shell/modules/notifications/NotifCard.qml");
  const item = read("shell/services/NotifItem.qml");

  test("asks Hyprland which screen has focus, not which is under the pointer", () => {
    expect(popups).toContain("Screens.refresh(name => { root.placing = false; root.placeAll(name); });");
    expect(popups).not.toContain("underPointer");
    expect(popups).toContain("onStackChanged: if (Lanes.unplaced(stack).length) place()");
  });

  test("a card is laid out by its screen's lane, hover fans out only that lane", () => {
    expect(popups).toContain("NotifCard { stack: root; lane: win }");
    expect(popups).toContain("(root.hoveredOn === name || root.interacting || root.pinnedOpen) && live.length > 1");
    expect(card).toContain("readonly property int index: lane.live.indexOf(item)");
    expect(card).not.toMatch(/stack\.(live|offsetOf|frontHeight|expanded)\b/);
  });

  test("a toast forgets its screen once it is off screen, so it comes back where you are", () => {
    expect(item).toContain('onPopupChanged: if (!popup) screen = ""');
    expect(item).not.toMatch(/toJson\(\) \{[^}]*\bscreen\b/);
  });

  test("rehearsal scenes place their toasts on the scene's screen", () => {
    const scenes = JSON.parse(read("tests/ui/scenes.json")).scenes.filter(s => String(s.panel).endsWith("/Popups"));
    expect(scenes.length).toBeGreaterThan(5);
    for (const s of scenes) {
      expect(s.calls).toContainEqual(["placeAll", ["@screen"]]);
      expect((s.after || {}).targets).toBeUndefined();
    }
  });
});

describe("the volume and brightness HUD", () => {
  const base = { screens: SCREENS, focused: "DP-2" };

  test("comes up on the focused screen", () => {
    expect(hudScreen({ ...base, asked: "DP-2", showing: false })).toBe("DP-2");
  });

  test("stays where it is while it shows, even if focus moved", () => {
    expect(hudScreen({ ...base, asked: "DP-2", shown: "eDP-1", showing: true })).toBe("eDP-1");
  });

  test("moves when a monitor is named (its brightness), or once it has gone", () => {
    expect(hudScreen({ ...base, asked: "DP-2", shown: "eDP-1", showing: true, explicit: true })).toBe("DP-2");
    expect(hudScreen({ ...base, asked: "DP-2", shown: "eDP-1", showing: false })).toBe("DP-2");
  });

  test("never a screen that's gone", () => {
    expect(hudScreen({ ...base, asked: "HDMI-A-1", shown: "gone", showing: true })).toBe("DP-2");
    expect(hudScreen({ ...base, asked: "", shown: "eDP-1", showing: false })).toBe("eDP-1");
    expect(hudScreen({ screens: SCREENS, asked: "x" })).toBe("eDP-1");
    expect(hudScreen({ screens: [] })).toBe("");
  });

  test("Osd asks it, and a brightness event names its monitor", () => {
    const osd = read("shell/modules/osd/Osd.qml");
    expect(osd).toContain("OsdState.hudScreen({");
    expect(osd).toContain("hud.present(ev.output, 0, true);");
  });
});
