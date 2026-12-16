import { describe, expect, test } from "bun:test";
import { readFileSync } from "node:fs";
import * as Logic from "../../shell/services/switcher.mjs";
import { functions } from "../helpers/qml.mjs";
import { surface } from "../helpers/surfaces.mjs";

const { bareAddress, workspaceLabel, validWorkspace, parseMinimized, originOf, restorePlan } = Logic;
const meta = [
  { address: "aa", from_ws: 2, at: 30 },
  { address: "bb", from_ws: 12, at: 20 },
  { address: "cc", from_ws: 0, at: 10 },
];

describe("where a minimized window came from", () => {
  test("addresses compare bare and lower case, and junk is no address", () => {
    expect(bareAddress("0xABC")).toBe("abc");
    expect(bareAddress("abc")).toBe("abc");
    expect(bareAddress("x'});error('bad')")).toBe("");
    expect(bareAddress(null)).toBe("");
  });

  test("a workspace badge reads as the key you press for it, on any monitor", () => {
    expect(workspaceLabel(2)).toBe("2");
    expect(workspaceLabel(12)).toBe("2");
    expect(workspaceLabel(10)).toBe("10");
    expect(workspaceLabel(20)).toBe("10");
    expect(workspaceLabel(0)).toBe("");
    expect(workspaceLabel(-98)).toBe("");
    expect(validWorkspace(2147483648)).toBe(false);
    expect(validWorkspace(1.5)).toBe(false);
  });

  test("the Lua list parses; anything else is ignored, not an empty list", () => {
    expect(parseMinimized('[{"address":"0xAA","from_ws":3,"at":1},{"address":"bad!","from_ws":2}]'))
      .toEqual([{ address: "aa", from_ws: 3, at: 1 }]);
    expect(parseMinimized('[{"address":"0xbb","from_ws":-99}]')).toEqual([{ address: "bb", from_ws: 0, at: 0 }]);
    expect(parseMinimized("[]")).toEqual([]);
    expect(parseMinimized("error: no such command")).toBeNull();
    expect(parseMinimized('{"address":"aa"}')).toBeNull();
  });

  test("a window's origin is its recorded workspace, or none", () => {
    expect(originOf(meta, "0xaa")).toBe(2);
    expect(originOf(meta, "bb")).toBe(12);
    expect(originOf(meta, "cc")).toBe(0);
    expect(originOf(meta, "dd")).toBe(0);
    expect(originOf([], "aa")).toBe(0);
  });
});

describe("restoring several at once", () => {
  test("each goes back where it came from; unknown origins come here", () => {
    const plan = restorePlan(["cc", "0xbb", "aa", "dd"], meta, 5);
    expect(plan.moves).toEqual([
      { address: "aa", ws: 2 },
      { address: "bb", ws: 12 },
      { address: "cc", ws: 5 },
      { address: "dd", ws: 5 },
    ]);
  });

  test("focus stays on this workspace when something lands here", () => {
    expect(restorePlan(["aa", "cc"], meta, 5).focus).toBe("cc");
    expect(restorePlan(["aa", "bb"], meta, 2).focus).toBe("aa");
  });

  test("when everything goes elsewhere, focus follows the most recently minimized", () => {
    expect(restorePlan(["bb", "aa"], meta, 7).focus).toBe("aa");
  });

  test("bad addresses and duplicates never dispatch; a bad current workspace falls back to 1", () => {
    const plan = restorePlan(["aa", "0xaa", "x'})", ""], [], -1);
    expect(plan.moves).toEqual([{ address: "aa", ws: 1 }]);
    expect(restorePlan([], meta, 3)).toEqual({ moves: [], focus: "" });
  });
});

