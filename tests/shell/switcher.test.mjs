import { describe, expect, test } from "bun:test";
import { readFileSync } from "node:fs";
import { move, pressOf, scopeOf, within, byRecent, openAt, rescopedAt, worthShowing } from "../../shell/services/switcher.mjs";

const win = (address, cls, ws) => ({ address, cls, ws });
const how = (scope, extra = {}) => ({ scope, classOf: t => t.cls, workspaceOf: t => t.ws, ...extra });
const desk = [win("a", "kitty", 1), win("b", "zen", 2), win("c", "kitty", 1), win("d", "kitty", 3), win("e", "code", 1)];
const addrs = list => list.map(t => t.address);

describe("keys", () => {
  test("every key the binds send has a scope and a direction", () => {
    expect(pressOf("next")).toEqual({ scope: "all", dir: 1 });
    expect(pressOf("prev")).toEqual({ scope: "all", dir: -1 });
    expect(pressOf("ws")).toEqual({ scope: "workspace", dir: 1 });
    expect(pressOf("ws-prev")).toEqual({ scope: "workspace", dir: -1 });
    expect(pressOf("app")).toEqual({ scope: "app", dir: 1 });
    expect(pressOf("app-prev")).toEqual({ scope: "app", dir: -1 });
    expect(pressOf("toString")).toBeNull();
    expect(pressOf("commit")).toBeNull();
  });

  test("the first press opens in its key's scope", () => {
    expect(move(false, "all", "ws")).toEqual({ kind: "open", scope: "workspace", dir: 1 });
    expect(move(false, "workspace", "next")).toEqual({ kind: "open", scope: "all", dir: 1 });
    expect(move(false, "all", "ws-prev")).toEqual({ kind: "open", scope: "workspace", dir: -1 });
  });

  test("the same key again steps; Shift steps back", () => {
    expect(move(true, "workspace", "ws")).toEqual({ kind: "step", scope: "workspace", dir: 1 });
    expect(move(true, "workspace", "ws-prev")).toEqual({ kind: "step", scope: "workspace", dir: -1 });
    expect(move(true, "all", "next")).toEqual({ kind: "step", scope: "all", dir: 1 });
    expect(move(true, "all", "prev")).toEqual({ kind: "step", scope: "all", dir: -1 });
  });

  test("` narrows a held Alt+Tab to this workspace and Tab widens it again", () => {
    expect(move(true, "all", "ws").kind).toBe("rescope");
    expect(move(true, "all", "ws").scope).toBe("workspace");
    expect(move(true, "workspace", "next").kind).toBe("rescope");
    expect(move(true, "workspace", "next").scope).toBe("all");
    expect(move(true, "app", "ws").scope).toBe("workspace");
    expect(move(true, "app", "prev").scope).toBe("all");
  });

  test("an unknown key does nothing", () => {
    expect(move(true, "all", "bogus")).toBeNull();
    expect(move(false, "all", "")).toBeNull();
  });

  test("scope follows the panel's two filters, this workspace first", () => {
    expect(scopeOf(false, false)).toBe("all");
    expect(scopeOf(true, false)).toBe("app");
    expect(scopeOf(false, true)).toBe("workspace");
    expect(scopeOf(true, true)).toBe("workspace");
  });
});

describe("which windows", () => {
  test("this workspace keeps only its windows, in order", () => {
    expect(addrs(within(desk, how("workspace", { workspaceId: 1 })))).toEqual(["a", "c", "e"]);
    expect(addrs(within(desk, how("workspace", { workspaceId: 3 })))).toEqual(["d"]);
  });

  test("never another workspace's window, even with none here or no workspace known", () => {
    expect(within(desk, how("workspace", { workspaceId: 9 }))).toEqual([]);
    expect(within(desk, how("workspace", { workspaceId: null }))).toEqual([]);
    expect(within(desk, how("workspace"))).toEqual([]);
  });

  test("this app keeps its class on every workspace; all keeps everything", () => {
    expect(addrs(within(desk, how("app", { appClass: "kitty" })))).toEqual(["a", "c", "d"]);
    expect(addrs(within(desk, how("app", { appClass: "" })))).toEqual(addrs(desk));
    expect(addrs(within(desk, how("all", { workspaceId: 1, appClass: "kitty" })))).toEqual(addrs(desk));
  });

  test("most recent first; windows never focused go last, in their order", () => {
    expect(addrs(byRecent(desk, ["e", "b", "a"], t => t.address))).toEqual(["e", "b", "a", "c", "d"]);
    expect(addrs(byRecent(desk, [], t => t.address))).toEqual(addrs(desk));
    const many = Array.from({ length: 40 }, (_, i) => win("w" + i, "kitty", 1));
    expect(addrs(byRecent(many, ["w39"], t => t.address))).toEqual(["w39", ...addrs(many).slice(0, 39)]);
  });

  test("grouped windows are windows like any other: each tab is its own card", () => {
    const tabs = [win("t1", "kitty", 2), win("t2", "kitty", 2), win("t3", "zen", 2)];
    expect(addrs(within(tabs, how("workspace", { workspaceId: 2 })))).toEqual(["t1", "t2", "t3"]);
  });
});

