import { describe, expect, test } from "bun:test";
import { readFileSync } from "node:fs";
import { MODES, PICKER, PICKER_TABS, POWER, VERBS, modeOf, bodyOf, procWords, searchesFiles, commitOf, verbOf, hints, powerHits, pickerTabOf, switchPicker, stepPicker, isNerdGlyph, tabOfPick } from "../../shell/modules/island/launcherModes.mjs";
import { bump, weekly, weekOf, clean, KEEP_WEEKS } from "../../shell/services/panelCounts.mjs";
import { surface } from "../helpers/surfaces.mjs";

const read = (/** @type {string} */ f) => readFileSync(new URL("../../" + f, import.meta.url), "utf8");

describe("modeOf", () => {
  test("first characters choose the mode", () => {
    expect(modeOf("= 2 + 2")).toBe("calc");
    expect(modeOf("  =")).toBe("calc");
    expect(modeOf("+ firefox")).toBe("pkg");
    expect(modeOf("! zen")).toBe("proc");
    expect(modeOf(">set")).toBe("modes");
    expect(modeOf(":smile")).toBe("emoji");
    expect(modeOf(";arrow")).toBe("glyph");
    expect(modeOf("firefox")).toBe("search");
    expect(modeOf("")).toBe("search");
  });
  test("process words, as vicinae had them", () => {
    for (const q of ["kill zen", "pkill node", "force quit zen", "kill port 3000", "port 3000", "free port 3000", "killall node"]) expect(modeOf(q)).toBe("proc");
    expect(modeOf("port forwarding")).toBe("search");
    expect(procWords("kill port 3000")).toBe("3000");
    expect(procWords("port :5173")).toBe(":5173");
    expect(procWords("killer")).toBe(null);
  });
  test("the body after the prefix", () => {
    expect(bodyOf("= 1+1")).toBe("1+1");
    expect(bodyOf("+  ripgrep")).toBe("ripgrep");
    expect(bodyOf("! node")).toBe("node");
    expect(bodyOf("kill zen")).toBe("zen");
    expect(bodyOf(":fox")).toBe("fox");
    expect(bodyOf("plain")).toBe("plain");
  });
  test("files are searched for plain queries only", () => {
    expect(searchesFiles("notes")).toBe(true);
    expect(searchesFiles("no")).toBe(false);
    expect(searchesFiles("+ firefox")).toBe(false);
    expect(searchesFiles("kill zen")).toBe(false);
    expect(searchesFiles("= 2+2")).toBe(false);
  });
});

describe("the table", () => {
  test("the picker names real modes with their prefixes", () => {
    for (const id of PICKER) {
      expect(MODES[id].title.length).toBeGreaterThan(0);
      expect(modeOf(MODES[id].prefix + "x")).toBe(id);
    }
  });
  test("verbs", () => {
    expect(VERBS.calc).toBe("Copy");
    expect(verbOf({ kind: "pkg", pkg: { installed: true } })).toBe("Remove");
    expect(verbOf({ kind: "pkg", pkg: { installed: false } })).toBe("Install");
    expect(verbOf({ kind: "pkg", pkg: { aur: true } })).toBe("Review");
    expect(verbOf({ kind: "proc" })).toBe("End");
    expect(verbOf(null)).toBe("");
  });
});

describe("commit policy", () => {
  test("install is a tap, remove is a hold", () => {
    expect(commitOf({ kind: "pkg", pkg: { installed: false } })).toBe("tap");
    expect(commitOf({ kind: "pkg", pkg: { installed: false, aur: true } })).toBe("tap");
    expect(commitOf({ kind: "pkg", pkg: { installed: true, flatpak: true } })).toBe("hold");
  });
  test("processes follow how they end", () => {
    expect(commitOf({ kind: "proc", end: "hold" })).toBe("hold");
    expect(commitOf({ kind: "proc", end: "tap" })).toBe("tap");
    expect(commitOf({ kind: "proc", end: "none" })).toBe("none");
  });
  test("everything else taps; headers do nothing", () => {
    expect(commitOf({ kind: "calc" })).toBe("tap");
    expect(commitOf({ kind: "header" })).toBe("none");
    expect(commitOf(undefined)).toBe("none");
  });
});

