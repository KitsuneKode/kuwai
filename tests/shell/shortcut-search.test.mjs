import { describe, expect, test } from "bun:test";
import { readFileSync } from "node:fs";
import { GROUP_ORDER, CHIPS, groupRank, rank, matchScore, chordQuery, synonymsOf, collapseWorkspaces, workspaceNumber, chipsOf, iconOf, glyphNames } from "../../shell/services/shortcutMeta.mjs";
import { groupsOf } from "../../shell/services/keychord.mjs";
import { entries as phosphor } from "../../shell/config/icons.mjs";
import { functions } from "../helpers/qml.mjs";

const b = (group, text, keys, extra) => Object.assign({ kind: "bind", group, text, keys: keys || "" }, extra || {});
const palette = [
  b("Windows", "Close window", "SUPER + Q", { altKeys: ["ALT + F4"] }),
  b("Windows|Focus", "Focus left", "SUPER + left"),
  b("Launch", "Terminal", "SUPER + T", { altKeys: ["SUPER + RETURN"] }),
  b("Launch", "Terminal here (focused terminal's folder)", "SUPER + SHIFT + RETURN"),
  b("Launch", "Claude here (kittymux tab in this folder)", "SUPER + ALT + RETURN"),
  b("Launch", "Files", "SUPER + E"),
  b("Launch", "Editor", "SUPER + C"),
  b("Launch", "Browser", "SUPER + SHIFT + B"),
  b("Launch", "Drop-down terminal", "SUPER + CTRL + T"),
  b("Shell", "Launcher", "SUPER + A"),
  b("Shell", "Clipboard", "SUPER + V"),
  b("Shell", "Themes", "SUPER + SHIFT + T"),
  b("Capture", "Screenshot a region and annotate", "SUPER + P"),
  b("Capture", "Screenshot every monitor", "Print"),
  b("Capture", "Screenshot this monitor in 3 seconds", "SHIFT + Print"),
  b("Capture", "Reaper: freeze-frame screenshot & snap", "SUPER + CTRL + K"),
  b("Apps", "Chrome", "SUPER + B"),
  b("Apps", "Zen", "SUPER + M"),
  b("Apps", "Zed", "SUPER + I"),
  b("Apps", "Ghostty", "SUPER + R"),
  b("Apps", "T3 Code", "SUPER + SHIFT + I"),
  b("Apps", "Obsidian", "SUPER + U"),
  b("Apps", "Discord", "SUPER + D"),
  b("Apps", "Cider", "SUPER + CTRL + O"),
  b("Apps", "Wi-Fi", "SUPER + F9"),
  b("Hardware|Audio", "Volume up", "XF86AudioRaiseVolume"),
  b("Hardware|Audio", "Mute", "XF86AudioMute"),
  b("Hardware|Brightness", "Brighter", "XF86MonBrightnessUp"),
  b("Dictation", "Dictate (again to stop)", "SUPER + CTRL + D"),
  b("Zoom", "Zoom out", "SUPER + ALT + minus"),
  b("Utilities", "Game launcher", "SUPER + SHIFT + G"),
  { kind: "feature", group: "Features", text: "Hold Super to peek at the shortcuts", name: "peek", on: true },
  { kind: "mode", group: "Modes", text: "Liquid glass: acrylic lens blur", name: "glass", on: false }
];
const texts = (q, chip) => rank(palette, q, chip).map(e => e.text);

describe("order", () => {
  test("everyday groups lead, features and modes close the list", () => {
    expect(GROUP_ORDER.slice(0, 6)).toEqual(["Launch", "Apps", "Shell", "Capture", "Windows", "Workspaces"]);
    expect(GROUP_ORDER.slice(-2)).toEqual(["Features", "Modes"]);
    expect(groupRank("Windows|Focus")).toBe(groupRank("Windows"));
    expect(groupRank("Nope")).toBe(50);
  });
  test("browsing follows the groups, then the palette's own order", () => {
    const groups = [...new Set(rank(palette, "").map(e => e.group.split("|")[0]))];
    expect(groups).toEqual(["Launch", "Apps", "Shell", "Capture", "Windows", "Dictation", "Hardware", "Zoom", "Utilities", "Features", "Modes"]);
    expect(texts("").slice(0, 2)).toEqual(["Terminal", "Terminal here (focused terminal's folder)"]);
  });
  test("Settings' groups keep the panel's order, everyday first", () => {
    expect(groupsOf(palette, "").map(g => g.group).slice(0, 5)).toEqual(["Launch", "Apps", "Shell", "Capture", "Windows"]);
  });
  test("a chip narrows to its group", () => {
    expect(rank(palette, "", "Apps").every(e => e.group === "Apps")).toBe(true);
    expect(texts("", "All").length).toBe(palette.length);
    expect(texts("screen", "Apps")).toEqual([]);
  });
});