function switcher(state = {}) {
  const calls = [];
  const s = {
    Logic,
    calls,
    active: true, shown: true, minimizedOnly: false, appOnly: false, workspaceOnly: false, appClass: "",
    index: 0, pinnedAddr: "", minimizedCount: 2, minMeta: meta, mru: ["w1"],
    openWindows: [{ address: "w1" }, { address: "w2" }, { address: "w3" }],
    minimizedWindows: [{ address: "aa" }, { address: "bb" }],
    reads: 0, finished: 0,
    get list() { return this.minimizedOnly ? this.minimizedWindows : this.openWindows; },
    get selected() { return this.list.length ? this.list[Math.max(0, Math.min(this.index, this.list.length - 1))] : null; },
    reveal: { stop() {} },
    Island: { closeSpecial() { calls.push("closeSpecial"); } },
    Hyprland: { focusedWorkspace: { id: 5 }, activeToplevel: null, refreshToplevels() {}, dispatch(v) { calls.push(v); } },
    readMinimized() { s.reads++; },
    finish() { s.finished++; s.active = false; s.minimizedOnly = false; },
    setScope(sc) { s.appOnly = sc === "app"; s.workspaceOnly = sc === "workspace"; s.appClass = ""; },
    ...state,
  };
  return functions("shell/services/Switcher.qml",
    ["originFor", "currentWorkspace", "toggleMinimized", "restoreAddress", "restoreToOrigin", "restoreMany", "restoreAllMinimized"], s);
}
const moves = calls => calls.filter(c => typeof c === "string" && c.includes("window.move")).map(c => [c.match(/address:0x([0-9a-f]+)/)[1], Number(c.match(/workspace = (\d+)/)[1])]);
const focused = calls => calls.filter(c => typeof c === "string" && c.includes("hl.dsp.focus")).map(c => c.match(/address:0x([0-9a-f]+)/)[1]);

describe("M in the switcher", () => {
  test("M goes to the minimized windows, first one picked, origins refreshed", () => {
    const s = switcher({ index: 2 });
    s.toggleMinimized();
    expect(s.minimizedOnly).toBe(true);
    expect(s.index).toBe(0);
    expect(s.pinnedAddr).toBe("aa");
    expect(s.reads).toBe(1);
    expect(s.active).toBe(true);
  });

  test("M again comes back to open windows on the previous window, as Alt+Tab would", () => {
    const s = switcher({ minimizedOnly: true, index: 1 });
    s.toggleMinimized();
    expect(s.minimizedOnly).toBe(false);
    expect(s.index).toBe(1);
    expect(s.pinnedAddr).toBe("w2");
  });

  test("M does nothing with none minimized, or with the switcher closed", () => {
    const none = switcher({ minimizedCount: 0 });
    none.toggleMinimized();
    expect(none.minimizedOnly).toBe(false);
    const closed = switcher({ active: false });
    closed.toggleMinimized();
    expect(closed.minimizedOnly).toBe(false);
  });

  test("M drops a narrowed scope so every minimized window shows", () => {
    const s = switcher({ workspaceOnly: true });
    s.toggleMinimized();
    expect(s.workspaceOnly).toBe(false);
  });
});

describe("restoring from the switcher", () => {
  test("Ctrl+Enter takes the window back to its own workspace", () => {
    const s = switcher({ minimizedOnly: true, index: 1 });
    s.restoreToOrigin();
    expect(s.finished).toBe(1);
    expect(moves(s.calls)).toEqual([["bb", 12]]);
    expect(focused(s.calls)).toEqual(["bb"]);
  });

  test("Ctrl+Enter on a window with no recorded workspace brings it here", () => {
    const s = switcher({ minimizedOnly: true, minimizedWindows: [{ address: "cc" }] });
    s.restoreToOrigin();
    expect(moves(s.calls)).toEqual([["cc", 5]]);
  });

  test("Ctrl+Enter outside the minimized list does nothing", () => {
    const s = switcher();
    s.restoreToOrigin();
    expect(s.calls).toEqual([]);
  });

  test("a plain restore still lands on the current workspace", () => {
    const s = switcher();
    s.restoreAddress("0xaa");
    expect(moves(s.calls)).toEqual([["aa", 5]]);
  });

  test("Restore all sends each window home and keeps you here when one lands here", () => {
    const s = switcher({ minimizedOnly: true, minimizedWindows: [{ address: "aa" }, { address: "bb" }, { address: "cc" }] });
    s.restoreAllMinimized();
    expect(s.finished).toBe(1);
    expect(moves(s.calls)).toEqual([["aa", 2], ["bb", 12], ["cc", 5]]);
    expect(s.calls.every(c => typeof c !== "string" || !c.includes("window.move") || c.includes("follow = false"))).toBe(true);
    expect(focused(s.calls)).toEqual(["cc"]);
  });

  test("restoreMany takes an explicit workspace for windows with no origin", () => {
    const s = switcher();
    s.restoreMany([{ address: "cc" }, { address: "aa" }], 9);
    expect(moves(s.calls)).toEqual([["aa", 2], ["cc", 9]]);
    expect(focused(s.calls)).toEqual(["cc"]);
  });
});

