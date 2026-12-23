import { describe, expect, test } from "bun:test";
import { readFileSync } from "node:fs";
import { ENGINES, BANGS, isBangQuery, parseBang, webSearchFor } from "../../shell/services/launcherSearch.mjs";
import { safeLink } from "../../shell/services/links.mjs";
import { scoreText, scoreMatch, blendFrecency } from "../../shell/services/appmatch.mjs";
import { MODES, PICKER, modeOf, bodyOf, hints, verbOf } from "../../shell/modules/island/launcherModes.mjs";
import { mergeFileRows, shioriJumpRow, peekOf } from "../../shell/services/kuraClient.mjs";
import { surface } from "../helpers/surfaces.mjs";

const read = p => readFileSync(new URL("../../" + p, import.meta.url), "utf8");

describe("launcherSearch web engines and bangs", () => {
  test("defaults to Google and honors configured engines", () => {
    const g = webSearchFor("hyprland blur");
    expect(g).toMatchObject({ engine: "google", label: "Google", bang: "", term: "hyprland blur" });
    expect(g.url).toBe("https://www.google.com/search?q=hyprland%20blur");
    expect(safeLink(g.url)).toBe(true);

    expect(webSearchFor("waybar", "duckduckgo").url).toBe("https://duckduckgo.com/?q=waybar");
    expect(webSearchFor("quickshell", "kagi").url).toBe("https://kagi.com/search?q=quickshell");
    expect(webSearchFor("qml spring", "perplexity").url).toBe("https://www.perplexity.ai/search?q=qml%20spring");
    expect(webSearchFor("fallback", "unknown").engine).toBe("google");
    expect(webSearchFor("   ")).toBeNull();
  });

  test("every bang strips the bang cleanly, formats the target name, and yields a safe HTTPS URL", () => {
    const expected = [
      ["!g arch linux", "Google", "https://www.google.com/search?q=arch%20linux"],
      ["!ddg linux", "DuckDuckGo", "https://duckduckgo.com/?q=linux"],
      ["!kagi rust", "Kagi", "https://kagi.com/search?q=rust"],
      ["!pplx why sky blue", "Perplexity", "https://www.perplexity.ai/search?q=why%20sky%20blue"],
      ["!gh quickshell", "GitHub", "https://github.com/search?q=quickshell"],
      ["!yt lofi", "YouTube", "https://www.youtube.com/results?search_query=lofi"],
      ["!arch pipewire", "Arch Wiki", "https://wiki.archlinux.org/index.php?search=pipewire"],
      ["!aur hyprland", "AUR", "https://aur.archlinux.org/packages?K=hyprland"],
      ["!npm vitest", "npm", "https://www.npmjs.com/search?q=vitest"],
      ["!mdn flexbox", "MDN", "https://developer.mozilla.org/en-US/search?q=flexbox"]
    ];
    expect(Object.keys(BANGS).length).toBe(expected.length);
    for (const [q, label, url] of expected) {
      const res = webSearchFor(q, "duckduckgo");
      expect(res.label).toBe(label);
      expect(res.url).toBe(url);
      expect(res.title).toContain(label);
      expect(res.title).not.toContain(res.bang);
      expect(safeLink(res.url)).toBe(true);
    }
  });

  test("supports trailing bangs and case-insensitive bangs", () => {
    const trail = webSearchFor("pipewire !arch", "google");
    expect(trail).toMatchObject({ engine: "arch", label: "Arch Wiki", bang: "!arch", term: "pipewire" });
    const upper = webSearchFor("!GH hyprwm/Hyprland");
    expect(upper).toMatchObject({ engine: "github", label: "GitHub", bang: "!gh", term: "hyprwm/Hyprland" });
    expect(isBangQuery("!gh test")).toBe(true);
    expect(isBangQuery("!zen")).toBe(false);
    expect(isBangQuery("! zen")).toBe(false);
    expect(parseBang("plain query")).toBeNull();
  });

  test("bang queries stay in search mode while ! process queries remain proc mode", () => {
    expect(modeOf("!g hyprland")).toBe("search");
    expect(modeOf("!gh quickshell")).toBe("search");
    expect(modeOf("!arch wayland")).toBe("search");
    expect(modeOf("! zen")).toBe("proc");
    expect(modeOf("! 3000")).toBe("proc");
    expect(modeOf("!node")).toBe("proc");
  });

  test("every configured engine has a valid HTTPS base URL", () => {
    for (const key of ["google", "duckduckgo", "kagi", "perplexity"]) {
      expect(ENGINES[key]).toBeTruthy();
      expect(safeLink(ENGINES[key].url + "test")).toBe(true);
    }
  });
});