describe("relevance", () => {
  test("exact title, then starts with, then a whole word", () => {
    expect(texts("terminal").slice(0, 3)).toEqual(["Terminal", "Terminal here (focused terminal's folder)", "Drop-down terminal"]);
    expect(matchScore(palette[2], "terminal")).toBeGreaterThan(matchScore(palette[3], "terminal"));
    expect(matchScore(palette[3], "terminal")).toBeGreaterThan(matchScore(palette[8], "terminal"));
  });
  test("an exact match is never buried behind group rank", () => {
    expect(texts("zoom out")[0]).toBe("Zoom out");
    expect(texts("game launcher")[0]).toBe("Game launcher");
    expect(groupsOf(palette, "zoom out")[0].group).toBe("Zoom");
  });
  test("a synonym ranks under a title word, over keys and groups", () => {
    const syn = matchScore(b("Apps", "Ghostty"), "terminal");
    expect(syn).toBeLessThan(matchScore(palette[8], "terminal"));
    expect(syn).toBeGreaterThan(matchScore(b("Other", "Anything", "SUPER + T"), "t"));
    expect(matchScore(b("Other", "Anything", "SUPER + T"), "t")).toBeGreaterThan(matchScore(b("Launch|Thing", "Nothing"), "launch"));
  });
  test("synonyms find the app by what it is", () => {
    expect(texts("kitty")).toContain("Terminal");
    expect(texts("browser")).toEqual(expect.arrayContaining(["Browser", "Chrome", "Zen"]));
    expect(texts("browser")[0]).toBe("Browser");
    expect(texts("snip")).toEqual(expect.arrayContaining(["Screenshot a region and annotate", "Reaper: freeze-frame screenshot & snap"]));
    expect(texts("annotate")).toContain("Reaper: freeze-frame screenshot & snap");
    expect(texts("code")).toEqual(expect.arrayContaining(["Zed", "Editor", "T3 Code"]));
    expect(texts("audio")).toEqual(expect.arrayContaining(["Volume up", "Mute"]));
    expect(texts("copy")).toContain("Clipboard");
    expect(texts("voice")).toContain("Dictate (again to stop)");
    expect(texts("mic")).toContain("Dictate (again to stop)");
    expect(synonymsOf("term")).toContain("kitty");
    expect(synonymsOf("zz")).toEqual([]);
  });
  test("Wi-Fi is found with or without its hyphen", () => {
    expect(texts("wifi")[0]).toBe("Wi-Fi");
    expect(texts("wi-fi")[0]).toBe("Wi-Fi");
  });
  test("every word must land somewhere", () => {
    const lt = texts("launch term");
    expect(lt).toEqual(expect.arrayContaining(["Terminal", "Terminal here (focused terminal's folder)", "Drop-down terminal"]));
    expect(lt).not.toContain("Files");
    expect(lt).not.toContain("Ghostty");
    expect(texts("zzzz")).toEqual([]);
  });
});

describe("keys", () => {
  test("a typed chord, however it's spelled", () => {
    expect(chordQuery("super+t")).toBe("super+t");
    expect(chordQuery("cmd+t")).toBe("super+t");
    expect(chordQuery("Alt+F4")).toBe("alt+f4");
    expect(chordQuery("prt")).toBe("print");
    expect(chordQuery("t")).toBe("");
    expect(chordQuery("move left")).toBe("");
  });
  test("the action holding it comes first", () => {
    expect(texts("super+t")[0]).toBe("Terminal");
    expect(texts("cmd+t")[0]).toBe("Terminal");
    expect(texts("alt+f4")).toEqual(["Close window"]);
    expect(texts("prt")[0]).toBe("Screenshot every monitor");
    expect(texts("super+t")).not.toContain("Hold Super to peek at the shortcuts");
  });
  test("partial chords list what holds every key", () => {
    expect(texts("super+shift").sort()).toEqual(["Browser", "Game launcher", "T3 Code", "Terminal here (focused terminal's folder)", "Themes"]);
  });
});