describe("footer hints", () => {
  const keys = (/** @type {string[][]} */ h) => h.map(x => x.join(" "));
  test("search", () => expect(keys(hints({ query: "fi", row: { kind: "app" } }))).toEqual(["↑↓ Choose", "↵ Open", "esc Clear"]));
  test("empty closes", () => expect(hints({ query: "" }).at(-1)).toEqual(["esc", "Close"]));
  test("a file row", () => expect(keys(hints({ query: "notes", row: { kind: "file" } }))[1]).toBe("Ctrl+↵ Folder"));
  test("the dock", () => expect(hints({ query: "", onDock: true })[0]).toEqual(["←→", "App"]));
  test("packages: tap to install, hold to remove", () => {
    expect(hints({ query: "+ rg", row: { kind: "pkg", pkg: { installed: false } } })[0]).toEqual(["↵", "Install"]);
    expect(hints({ query: "+ rg", row: { kind: "pkg", pkg: { installed: true } } })[0]).toEqual(["Hold ↵", "Remove"]);
  });
  test("processes", () => {
    expect(hints({ query: "! z", row: { kind: "proc", end: "hold" } })[0]).toEqual(["Hold ↵", "End"]);
    expect(hints({ query: "! z", row: { kind: "proc", end: "tap" }, textScale: 2 }).length).toBe(2);
  });
  test("the calculator offers pin and, with a tape, recall", () => {
    expect(keys(hints({ query: "= 2+2", row: { kind: "calc" } }))).toEqual(["↵ Copy", "Ctrl+↵ Pin", "esc Clear"]);
    expect(keys(hints({ query: "= 2+2", row: { kind: "calc" }, tape: true }))).toContain("↑ Recall");
  });
  test("tips", () => expect(hints({ query: "=", tips: true })[0]).toEqual(["Tab", "Try one"]));
});

describe("panel counts", () => {
  const dec8 = Date.UTC(2026, 11, 8, 12);
  test("ISO weeks", () => {
    expect(weekOf(Date.UTC(2026, 0, 1, 12))).toBe("2026-W01");
    expect(weekOf(Date.UTC(2027, 0, 1, 12))).toBe("2026-W53");
    expect(weekOf(dec8)).toBe("2026-W50");
  });
  test("bump counts per week", () => {
    let c = bump({}, "launcher", dec8);
    c = bump(c, "launcher", dec8);
    c = bump(c, "calendar", dec8);
    expect(weekly(c, dec8)).toEqual({ launcher: 2, calendar: 1 });
    expect(weekly(c, dec8 + 7 * 86400000)).toEqual({});
  });
  test("old weeks are pruned", () => {
    let c = {};
    for (let i = 0; i < KEEP_WEEKS + 4; i++) c = bump(c, "launcher", dec8 - i * 7 * 86400000);
    expect(Object.keys(c).length).toBe(KEEP_WEEKS);
    expect(Object.keys(c).sort().at(-1)).toBe("2026-W50");
  });
  test("garbage in is dropped", () => {
    expect(clean(null)).toEqual({});
    expect(clean({ "nope": { a: 1 }, "2026-W01": { a: -1, b: 2, c: "x" } })).toEqual({ "2026-W01": { b: 2 } });
    expect(bump({}, "", dec8)).toEqual({});
  });
});