describe("appmatch ranking hierarchy and frecency blending", () => {
  test("strictly orders exact > prefix > word-boundary > acronym > contiguous substring > fuzzy subsequence", () => {
    const exact = scoreText("code", "Code");
    const prefix = scoreText("code", "Code Editor");
    const boundary = scoreText("code", "VS Code");
    const acronym = scoreText("vsc", "VS Code");
    const acronymT3 = scoreText("t3c", "T3 Code");
    const substring = scoreText("ode", "Code");
    const fuzzy = scoreText("cde", "Code");

    expect(exact.tier).toBe("exact");
    expect(prefix.tier).toBe("prefix");
    expect(boundary.tier).toBe("boundary");
    expect(acronym.tier).toBe("acronym");
    expect(acronymT3.tier).toBe("acronym");
    expect(substring.tier).toBe("substring");
    expect(fuzzy.tier).toBe("fuzzy");

    expect(exact.score).toBeGreaterThan(prefix.score);
    expect(prefix.score).toBeGreaterThan(boundary.score);
    expect(boundary.score).toBeGreaterThan(acronym.score);
    expect(acronym.score).toBeGreaterThan(substring.score);
    expect(substring.score).toBeGreaterThan(fuzzy.score);
  });

  test("acronyms highlight matched characters cleanly for T3 Code, VS Code, Visual Studio Code", () => {
    expect(scoreText("t3c", "T3 Code").pos).toEqual([0, 1, 3]);
    expect(scoreText("vsc", "VS Code").pos).toEqual([0, 1, 3]);
    expect(scoreText("vsc", "Visual Studio Code").pos).toEqual([0, 7, 14]);
  });

  test("frecency promotes frequent apps inside a tier without breaking stronger match tiers", () => {
    const exact = scoreText("code", "Code").score;
    const prefix = scoreText("code", "Code OSS").score;
    const boundary = scoreText("code", "VS Code").score;
    const fuzzy = scoreText("vsc", "Avocado Spice");
    expect(fuzzy.tier).toBe("fuzzy");

    expect(blendFrecency(prefix, 50)).toBeGreaterThan(blendFrecency(prefix, 1));
    expect(blendFrecency(exact, 0)).toBeGreaterThan(blendFrecency(prefix, 999));
    expect(blendFrecency(prefix, 0)).toBeGreaterThan(blendFrecency(boundary, 999));
    expect(blendFrecency(scoreText("vsc", "VS Code").score, 0)).toBeGreaterThan(blendFrecency(fuzzy.score, 999));
  });

  test("secondary fields match at word boundaries only and never outrank primary exact matches", () => {
    const byGeneric = scoreMatch("browser", "Zen", ["Web Browser", "internet"]);
    expect(byGeneric).not.toBeNull();
    expect(byGeneric.tier).toBe("secondary");
    expect(scoreMatch("wbz", "Zen", ["Web Browser"])).toBeNull();
  });
});

describe("hybrid file search, shell mode, and screenshot commands", () => {
  test("mergeFileRows deduplicates Kura and fd hits up to maxCount", () => {
    const kura = [{ kind: "kura", hit: { path: "/home/u/notes.md" }, name: "notes.md" }];
    const fd = [
      { kind: "file", path: "/home/u/notes.md", name: "notes.md" },
      { kind: "file", path: "/home/u/.zshrc", name: ".zshrc" },
      { kind: "file", path: "/home/u/repo/README.md", name: "README.md" }
    ];
    const merged = mergeFileRows(kura, fd, 5);
    expect(merged.map(r => r.name)).toEqual(["notes.md", ".zshrc", "README.md"]);
    expect(shioriJumpRow("notes", 1)).toMatchObject({ kind: "kuraAll", name: "Open all in Files (Shiori)" });
    expect(shioriJumpRow("notes", 0)).toBeNull();
  });

  test("shell mode parses $ commands without colliding with $ currency math", () => {
    expect(modeOf("$ htop")).toBe("shell");
    expect(modeOf("$")).toBe("shell");
    expect(modeOf("$ ")).toBe("shell");
    expect(bodyOf("$ git status")).toBe("git status");
    expect(modeOf("$20 in rupees")).toBe("search");
    expect(peekOf("$ htop")).toBeNull();
    expect(PICKER).toContain("shell");
    expect(MODES.shell.prefix).toBe("$ ");
    expect(verbOf({ kind: "shell" })).toBe("Run");
    expect(verbOf({ kind: "kuraAll" })).toBe("Open");
    expect(hints({ query: "$ ls", row: { kind: "shell" } })[0]).toEqual(["↵", "Run in terminal"]);
  });

  test("LauncherPanel wires settings searchEngine, screenshot commands, and shell mode", () => {
    const launcher = surface("shell/modules/island/LauncherPanel.qml");
    expect(launcher).toContain('import "../../services/launcherSearch.mjs" as WebSearch');
    expect(launcher).toContain("WebSearch.webSearchFor(query, Settings.searchEngine)");
    expect(launcher).toContain("if (r.url && Links.safeLink(r.url)) Apps.open(r.url)");
    expect(launcher).toContain('name: "Screenshot OCR"');
    expect(launcher).toContain('name: "Screenshot window"');
    expect(launcher).toContain('name: "Screenshot delay"');
    expect(launcher).toContain("AppMatch.scoreMatch(");
    expect(launcher).toContain("AppMatch.blendFrecency(");
    const settingsPage = read("shell/modules/island/SettingsLauncherPage.qml");
    expect(settingsPage).toContain('key: "searchEngine"');
    expect(settingsPage).toContain('id: "google"');
  });
});