describe("workspaces", () => {
  const ws = [];
  for (let i = 1; i <= 10; i++) {
    ws.push(b("Workspaces", "Workspace " + i, "SUPER + " + (i % 10)));
    ws.push(b("Workspaces", "Move window to workspace " + i, "SUPER + SHIFT + " + (i % 10)));
    ws.push(b("Workspaces", "Send window to workspace " + i + " (stay)", "SUPER + ALT + " + (i % 10)));
  }
  const all = [...ws, b("Workspaces", "Next workspace", "SUPER + CTRL + right"), b("Workspaces|Scratchpad", "Scratchpad", "SUPER + S")];
  test("numbered ones are known by number, nothing else is", () => {
    expect(workspaceNumber(ws[0])).toBe(1);
    expect(workspaceNumber(ws[29])).toBe(10);
    expect(workspaceNumber(all[30])).toBe(0);
    expect(workspaceNumber(b("Launch", "Workspace 4"))).toBe(0);
  });
  test("browsing keeps 1–3 and folds the rest behind one row", () => {
    const rows = collapseWorkspaces(all, false);
    expect(rows.length).toBe(9 + 1 + 2);
    const more = rows[9];
    expect(more.kind).toBe("more");
    expect(more.text).toBe("Workspaces 4–10");
    expect(more.count).toBe(21);
    expect(rows.slice(10).map(e => e.text)).toEqual(["Next workspace", "Scratchpad"]);
  });
  test("opened, all ten show and the row folds them back", () => {
    const rows = collapseWorkspaces(all, true);
    expect(rows.length).toBe(30 + 1 + 2);
    expect(rows[30].text).toBe("Fewer workspaces");
  });
  test("searching or on the Workspaces chip, all ten show at once", () => {
    expect(rank(all, "workspace 7").map(e => e.text).slice(0, 3)).toEqual(["Workspace 7", "Move window to workspace 7", "Send window to workspace 7 (stay)"]);
    expect(rank(all, "", "Workspaces").filter(e => workspaceNumber(e) > 0).length).toBe(30);
  });
  test("nothing to fold, nothing added", () => {
    expect(collapseWorkspaces(palette, false)).toEqual(palette);
  });
});

describe("chips", () => {
  test("All first, then each chip's group that has entries, with counts", () => {
    const c = chipsOf(palette);
    expect(c[0]).toEqual({ id: "All", label: "All", count: palette.length });
    expect(c.map(x => x.id)).toEqual(["All", "Launch", "Apps", "Shell", "Capture", "Windows", "Dictation", "Features", "Modes"]);
    expect(c.find(x => x.id === "Windows").count).toBe(2);
    expect(CHIPS[0]).toBe("All");
  });
});

describe("icons", () => {
  const icon = (text, group, kind) => iconOf({ kind: kind || "bind", group: group || "Apps", text });
  test("apps get their own icon, with a glyph to fall back on", () => {
    expect(icon("Chrome").apps).toContain("google-chrome");
    expect(icon("Brave").apps).toContain("brave-browser");
    expect(icon("Zen").apps[0]).toBe("zen");
    expect(icon("Zed").apps).toContain("dev.zed.Zed");
    expect(icon("Terminal", "Launch").apps).toEqual(["kitty"]);
    expect(icon("Ghostty").apps).toContain("com.mitchellh.ghostty");
    expect(icon("Files", "Launch").apps).toContain("org.kde.dolphin");
    expect(icon("T3 Code").apps).toEqual(["t3code"]);
    expect(icon("Stop T3 Code minimizing").apps).toEqual(["t3code"]);
    expect(icon("Obsidian").apps).toContain("obsidian");
    expect(icon("Discord").apps).toContain("discord");
    expect(icon("Cider").apps).toContain("cider");
    expect(icon("Spotify").apps).toContain("spotify");
    expect(icon("Reaper: screenshot & annotate", "Capture").apps).toContain("reaper");
    expect(icon("Game launcher", "Utilities").apps).toEqual(["steam"]);
    expect(icon("Firefox").apps).toEqual(["firefox"]);
    for (const t of ["Chrome", "Terminal", "Files", "Zed"]) expect(icon(t).glyph).not.toBe("");
  });
  test("agents get their brand mark", () => {
    expect(icon("Claude here (kittymux tab in this folder)", "Launch").brand).toBe("claude");
    expect(icon("Codex here (kittymux tab in this folder)", "Launch").brand).toBe("codex");
    expect(icon("Antigravity").brand).toBe("antigravity");
    expect(icon("kittymux panel").brand).toBe("kittymux");
  });
  test("everything else gets a glyph for what it does, or its group's", () => {
    expect(icon("Clipboard", "Shell").glyph).toBe("clipboard-text");
    expect(icon("Close window", "Windows").glyph).toBe("x");
    expect(icon("Focus left", "Windows|Focus").glyph).toBe("crosshair");
    expect(icon("Previous (tab / window / column)", "Windows").glyph).toBe("app-window");
    expect(icon("Brighter", "Hardware|Brightness").glyph).toBe("sun");
    expect(icon("Anything", "Nowhere").glyph).toBe("keyboard");
    expect(icon("Hold Super to peek", "Features", "feature").glyph).toBe("toggle-right");
    expect(icon("Liquid glass", "Modes", "mode").glyph).toBe("sliders-horizontal");
    expect(iconOf({ kind: "more", group: "Workspaces", text: "Workspaces 4–10" }).glyph).toBe("dots-three");
  });
  test("every glyph it can give is in the Phosphor font", () => {
    for (const g of glyphNames()) expect(phosphor[g], g).toBeDefined();
    for (const e of palette) expect(phosphor[iconOf(e).glyph], e.text).toBeDefined();
  });
});

