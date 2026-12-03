import { describe, expect, test } from "bun:test";
import { endKind, title, sub, iconKeys, mark, sameApp, split } from "../../shell/services/procrows.mjs";
import { bytes, fromMiB } from "../../shell/services/sizes.mjs";

const mb = (n) => bytes(fromMiB(n));

const node = { pid: 4301, name: "node", exe: "node", mine: true, cpu: 0.2, memMB: 340, ports: [3000], term: "Kitty" };
const zen = { pid: 900, name: "zen-bin", exe: "zen-bin", app: "Zen", mine: true, group: 41, cpu: 12, memMB: 3100 };
const kitty = { pid: 77, name: "kitty", exe: "kitty", mine: true, inside: "nvim", tabs: 1, memMB: 120 };
const root = { pid: 2, name: "systemd-userwork", exe: "systemd-userwork", user: "root", mine: false, system: true, memMB: 6 };
const pipewire = { pid: 3, name: "syncthing", mine: true, system: true, memMB: 80 };
const session = { pid: 4, name: "Hyprland", mine: true, protected: true, system: true, memMB: 400 };

describe("ending a process", () => {
  test("yours: one press; a whole app or the system's own: a hold; not yours or the session's: not offered", () => {
    expect(endKind(node)).toBe("press");
    expect(endKind(zen)).toBe("hold");
    expect(endKind(pipewire)).toBe("hold");
    expect(endKind(root)).toBe("none");
    expect(endKind(session)).toBe("none");
    expect(endKind({ pid: 0, name: "?", mine: false })).toBe("none");
  });
});

describe("its words", () => {
  test("the app, the program in a terminal, else the process", () => {
    expect(title(zen)).toBe("Zen");
    expect(title(kitty)).toBe("nvim");
    expect(title(node)).toBe("node");
    expect(title({ pid: 0, name: "?", ports: [5432] })).toBe("Port 5432");
  });
  test("ports first, CPU only while it works, never a pid", () => {
    expect(sub(node)).toBe(":3000 · " + mb(340));
    expect(sub(zen)).toBe("41 processes · 12% CPU · " + mb(3100));
    expect(sub(kitty)).toBe("Kitty · " + mb(120));
    expect(sub(root)).toContain("root");
    expect(sub(node)).not.toContain("pid");
    expect(sub({ ...node, ports: [1, 2, 3, 4] })).toBe(":1 :2 :3 … · " + mb(340));
  });
});

describe("its icon", () => {
  test("looked up by the program, the app, the binary; never by a runtime's name", () => {
    expect(iconKeys(kitty)).toEqual(["nvim", "kitty"]);
    expect(iconKeys(zen)).toEqual(["Zen", "zen"]);
    expect(iconKeys(node)).toEqual([]);
  });
  test("a fuzzy hit is checked against the name", () => {
    expect(sameApp(["zen", "zenbrowser"], "Zen")).toBe(true);
    expect(sameApp(["nodejs"], "no")).toBe(false);
    expect(sameApp(["kitty"], "kitty")).toBe(true);
    expect(sameApp(["systemsettings"], "systemd-userwork")).toBe(false);
  });
  test("a mark that says what it is when there's no icon", () => {
    expect(mark(node)).toBe("globe-simple");
    expect(mark(root)).toBe("gear-six");
    expect(mark({ pid: 9, name: "tmux: server", mine: true })).toBe("terminal-window");
    expect(mark({ pid: 9, name: "make", mine: true })).toBe("cpu");
  });
});

test("yours first, then the system's", () => {
  const s = split([root, node, session, zen]);
  expect(s.yours.map((p) => p.pid)).toEqual([4301, 900]);
  expect(s.system.map((p) => p.pid)).toEqual([2, 4]);
});