describe("the island's minimized capsule", () => {
  const split = surface("shell/modules/island/IslandSplit.qml");

  test("Restore all from the island goes through the same plan, from that screen's workspace", () => {
    const got = [];
    const s = functions("shell/modules/island/IslandSplit.qml", ["bringBackAll"], {
      minimized: [{ address: "aa" }, { address: "cc" }],
      bar: { screenWs: { id: 14 } },
      Hyprland: { focusedWorkspace: { id: 2 } },
      Switcher: { restoreMany(list, ws) { got.push([list.map(t => t.address), ws]); } },
    });
    s.bringBackAll();
    expect(got).toEqual([[["aa", "cc"], 14]]);
  });

  test("the overflow mark opens the minimized switcher and closes the hover card", () => {
    const seen = [];
    const s = functions("shell/modules/island/IslandSplit.qml", ["showAllMinimized"], {
      closeHoverCard() { seen.push("close"); },
      Switcher: { beginMinimized() { seen.push("switcher"); } },
    });
    s.showAllMinimized();
    expect(seen).toEqual(["close", "switcher"]);
  });

  test("more than three keep the quiet mark (no count at rest), and it opens every preview", () => {
    const caps = readFileSync("shell/modules/island/SplitCapsules.qml", "utf8");
    expect(caps.indexOf("id: minPill")).toBeGreaterThan(0);
    const pill = caps.slice(caps.indexOf("id: minPill"));
    expect(pill).toContain("onTapped: split.showAllMinimized()");
    expect(pill).toContain("Accessible.onPressAction: split.showAllMinimized()");
    expect(pill).toContain('Accessible.name: "Show all " + split.minimized.length + " minimized windows"');
    expect(pill).not.toMatch(/["']\+["']\s*\+/);
  });

  test("one source for what is minimized and where it came from", () => {
    expect(split).toContain("property var minimized: Switcher.minimized");
    expect(split).toContain("readonly property var minOrder: Switcher.minMeta");
    expect(split).not.toContain("kuwai.minimized_json()");
  });
});

describe("the switcher panel", () => {
  const panel = readFileSync("shell/modules/island/SwitcherPanel.qml", "utf8");

  test("M toggles, Ctrl+Enter restores home, Shift+Enter restores all", () => {
    expect(panel).toMatch(/k === Qt\.Key_M && .*Switcher\.toggleMinimized\(\)/);
    expect(panel).toContain("Switcher.minimizedOnly && (event.modifiers & Qt.ControlModifier)) Switcher.restoreToOrigin()");
    expect(panel).toContain("Switcher.minimizedOnly && (event.modifiers & Qt.ShiftModifier)) Switcher.restoreAllMinimized()");
  });

  test("the footer offers the other list, with the count when there is one", () => {
    expect(panel).toContain('["M", Switcher.minimizedCount + " minimized"]');
    expect(panel).toContain('["M", "Open windows"]');
    expect(panel).toContain('["⌃↵", "Back to " + Logic.workspaceLabel(pickedOrigin)]');
  });

  test("minimized cards carry their origin workspace, never the word minimized", () => {
    expect(panel).toContain("visible: Switcher.minimizedOnly ? card.origin > 0 : !!ws");
    expect(panel).toContain("Switcher.minimizedOnly ? Logic.workspaceLabel(card.origin)");
  });
});