describe("the panels use it", () => {
  const src = f => readFileSync(new URL("../../shell/" + f, import.meta.url), "utf8");
  const keys = src("modules/island/KeysPanel.qml");
  const page = src("modules/island/ShortcutsPage.qml");
  test("the palette ranks, folds and filters with shortcutMeta", () => {
    expect(keys).toContain("SM.rank(items, query, chip)");
    expect(keys).toContain("SM.collapseWorkspaces(ranked, wsOpen)");
    expect(keys).toContain("SM.chipsOf(items)");
    expect(keys).toContain("Qt.Key_Backtab");
    expect(keys).not.toMatch(/readonly property var groupOrder/);
  });
  test("both lists lead each row with its mark", () => {
    const mark = src("modules/island/ShortcutMark.qml");
    expect(mark).toContain("SM.iconOf(entry || {})");
    expect(mark).toContain("Kittymux.brand(meta.brand)");
    expect(mark).toContain("NotifAdapters.iconForApp(a)");
    for (const s of [keys, page]) {
      expect(s).toContain("ShortcutMark {");
    }
    expect(page).toContain("ShortcutRow {");
  });
  test("Edit (or Ctrl+E) opens Settings → Shortcuts on that shortcut", () => {
    expect(keys).toContain("ctrl && k === Qt.Key_E");
    expect(keys).toContain("Island.openShortcuts(e.text)");
    expect(src("modules/island/SettingsPanel.qml")).toContain("ShortcutsPage { query: Island.shortcutsQuery }");
    const calls = [];
    const s = functions("shell/services/Island.qml", ["openShortcuts"], {
      shortcutsQuery: "", settingsPage: "", panel: "keys", screen: "DP-1",
      openOn: (...a) => calls.push(["openOn", ...a]), open: (...a) => calls.push(["open", ...a])
    });
    s.openShortcuts("Terminal");
    expect(s.shortcutsQuery).toBe("Terminal");
    expect(s.settingsPage).toBe("shortcuts");
    expect(calls).toEqual([["openOn", "settings", "DP-1", "key"]]);
  });
  test("chord search never mixes modifiers/keys across separate alternatives (plus or space)", () => {
    const closeWin = palette[0];
    expect(matchScore(closeWin, "super+q")).toBeGreaterThan(800);
    expect(matchScore(closeWin, "alt+f4")).toBeGreaterThan(800);
    expect(matchScore(closeWin, "super+f4")).toBe(0);
    expect(matchScore(closeWin, "super f4")).toBe(0);
    expect(matchScore(closeWin, "alt+q")).toBe(0);
    expect(matchScore(closeWin, "alt q")).toBe(0);
    expect(matchScore(closeWin, "super+alt")).toBe(0);
    expect(texts("super+f4")).not.toContain("Close window");
    expect(texts("super f4")).not.toContain("Close window");
  });
  test("fixed held bindings are not editable in KeysPanel and layout defers after model change", () => {
    expect(keys).toContain("fixed: !!e.fixed");
    expect(keys).toContain("!e.fixed");
    expect(keys).toContain("list.forceLayout()");
  });
  test("radii come from Theme", () => {
    for (const s of [keys, page]) expect(s).not.toMatch(/\bradius:\s*(?:[5-9]|\d{2,})\b/);
  });
});

test("everyday words find window and island actions even after rebinding", () => {
  const entries = [
    b("Shell", "Focus the island prompt, notifications or status", "SUPER + B", { aid: "SUPER+CTRL+RETURN" }),
    b("Columns", "Fit all columns on this workspace", "SUPER + ALT + A", { aid: "SUPER+ALT+A" }),
    b("Columns", "Tile two side by side", "SUPER + ALT + F", { aid: "SUPER+ALT+F" }),
    b("Windows", "Maximise (bar and gaps stay)", "SUPER + SHIFT + F", { aid: "SUPER+SHIFT+F" }),
  ];
  for (const [query, index] of [["headphones", 0], ["audio prompt", 0], ["fit windows", 1], ["split screen", 2], ["maximize window", 3]])
    expect(rank(entries, query)[0]?.aid).toBe(entries[index].aid);
  expect(rank(entries, "super+ctrl+enter")).toEqual([]);
  expect(rank(entries, "super+b")[0]?.aid).toBe(entries[0].aid);
});
