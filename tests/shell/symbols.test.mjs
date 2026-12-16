import { describe, expect, test } from "bun:test";
import { readFileSync } from "node:fs";
import {
  SYMBOLS, USAGE_CAP, anyCodepoint, codeOf, codepointQuery, parseUsage, pickOf, recent, recordUse, searchSymbols, symbolOf
} from "../../shell/services/symbols.mjs";
import { VERBS, MODES } from "../../shell/modules/island/launcherModes.mjs";
import { surface } from "../helpers/surfaces.mjs";

const DAY = 86400000;
const NOW = Date.UTC(2026, 11, 8);

describe("the curated symbols", () => {
  test("every one the launcher promises is there once", () => {
    const want = "— – … · • © ™ → ← ↑ ↓ ↔ ⇒ ↵ ± × ÷ ≈ ≠ ≤ ≥ ∞ √ α β λ π Δ Ω ─ │ ┌ ┐ └ ┘ ├ ┤".split(" ");
    expect(SYMBOLS.map(s => s.ch)).toEqual(want);
    expect(new Set(SYMBOLS.map(s => s.code)).size).toBe(want.length);
  });

  test("codes are written U+XXXX", () => {
    expect(codeOf("—")).toBe("U+2014");
    expect(codeOf("©")).toBe("U+00A9");
    expect(codeOf("😀")).toBe("U+1F600");
    expect(codeOf("")).toBe("");
  });
});

describe("searching symbols", () => {
  test("by name and by words", () => {
    expect(searchSymbols("em dash").map(s => s.ch)).toEqual(["—"]);
    expect(searchSymbols("dash").map(s => s.ch)).toEqual(["—", "–"]);
    expect(searchSymbols("arrow right").map(s => s.ch)).toContain("→");
    expect(searchSymbols("greek").length).toBe(6);
    expect(searchSymbols("box corner").length).toBe(4);
    expect(searchSymbols("ne math").map(s => s.ch)).toEqual(["≠"]);
  });

  test("by codepoint, with or without U+", () => {
    expect(searchSymbols("u+2014").map(s => s.ch)).toEqual(["—"]);
    expect(searchSymbols("U+2014").map(s => s.ch)).toEqual(["—"]);
    expect(searchSymbols("2014").map(s => s.ch)).toEqual(["—"]);
    expect(searchSymbols("0x221e").map(s => s.ch)).toEqual(["∞"]);
    expect(searchSymbols("a9").map(s => s.ch)).toEqual(["©"]);
  });

  test("an explicit U+ outside the list types that character; a bare hex word stays a name search", () => {
    expect(searchSymbols("u+1f600").map(s => s.ch)).toEqual(["😀"]);
    expect(anyCodepoint("u+00e9")).toMatchObject({ ch: "é", name: "U+00E9" });
    expect(searchSymbols("face")).toEqual([]);
    expect(searchSymbols("be").map(s => s.ch)).toContain("β");
  });

  test("never a control character, a surrogate or past Unicode", () => {
    expect(anyCodepoint("u+0007")).toBeNull();
    expect(anyCodepoint("u+0085")).toBeNull();
    expect(codepointQuery("u+d800")).toBeNull();
    expect(codepointQuery("u+110000")).toBeNull();
    expect(searchSymbols("u+d800")).toEqual([]);
  });

  test("an empty query finds nothing, a limit is kept", () => {
    expect(searchSymbols("")).toEqual([]);
    expect(searchSymbols("  ")).toEqual([]);
    expect(searchSymbols("box", 3).length).toBe(3);
  });
});

describe("what you picked comes back first", () => {
  test("a use counts and remembers when", () => {
    let u = recordUse({}, "→", NOW);
    u = recordUse(u, "→", NOW + 1);
    u = recordUse(u, "😀", NOW + 2);
    expect(u["→"]).toEqual({ n: 2, at: NOW + 1 });
    expect(u["😀"]).toEqual({ n: 1, at: NOW + 2 });
    expect(recordUse(u, "", NOW)).toBe(u);
  });

  test("frequent beats once, but a month-old habit gives way to today's", () => {
    const u = { "→": { n: 6, at: NOW - DAY }, "😀": { n: 1, at: NOW }, "—": { n: 8, at: NOW - 60 * DAY } };
    expect(recent(u, NOW)).toEqual(["→", "😀", "—"]);
    expect(recent(u, NOW, 1)).toEqual(["→"]);
    expect(recent({}, NOW)).toEqual([]);
  });

  test("the file stays small: the least used go first", () => {
    let u = {};
    for (let i = 0; i < 3; i++) u = recordUse(u, "→", NOW);
    for (let i = 0; i < USAGE_CAP + 5; i++) u = recordUse(u, String.fromCodePoint(0x2500 + i), NOW + i);
    expect(Object.keys(u).length).toBe(USAGE_CAP);
    expect(u["→"].n).toBe(3);
    expect(u[String.fromCodePoint(0x2500)]).toBeUndefined();
    expect(u[String.fromCodePoint(0x2500 + USAGE_CAP + 4)].n).toBe(1);
    expect(Object.keys(recordUse({ a: { n: 1, at: 1 } }, "b", NOW, 1))).toEqual(["b"]);
  });

  test("a broken or hostile file reads as nothing", () => {
    expect(parseUsage("not json")).toEqual({});
    expect(parseUsage("")).toEqual({});
    expect(parseUsage(JSON.stringify({ picks: { "→": { n: 2, at: NOW }, bad: { n: -1, at: NOW }, x: "y", ["z".repeat(40)]: { n: 1, at: 1 } } })))
      .toEqual({ "→": { n: 2, at: NOW } });
    expect(parseUsage(JSON.stringify({ "→": { n: 1.7, at: NOW } }))).toEqual({ "→": { n: 1, at: NOW } });
  });

  test("a pick is a symbol or an emoji, named the best way known", () => {
    expect(pickOf("—")).toEqual({ ch: "—", name: "Em dash", code: "U+2014", symbol: true });
    expect(pickOf("😀", { name: "grinning face" })).toEqual({ ch: "😀", name: "grinning face", code: "U+1F600", symbol: false });
    expect(pickOf("😀")).toMatchObject({ name: "U+1F600", symbol: false });
    expect(pickOf("é")).toMatchObject({ name: "U+00E9", symbol: true });
    expect(pickOf("❤️")).toMatchObject({ symbol: false });
    expect(symbolOf("x")).toBeNull();
  });
});

describe("the launcher's : mode", () => {
  const src = surface("shell/modules/island/LauncherPanel.qml");
  const glyphs = readFileSync(new URL("../../shell/services/Glyphs.qml", import.meta.url), "utf8");

  test("an empty query starts with recent picks, then symbols join the emoji", () => {
    expect(src).toContain("!body.trim() ? Glyphs.recentPicks().filter(p => Modes.tabOfPick(p) === tab) : []");
    expect(src).toContain('section("Recent", picks.map(launcher.pickRow))');
    expect(src).toContain("Symbols.searchSymbols(body, 8)");
    expect(MODES.emoji.sub).toContain("U+");
    expect(VERBS.symbol).toBe("Type");
  });

  test("every pick is remembered in the state folder, and recalled in its own tab", () => {
    expect(src).toContain("Glyphs.used(r.ch);");
    expect(src).not.toContain('if (r.kind !== "glyph") Glyphs.used(r.ch)');
    expect(glyphs).toContain('Paths.stateHome + "/kuwai/emoji-usage.json"');
    expect(glyphs).toContain("atomicWrites: true");
  });
});
