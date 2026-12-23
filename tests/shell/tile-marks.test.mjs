import { describe, expect, test } from "bun:test";
import { existsSync, readFileSync } from "node:fs";
import { AGENTS, knownAgent } from "../../shell/config/agentRegistry.mjs";
import { glyph } from "../../shell/config/icons.mjs";
import { iconOf } from "../../shell/services/shortcutMeta.mjs";
import { TONES, actionAid, actionNames, fileMark, iconNames, isLine, letterMark, markOf, senderMark, toneOf } from "../../shell/services/tileMarks.mjs";

const read = p => readFileSync(new URL("../../" + p, import.meta.url), "utf8");
const theme = read("shell/config/Theme.qml");
const actions = [...read("shell/modules/island/LauncherActions.qml").matchAll(/\{ name: (.*?)(?:, (?:sub|also|glyph|mark|run))/g)].map(m => (/was: "([^"]+)"/.exec(m[1]) || /^"([^"]+)"/.exec(m[1]) || [])[1]).filter(Boolean);
const tones = name => Object.fromEntries([...new RegExp(name + ": \\(\\{([\\s\\S]*?)\\}\\)").exec(theme)[1].matchAll(/(\w+): "(#\w{6})"/g)].map(m => [m[1], m[2]]));
const light = hex => [1, 3, 5].map(i => parseInt(hex.slice(i, i + 2), 16) / 255).map(c => c <= 0.04045 ? c / 12.92 : ((c + 0.055) / 1.055) ** 2.4)
    .reduce((sum, c, i) => sum + c * [0.2126, 0.7152, 0.0722][i], 0);
const onWhite = hex => 1.05 / (light(hex) + 0.05);

describe("tile colours", () => {
    test("both palettes name every tone and nothing else", () => {
        for (const name of ["tileTonesNormal", "tileTonesHigh"]) expect(Object.keys(tones(name)).sort()).toEqual([...TONES].sort());
    });
    test("white reads on every tone, and as text does in high contrast", () => {
        expect(Object.entries(tones("tileTonesNormal")).filter(([, hex]) => onWhite(hex) < 3.5)).toEqual([]);
        expect(Object.entries(tones("tileTonesHigh")).filter(([, hex]) => onWhite(hex) < 5.5)).toEqual([]);
    });
});

describe("tile marks", () => {
    test("every icon is in the font", () => expect(iconNames().filter(n => !glyph(n))).toEqual([]));

    test("every launcher action has a mark of its own", () => {
        expect(actions.length).toBeGreaterThan(50);
        expect(actions.filter(n => !actionNames().includes(n))).toEqual([]);
    });

    test("a brand a mark names is in the repo", () => {
        const brands = actionNames().map(n => markOf({ kind: "action", action: { name: n } }).brand).filter(Boolean);
        const files = AGENTS.filter(a => a.tile.length).flatMap(a => [a.icon].concat(Object.values(a.marks || {})));
        const named = b => (knownAgent(b) || { icon: b }).icon;
        expect(brands.length).toBeGreaterThan(5);
        for (const b of new Set(brands.map(named).concat(files))) expect([b, existsSync(new URL((b.startsWith("kuwai-") ? "../../system/icons/hicolor/scalable/apps/" : "../../shell/assets/brands/tiles/") + b + ".svg", import.meta.url))]).toEqual([b, true]);
    });

    test("an action that renames itself keeps its mark and shortcut", () => {
        const stop = { name: "Stop the pomodoro", was: "Pomodoro" };
        expect(markOf({ kind: "action", action: stop })).toMatchObject({ icon: "hourglass", tone: "red" });
        expect(actionAid(stop)).toBe("SUPER+CTRL+G");
        expect(actionAid({ name: "Nothing" })).toBe("");
    });

    test("files take the colour of their kind", () => {
        expect(fileMark("a.PDF")).toEqual({ icon: "file-pdf", tone: "red" });
        expect(fileMark("x.tar.gz").icon).toBe("file-zip");
        expect(fileMark("song.flac").tone).toBe("pink");
        expect(fileMark("src", true)).toEqual({ icon: "folder", tone: "blue" });
        for (const odd of ["", ".bashrc", "Makefile", "x.constructor", "x.toString", undefined]) expect(fileMark(odd)).toEqual({ icon: "file-text", tone: "graphite" });
    });

    test("an app without artwork gets its own letter, the same one every time", () => {
        expect(letterMark("wiremix")).toEqual(letterMark("wiremix"));
        expect(letterMark("wiremix").letter).toBe("W");
        expect(letterMark("  (éclair)").letter).toBe("É");
        expect(letterMark("").letter).toBe("?");
        expect(TONES).toContain(letterMark("x").tone);
        expect(markOf({ kind: "app", name: "wiremix" })).toMatchObject({ letter: "W", icon: "" });
    });

    test("characters stand alone, everything else gets a tile", () => {
        for (const kind of ["emoji", "glyph", "symbol"]) expect(markOf({ kind }).plain).toBe(true);
        for (const row of [{}, null, { kind: "nothing" }, { kind: "ext", name: "Docs" }, { kind: "pkg" }, { kind: "setting" }, { kind: "bind" }]) {
            const m = markOf(row);
            expect(m.plain).toBe(false);
            expect(glyph(m.icon) || m.letter).toBeTruthy();
            expect(TONES).toContain(m.tone);
        }
    });

    test("a shortcut wears its action's glyph; leaving the session is red", () => {
        const quit = { kind: "bind", text: "Quit Hyprland", group: "Windows" };
        expect(markOf(quit, iconOf(quit))).toMatchObject({ icon: "sign-out", tone: "red" });
        expect(isLine("sign-out")).toBe(true);
        expect(toneOf("no-such-icon")).toBe("graphite");
    });
});

test("a sender without an app icon gets kuwai's own mark, and a letter only when it has none", () => {
  expect(senderMark("Screenshot")).toMatchObject({ icon: "camera", letter: "" });
  expect(senderMark("Alarm")).toMatchObject({ icon: "alarm", letter: "" });
  expect(senderMark("Reminders").icon).toBe("bell-ringing");
  expect(senderMark("Backups")).toMatchObject({ icon: "", letter: "B" });
  expect(senderMark("")).toMatchObject({ icon: "", letter: "?" });
});