describe("where the choice lands", () => {
  test("opening picks the previous window, or the last going back", () => {
    expect(openAt(3, 1)).toBe(1);
    expect(openAt(3, -1)).toBe(2);
    expect(openAt(2, -1)).toBe(1);
  });

  test("one window or none: stay where you are, show nothing", () => {
    expect(openAt(1, 1)).toBe(0);
    expect(openAt(1, -1)).toBe(0);
    expect(openAt(0, 1)).toBe(0);
    expect(worthShowing(0)).toBe(false);
    expect(worthShowing(1)).toBe(false);
    expect(worthShowing(2)).toBe(true);
  });

  test("with the focused window not in the list (a scratchpad over it), the first one here is next", () => {
    expect(openAt(3, 1, -1)).toBe(0);
    expect(openAt(3, -1, -1)).toBe(2);
    expect(openAt(1, 1, -1)).toBe(0);
    expect(rescopedAt(["a", "c", "e"], "b", 1, "s")).toBe(0);
    expect(rescopedAt(["a", "c", "e"], "b", 1, "a")).toBe(1);
    expect(rescopedAt(["c", "a", "e"], "b", 1, "a")).toBe(2);
  });

  test("narrowing keeps the chosen window when it is here", () => {
    expect(rescopedAt(["a", "c", "e"], "c", 1)).toBe(1);
    expect(rescopedAt(["a", "c", "e"], "e", 1)).toBe(2);
    expect(rescopedAt(["a", "c", "e"], "a", 1)).toBe(0);
  });

  test("narrowing away from another workspace's window picks this one's previous", () => {
    expect(rescopedAt(["a", "c", "e"], "b", 1)).toBe(1);
    expect(rescopedAt(["a", "c", "e"], "b", -1)).toBe(2);
    expect(rescopedAt(["a"], "b", 1)).toBe(0);
    expect(rescopedAt([], "b", 1)).toBe(0);
    expect(rescopedAt(["a", "c"], "", 1)).toBe(1);
  });

  test("a scope change never leaves the choice on the window you are in when there is another", () => {
    expect(rescopedAt(["d", "a", "b", "c"], "d", 1, "d")).toBe(1);
    expect(rescopedAt(["d", "a", "b", "c"], "d", -1, "d")).toBe(3);
    expect(rescopedAt(["d"], "d", 1, "d")).toBe(0);
    expect(rescopedAt(["a", "c", "e"], "c", 1, "a")).toBe(1);
  });

  test("widening always keeps the chosen window", () => {
    const all = addrs(desk);
    for (const a of all) expect(all[rescopedAt(all, a, 1)]).toBe(a);
  });
});

describe("wiring", () => {
  const binds = readFileSync("hypr/kuwai/binds.lua", "utf8");
  const shortcuts = readFileSync("shell/modules/Shortcuts.qml", "utf8");
  const service = readFileSync("shell/services/Switcher.qml", "utf8");

  test("every switch key the binds send is a key the shell knows", () => {
    const sent = [...binds.matchAll(/sw\("([a-z-]+)"\)/g)].map(m => m[1]);
    expect(sent.length).toBeGreaterThan(5);
    for (const key of sent) {
      expect(pressOf(key)).not.toBeNull();
      expect(shortcuts).toContain(`name: "switch-${key}"`);
      expect(shortcuts).toContain(`Switcher.press("${key}")`);
    }
  });

  test("the service filters through this module, not a copy of it", () => {
    expect(service).toContain('import "switcher.mjs" as Logic');
    expect(service).toContain("Logic.within(");
    expect(service).not.toContain("function begin(");
  });
});
