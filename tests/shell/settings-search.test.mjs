import { describe, expect, test } from "bun:test";
import { readFileSync } from "node:fs";
import { foundRow, visibleTarget } from "../../shell/modules/island/settingsTarget.mjs";
import * as Places from "../../shell/services/settingsPlaces.mjs";

const lib = readFileSync(new URL("../../shell/services/settingsSearch.js", import.meta.url), "utf8").replace(/^\.pragma library\s*$/m, "");
const { search } = new Function(lib + "\nreturn { search };")();
const schema = JSON.parse(readFileSync(new URL("../../shell/config/settings-schema.json", import.meta.url), "utf8"));
const contractLib = readFileSync(new URL("../../shell/config/settingsSchema.js",import.meta.url), "utf8").replace(/^\.pragma library\s*$/m, "");
const { rows: schemaRows } = new Function(contractLib + "\nreturn {rows};")();
const panel = readFileSync(new URL("../../shell/modules/island/SettingsPanel.qml", import.meta.url), "utf8");
const indexSrc = readFileSync(new URL("../../shell/services/SettingsIndex.qml", import.meta.url), "utf8");

const pages = Function("return " + /readonly property var pages:\s*\((\{[^}]*\})\)/.exec(indexSrc)[1])();
const sections = [...indexSrc.matchAll(/\{ id: "(\w+)", keys: "([^"]*)", label: "([^"]+)"/g)].map(m => ({ id: m[1], keys: m[2], label: m[3] }));
const rows = schemaRows(schema);
const first = q => search(sections, rows, q)[0];

test("a direct opening selects its destination before the first page is built", () => {
  expect(panel).toContain("property bool pageReady: false");
  expect(panel).toMatch(/id: page\s+active: settings\.pageReady/);
  expect(panel).toMatch(/goTo\(initialPage \|\| Island\.settingsPage\);\s+pageReady = true/);
});

describe("the index", () => {
  test("every page in the panel is mapped", () => {
    const ids = [...panel.matchAll(/\bid:\s*(\w+Page)\b/g)].map(m => m[1]).filter(id => !["kbPage", "inPage"].includes(id));
    for (const id of ids) expect(pages[id]).toBeTruthy();
  });
  test("indexes most of the panel's rows", () => expect(rows.length).toBeGreaterThan(55));
  test("an option's label isn't taken for the row's", () => expect(rows.some(r => r.label === "Waybar")).toBe(false));
  test("a row knows its group", () => expect(rows.find(r => r.label === "Hover delay").group).toBe("On hover"));
  test("a row outside the first group knows its own", () => expect(rows.find(r => r.label === "Backups").group).toBe("Backups"));
  test("a row knows its page", () => expect(rows.find(r => r.label === "Hover delay").page).toBe("island"));
});

describe("searching", () => {
  test("a row by its name", () => expect(first("hover delay").row.label).toBe("Hover delay"));
  test("a row by a word of its detail", () => expect(search(sections, rows, "waybar").some(r => r.row && r.row.label === "Top bar")).toBe(true));
  test("a row by one of its choices", () => expect(search(sections, rows, "notch").some(r => r.row && r.row.label === "Shape")).toBe(true));
  test("a page by its name comes first", () => {
    const r = first("keyboard");
    expect(r.section.id).toBe("keyboard");
    expect(r.row).toBe(null);
  });
  test("no setting shows its raw key, and every page has rows", () => {
    for (const r of rows) expect(r.label, r.key || r.label).toMatch(/^[A-Z0-9“]/);
    for (const p of sections.filter(s => !["shortcuts"].includes(s.id))) expect(rows.some(r => r.page === p.id), p.id).toBe(true);
    for (const r of rows) expect(sections.some(p => p.id === r.page), r.label + " is on " + r.page).toBe(true);
  });
  test("a page by its keywords", () => expect(search(sections, rows, "hypridle").some(r => r.section.id === "power")).toBe(true));
  test("every word must match", () => expect(search(sections, rows, "hover zzzz")).toEqual([]));
  test("one letter isn't a search", () => expect(search(sections, rows, "a")).toEqual([]));
  test("case doesn't matter", () => expect(first("HOVER DELAY").row.label).toBe("Hover delay"));
  test("lock screen: its face first, and when it locks is there too", () => {
    expect(first("lock screen").section.id).toBe("lock");
    expect(search(sections, rows, "lock screen", 14).some(r => r.section.id === "power")).toBe(true);
  });
  test("one word never lists a whole page", () => expect(search(sections, rows, "hover").every(r => !r.row || /hover/i.test(r.row.label + r.row.detail + r.row.group))).toBe(true));
  test("capped", () => expect(search(sections, rows, "the", 5).length).toBeLessThanOrEqual(5));
  test("the desktop suite is found on About", () => {
    for (const q of ["suite", "apps", "luciole", "install", "file manager"])
      expect(search(sections, rows, q).some(r => r.section.id === "about" && r.row === null)).toBe(true);
  });
});

const ASKED = [
  ["make text bigger", "Text size"], ["dark mode", "Appearance"], ["turn off animations", "Reduce motion"], ["stop my laptop from sleeping", "Sleep"],
  ["how do i change the lock screen clock size", "Clock size"], ["blur the lock screen", "Wallpaper on the lock screen"], ["hide messages on lock screen", "Message privacy"],
  ["screen turns off too quickly", "Screen off"], ["lock automatically", "Lock"], ["keep awake", "Caffeine turns on"], ["reverse scrolling", "Natural scrolling"],
  ["mouse is too slow", "Mouse speed"], ["cursor jumps while typing", "Palm rejection"], ["three finger swipe", "Three fingers sideways"], ["stop middle click pasting", "Middle-click paste"], ["120 hz", "Refresh rate"], ["everything is too small", "Scale"], ["12 hour clock", "24-hour time"],
  ["wrong city for the weather", "Weather for"], ["change my password", "Login password"], ["use duckduckgo", "Web search"], ["hide the island", "Style at rest"],
  ["show battery in the bar", "Signal and battery at rest"], ["remind me to take a break", "Break reminders"], ["wich gpu draws the scren", "Drawn by"],
  ["fingerprnt", "Fingerprint"], ["transparancy", "Reduce transparency"], ["add a language", "Layouts"], ["volume limit for my headphones", "Volume limit"],
  ["copy my settings to another computer", "Export settings"], ["what have i changed", "Changed settings"], ["check for updates", "Check every"], ["font for code", "Mono font"],
  ["how many workspaces", "Workspaces shown"], ["clear old notifications", "Keep seen notifications"], ["save battery", "Power mode"], ["koi pond", "Koi pond frame rate"]
];
describe("in your own words", () => {
  for (const [q, label] of ASKED) test(q, () => expect(first(q)?.row?.label ?? "page " + first(q)?.section.label).toBe(label));
  test("nonsense finds nothing", () => { for (const q of ["xyzzy", "qwrtp zzz", "the my"]) expect(search(sections, rows, q)).toEqual([]); });
  test("a search is quick", () => {
    const t = performance.now();
    for (const [q] of ASKED) search(sections, rows, q, 14);
    expect((performance.now() - t) / ASKED.length).toBeLessThan(12);
  });
});

describe("the found row is the setting, not a label that matches", () => {
  const row = (key, label, group) => ({ row: { key, label }, group });
  test("a hidden setting points to its first visible prerequisite or nowhere", () => {
    const rows = [row("detail", "Detail", ""), row("enabled", "Enabled", "")];
    const schema = [{ key: "detail", requires: ["enabled"] }];
    const match = () => visibleTarget(rows, "Detail", "detail", "", schema);
    rows[0].row.visible = false;
    rows[1].row.visible = true;
    expect(match()).toBe(rows[1].row);
    rows[1].row.visible = false;
    expect(match()).toBeNull();
    rows[0].row.visible = true;
    expect(match()).toBe(rows[0].row);
  });
  test("a result carries its setting's key", () => expect(first("hover delay").row.key).toBe("hoverDelay"));
  test("a row whose label differs from the index is found by its key", () => {
    const rows = [row("other", "Hover delay", "On hover"), row("hoverDelay", "Delay before it opens", "On hover")];
    expect(foundRow(rows, "Hover delay", "hoverDelay", "On hover").key).toBe("hoverDelay");
  });
  test("of two rows with one key, the one in the group", () => {
    const rows = [row("idleLockAc", "Lock", "On power"), row("idleLockAc", "Lock", "On battery")];
    expect(foundRow(rows, "Lock", "idleLockAc", "On battery")).toBe(rows[1].row);
    expect(foundRow(rows, "Lock", "idleLockAc", "Elsewhere")).toBe(rows[0].row);
  });
  test("a row without a key is found by its label", () => {
    expect(foundRow([row("", "Top bar", "")], "Top bar", "", "").label).toBe("Top bar");
    expect(foundRow([row("", "Top bar", "")], "", "", "")).toBe(null);
  });
});

test("hardware rows follow the same devices in search as in Settings", () => {
  const scope = { hasTrackpad: false, hasBattery: false, hasModes: false, hasNvidia: false, hasBothGpus: false, hasChargeLimit: false, hasVpns: false, hasPrinters: false };
  const here = new Function("scope", "with (scope) { " + /function isHere\(r\) \{[\s\S]*?\n    \}/.exec(indexSrc)[0] + " return isHere; }")(scope);
  const matches = q => search(sections.concat(Places.sections), rows.concat(Places.rows).filter(r => here(r)), q, 40).filter(r => r.row).map(r => r.row.label);
  const devices = { "tap to click": "Tap to click", "drawn by": "Drawn by", "on battery": "On battery", "switch by itself": "Switch by itself", "vpn": "VPN", "printers": "Printers", "charge limit": "Stop charging at 80%" };
  for (const [q, label] of Object.entries(devices)) expect(matches(q)).not.toContain(label);
  for (const name of Object.keys(scope)) scope[name] = true;
  for (const [q, label] of Object.entries(devices)) expect(matches(q)).toContain(label);
});
test("typing asks the same list again instead of making a new one", () => {
  const find = /function find\(q, limit\) \{([\s\S]*?)\n    \}/.exec(indexSrc)[1];
  expect(find).toContain("Find.search(searched, everything, q, limit)");
  for (const name of ["offered", "everything", "searched"]) expect(indexSrc).toMatch(new RegExp("readonly property var " + name + ":"));
  let read = 0;
  const watched = rows.map(r => new Proxy(r, { get(target, key) { if (key === "words") read++; return target[key]; } }));
  for (const q of ["d", "da", "dar", "dark"]) search(sections, watched, q);
  expect(read).toBeLessThanOrEqual(rows.length);
});

describe("in ordinary words", () => {
  const all = sections.concat(Places.sections), offered = rows.concat(Places.rows);
  const top = q => { const r = search(all, offered, q)[0]; return r ? (r.row ? r.row.label : r.section.label) : ""; };
  const expected = {
    "wifi": "Wi-Fi", "wi-fi password": "Wi-Fi", "internet": "Wi-Fi", "pair headphones": "Bluetooth", "vpn": "VPN", "printer": "Printers",
    "blue light": "Night Shift", "night shift": "Night Shift", "mute": "Volume and outputs", "mic volume": "Microphone", "hdr": "Display mode and HDR",
    "focus mode": "Do Not Disturb", "mute notifications": "Do Not Disturb", "charge limit": "Stop charging at 80%", "battery health": "Stop charging at 80%",
    "change background": "Wallpaper", "accent color": "Theme and accent color", "uninstall apps": "Install and remove apps", "disk space": "Free up space",
    "say a command": "What you can say", "clear clipboard": "Clipboard history", "high contrast": "Increase contrast", "screen timeout": "Screen off",
    "automatic updates": "Check every", "username": "Full name", "log in automatically": "Automatic login", "keep screen on": "Caffeine turns on",
    "location": "Weather for", "chatgpt": "Agents & Assistant", "voice typing": "Dictation & Meetings", "text too small": "Text size", "dark mode": "Appearance",
    "network": "Wi-Fi", "ethernet": "Wi-Fi", "taskbar": "Top bar", "menu bar": "Top bar", "virtual desktops": "Workspaces shown", "bass": "EQ",
    "too loud": "Volume limit", "game mode": "Gaming background services", "screen time": "Break reminders", "wake up": "Wake from sleep",
    "trash": "Free up space", "clean up": "Free up space", "help": "Health check", "emoji": "Emoji and symbols", "window borders": "Window corners",
  };
  for (const [q, label] of Object.entries(expected)) test(q, () => expect(top(q)).toBe(label));
  test("what kuwai cannot set is not found somewhere else", () => { for (const q of ["default browser", "time zone", "cursor size"]) expect(top(q)).toBe(""); });
  test("a place opens a panel and is never listed as a page", () => {
    for (const r of Places.rows) expect(r.go[0]).toBeTruthy();
    expect(search(all, offered, "controls").some(r => !r.row && r.section.elsewhere)).toBe(false);
  });
});
