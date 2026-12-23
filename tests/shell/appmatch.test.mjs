import { expect, test } from "bun:test";
import * as M from "../../shell/services/appmatch.mjs";

const cider = { id: "cider", name: "Cider", startupClass: "Cider" };
const kitty = { id: "kitty", name: "kitty", startupClass: "kitty" };
const firefox = { id: "firefox", name: "Firefox", startupClass: "firefox" };
const discord = { id: "discord", name: "Discord", startupClass: "discord" };
const ciderTray = { id: "Cider_status_icon_1", title: "", tooltipTitle: "" };
const ciderPlayer = { desktopEntry: "Cider", identity: "Cider", canRaise: true };

test("Obsidian recalls the notes window without a tray, not OBS or a browser tab", () => {
  const obs = { cls: "com.obsproject.Studio" };
  const note = { cls: "md.obsidian.Obsidian" };
  expect(M.bringBack({ id: "obsidian.desktop" }, { windows: [obs, note] })).toEqual({ how: "focus", window: note });
  expect(M.bringBack({ id: "md.obsidian.Obsidian" }, { windows: [obs] }).how).toBe("launch");
});

test("Chromium's tray ids name the app before _status_icon_N", () => {
  expect(M.trayKeys(ciderTray)).toEqual(["cider"]);
  expect(M.trayKeys({ id: "discord-tray", title: "Discord" })).toEqual(["discord"]);
  expect(M.trayFor(cider, [{ id: "nm-applet", title: "Network" }, ciderTray])).toBe(ciderTray);
});

test("Cider hidden in the tray comes back through its tray icon, not a second launch", () => {
  expect(M.bringBack(cider, { tray: [ciderTray], players: [ciderPlayer], windows: [] })).toEqual({ how: "tray", item: ciderTray });
});

test("with no tray to ask, a hidden player comes back through MPRIS Raise", () => {
  expect(M.bringBack(cider, { tray: [], players: [ciderPlayer], windows: [] }).how).toBe("raise");
  expect(M.bringBack(cider, { tray: [], players: [Object.assign({}, ciderPlayer, { canRaise: false })], windows: [] }).how).toBe("launch");
});

test("a tray app with its window open is focused", () => {
  const win = { address: "55aa", cls: "Cider", initialClass: "Cider" };
  expect(M.bringBack(cider, { tray: [ciderTray], players: [], windows: [win] })).toEqual({ how: "focus", window: win });
});

test("ordinary apps launch as before, a browser playing video too", () => {
  expect(M.bringBack(kitty, { tray: [ciderTray], players: [ciderPlayer], windows: [{ address: "1", cls: "kitty" }] }).how).toBe("launch");
  expect(M.bringBack(firefox, { tray: [], players: [{ desktopEntry: "firefox", identity: "Mozilla Firefox", canRaise: true }],
                                windows: [{ address: "2", cls: "firefox" }] }).how).toBe("launch");
  expect(M.bringBack(discord, { tray: [], players: [], windows: [] }).how).toBe("launch");
});

test("matching is by whole names, so short or empty names never catch another app", () => {
  expect(M.entryKeys({ id: "sh.cider.Cider.desktop", name: "Cider" })).toEqual(["shciderCider".toLowerCase(), "cider"]);
  expect(M.trayFor({ id: "", name: "" }, [ciderTray])).toBe(null);
  expect(M.trayFor({ id: "c", name: "C" }, [{ id: "c_status_icon_1" }])).toBe(null);
  expect(M.windowFor(kitty, [{ address: "1", cls: "kitty-quick" }])).toBe(null);
});

test("secondary patterns follow the latest query and preserve punctuation and Unicode", () => {
  const fields = ["Utility a+b", "日本語"];
  for (const q of ["a+b", "日本", "a+b"]) {
    expect(M.scoreMatch(q, "Firefox", fields)).toMatchObject({ score: 240, pos: [], tier: "secondary" });
    expect(M.scoreMatch("aaab", "Firefox", fields)).toBeNull();
  }
  expect(M.scoreMatch("vsc", "Visual Studio Code", ["vsc"])).toMatchObject({ pos: [0, 7, 14], tier: "acronym" });
  expect(M.scoreText("tttttz", Array(16).fill("Test").join(" "))).toBeNull();
});

test("an app is found by the name its notifications carry, not only by its id", () => {
  const strip = { id: "org.example.StripPrinter", name: "Photo Booth", startupClass: "" };
  const all = [cider, kitty, strip];
  expect(M.entryNamed("Photo Booth", all)).toBe(strip);
  expect(M.entryNamed("Photo Booth Desktop", all)).toBe(strip);
  expect(M.entryNamed("CIDER", all)).toBe(cider);
  expect(M.entryNamed("Photo", all)).toBeNull();
  expect(M.entryNamed("", all)).toBeNull();
});