describe("the launcher uses the table", () => {
  const src = surface("shell/modules/island/LauncherPanel.qml");
  test("modes come from launcherModes.mjs", () => {
    expect(src).toContain('import "launcherModes.mjs" as Modes');
    expect(src).toContain("modeOf(query)");
    expect(src).toContain("hints(");
  });
  test("installing asks once; removing is held", () => {
    expect(src).not.toContain("armedPkg");
    expect(src).toContain("hint.removes");
    expect(src).toContain('"Hold to remove"');
  });
  test("the tape is loaded only in = mode", () => {
    expect(src).toMatch(/active: launcher\.calcMode && Island\.calcTape\.length > 0/);
    expect(read("shell/modules/island/launcher/CalcTape.qml")).toContain("tabular: true");
  });
  test("a pinned result is a left capsule named calc", () => {
    const split = surface("shell/modules/island/IslandSplit.qml");
    expect(split).toContain('name: "calc"');
    expect(split).toMatch(/sideOf: \(\{[^}]*calc: -1/);
  });
  test("panel opens are counted locally", () => {
    const island = read("shell/services/Island.qml");
    expect(island).toContain('"/kuwai/panels.json"');
    expect(island).toContain("PanelCounts.bump");
  });
  test("Hold means only the gesture in Packages", () => {
    const pv = read("shell/modules/island/PackagesView.qml");
    expect(pv).not.toMatch(/"Hold /);
    expect(pv).toContain('"Keep at "');
  });
});

describe("Shiori rows in the launcher", () => {
  test("a file opens; a meeting or dictation shows in Files", () => {
    expect(verbOf({ kind: "kura", onDisk: true })).toBe("Open");
    expect(verbOf({ kind: "kura", onDisk: false })).toBe("Show");
  });
  test("the footer says what Ctrl and Alt do for each", () => {
    expect(hints({ query: "rep", row: { kind: "kura", onDisk: true } }).map(h => h[1])).toEqual(["Open", "Folder", "Copy path", "Clear"]);
    expect(hints({ query: "rep", row: { kind: "kura", onDisk: true }, textScale: 2 }).length).toBe(3);
    expect(hints({ query: "rep", row: { kind: "kura", onDisk: false } }).map(h => h[1])).toEqual(["Show in Files", "Copy text", "Clear"]);
  });
  test("f and / stay plain search, so every other mode is untouched", () => {
    expect(modeOf("f report")).toBe("search");
    expect(modeOf("/report")).toBe("search");
  });
});

describe("one picker for emoji, symbols and glyphs", () => {
  test("three tabs, : for emoji and symbols, ; for glyphs", () => {
    expect(PICKER_TABS.map(t => t.label)).toEqual(["Emoji", "Symbols", "Glyphs"]);
    expect(pickerTabOf(":smile")).toBe("emoji");
    expect(pickerTabOf(":arrow", "symbols")).toBe("symbols");
    expect(pickerTabOf(";arrow")).toBe("glyphs");
    expect(pickerTabOf(";arrow", "symbols")).toBe("glyphs");
    expect(pickerTabOf("firefox", "symbols")).toBe("");
  });
  test("switching keeps what you typed", () => {
    expect(switchPicker(":heart", "glyphs")).toBe(";heart");
    expect(switchPicker(";heart", "symbols")).toBe(":heart");
    expect(switchPicker(";heart", "emoji")).toBe(":heart");
    expect(switchPicker(":", "glyphs")).toBe(";");
    expect(modeOf(switchPicker(":a b", "glyphs"))).toBe("glyph");
  });
  test("Tab walks the tabs and wraps", () => {
    expect(stepPicker("emoji", 1)).toBe("symbols");
    expect(stepPicker("glyphs", 1)).toBe("emoji");
    expect(stepPicker("emoji", -1)).toBe("glyphs");
  });
  test("recent picks go back to their own tab", () => {
    expect(isNerdGlyph("\u{f0785}")).toBe(true);
    expect(isNerdGlyph("\ue0b0")).toBe(true);
    expect(isNerdGlyph("😀")).toBe(false);
    expect(tabOfPick({ ch: "\u{f0785}" })).toBe("glyphs");
    expect(tabOfPick({ ch: "→", symbol: true })).toBe("symbols");
    expect(tabOfPick({ ch: "😀", symbol: false })).toBe("emoji");
  });
  test("the footer says Tab changes tab", () => {
    expect(hints({ query: ":smi", row: { kind: "emoji" } }).map(h => h.join(" "))).toEqual(["↑↓ Choose", "↵ Type", "Tab Next tab", "esc Clear"]);
    expect(hints({ query: ";x", row: { kind: "glyph" }, textScale: 2 }).length).toBe(3);
  });
});

describe("power modes are one word away", () => {
  test("each word surfaces its mode", () => {
    expect(powerHits("kill")).toEqual(["proc", "port"]);
    expect(powerHits("port")).toEqual(["port"]);
    expect(powerHits("calc")).toEqual(["calc"]);
    expect(powerHits("emoji")).toEqual(["emoji"]);
    expect(powerHits("glyph")).toEqual(["glyph"]);
    expect(powerHits("shazam")).toEqual(["shazam", "shazam-history"]);
    expect(powerHits("shazam hist")).toEqual(["shazam-history"]);
    expect(powerHits("shiori")).toEqual(["files"]);
  });
  test("short or unrelated words surface nothing, and files stay the Files app's", () => {
    expect(powerHits("ki")).toEqual([]);
    expect(powerHits("firefox")).toEqual([]);
    expect(powerHits("files")).toEqual([]);
    expect(powerHits("")).toEqual([]);
  });
  test("every power mode is a launcher action that enters its mode", () => {
    const src = surface("shell/modules/island/LauncherPanel.qml");
    for (const p of POWER) expect(src).toContain('power: "' + p.id + '"');
    expect(src).toContain('run: () => launcher.enterMode("= ")');
    expect(src).toContain('run: () => launcher.enterMode(":")');
    expect(src).toContain('run: () => launcher.enterMode(";")');
    expect(src).toContain("Modes.powerHits(q)");
    expect(src).toContain("r.lead > 0 || r.rank - (r.lead || 0) >= bestRank * 0.35");
  });
  test("Shazam is an action with its mark, and toggles the island's listen", () => {
    const src = surface("shell/modules/island/LauncherPanel.qml");
    expect(src).toContain('name: "Shazam", power: "shazam", brand: "shazam", sub: "Identify song playing"');
    expect(src).toContain("run: () => Activities.shazamToggle()");
    expect(src).toContain('name: "Shazam history"');
    expect(src).toContain("Activities.shazamOpen(Island.screen)");
    expect(src).toMatch(/ShazamMark \{\s*visible: row\.modelData\.brand === "shazam"/);
    expect(read("shell/components/ShazamMark.qml")).toContain("Accessible.ignored: true");
  });
  test("the picker's tabs sit over the list and keep the launcher's height", () => {
    const src = surface("shell/modules/island/LauncherPanel.qml");
    expect(src).toContain("options: Modes.PICKER_TABS.map(t => ({ id: t.id, label: t.label }))");
    expect(src).toContain("height: launcher.maxRows * launcher.rowH - launcher.tabsH");
    expect(src).toContain("Modes.stepPicker(launcher.pickTab, 1)");
  });
});
