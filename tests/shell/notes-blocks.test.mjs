import { expect, test } from "bun:test";
import { readFileSync } from "node:fs";
import { join } from "node:path";
import * as B from "../../shell/modules/notes/blocks.mjs";

const SAMPLE = [
    "# Week plan",
    "",
    "Some **bold**, *italic*, `code` and a [link](https://example.com).",
    "- one",
    "  - nested",
    "1. first",
    "2) second",
    "- [ ] todo",
    "* [x] done",
    "> quoted",
    "---",
    "```js",
    "const a = 1;",
    "",
    "```",
    "| a | b |",
    "|---|:-:|",
    "| 1 | 2 |",
    "",
].join("\n");

const roundTrip = s => B.serialise(B.parse(s));

test("an unedited note comes back byte for byte", () => {
    const cases = [
        "", "\n", "\n\n", "a", "a\n", "a\r\nb\r\n", "a\r\nb", "mixed\r\nends\nhere\r",
        "\ttab nbsp  trailing  \n", "```\nunclosed fence\nstill code", "~~~\n```\n~~~\nafter",
        "| not a table", "|a|\n|-|\n|1|\r\n|2|", "\r", "\r\n\r\n", "```\r\nx\r\n```\r\n", "```\r\nx\n```",
        SAMPLE, SAMPLE.replace(/\n/g, "\r\n"), " line sep para", "emoji 😀 and 日本語\n",
    ];
    for (const c of cases) expect(roundTrip(c)).toBe(c);
});

test("random Markdown-ish text survives a parse and a serialise", () => {
    const bits = ["#", "# ", "- ", "* ", "1. ", "- [ ] ", "> ", "```", "~~~", "---", "|", "|-|", "text", " ", "\t", "\r", "**", "`", "[x](y)", " ", "😀"];
    let seed = 7;
    const rnd = n => { seed = (seed * 1103515245 + 12345) % 2147483648; return seed % n; };
    for (let k = 0; k < 2000; k++) {
        const lines = [];
        for (let l = rnd(12); l >= 0; l--) {
            let line = "";
            for (let p = rnd(5); p >= 0; p--) line += bits[rnd(bits.length)];
            lines.push(line);
        }
        const text = lines.join("\n");
        expect(roundTrip(text)).toBe(text);
    }
});

test("a note reads as blocks: one per line, fences and tables kept whole", () => {
    const rows = B.parse(SAMPLE);
    const kinds = rows.map(r => B.classify(r.raw).kind);
    expect(kinds).toEqual(["heading", "blank", "paragraph", "bullet", "bullet", "numbered", "numbered", "task", "task", "quote", "divider", "code", "table", "blank"]);
    expect(rows[11].raw).toBe("```js\nconst a = 1;\n\n```");
    expect(B.classify(rows[11].raw)).toMatchObject({ lang: "js", body: "const a = 1;\n", closed: true });
    expect(B.classify(rows[4].raw)).toMatchObject({ depth: 1, indent: "  ", lead: 4 });
    expect(B.classify(rows[8].raw)).toMatchObject({ kind: "task", done: true, marker: "*" });
    expect(B.classify("## Title ##")).toMatchObject({ level: 2, body: "Title", start: 3 });
    expect(B.classify("#hashtag").kind).toBe("paragraph");
    expect(B.classify("-not a list").kind).toBe("paragraph");
    expect(B.classify("* * *").kind).toBe("divider");
    expect(B.classify(">> deep")).toMatchObject({ kind: "quote", depth: 2, body: "deep" });
    expect(B.parse("a\r\nb").map(r => r.eol)).toEqual(["\r", ""]);
});

test("inline Markdown renders escaped, and each shown character knows where it came from", () => {
    const r = B.render("a **b** `<c>` [d](https://x.y/?a=1&b=\"2\")", { link: "#0a84ff", mono: "Mono" });
    expect(r.html).toContain("font-weight:700\">b</span>");
    expect(r.html).toContain("&lt;c&gt;");
    expect(r.html).toContain("href=\"https://x.y/?a=1&amp;b=&quot;2&quot;\"");
    expect(r.html).not.toMatch(/<c>/);
    const shown = "a b <c> d";
    expect(r.map.length).toBe(shown.length + 1);
    expect(r.map[2]).toBe(4);
    expect(r.map[4]).toBe(9);
    expect(r.map[8]).toBe(15);
    expect(B.render("<img src=x onerror=alert(1)>").html).not.toContain("<img");
    expect(B.render("snake_case_name and 2 * 3 * 4").html).not.toContain("<i>");
    expect(B.render("a *b* _c_ ~~d~~").html).toMatch(/<i>b<\/i>.*<i>c<\/i>.*<s>d<\/s>/);
    expect(B.render("see https://kuwai.dev/x.").html).toContain("href=\"https://kuwai.dev/x\"");
    expect(B.render("\\*not\\*").html).toContain("*not*");
    expect(B.render("unclosed **bold").html).toContain("**bold");
    expect(B.render("x".repeat(5000)).map.length).toBe(5001);
    const code = B.renderCode("```\r\na<b\r\nc\n```");
    expect(code.html).toBe("<span style=\"white-space:pre-wrap\">a&lt;b<br>c</span>");
    expect(code.map).toEqual([5, 6, 7, 9, 10, 11]);
    expect(B.classify("```\r\nx\r\n```\r").closed).toBe(true);
    const t = B.renderTable("| a | <b> |\n|---|--:|\n| 1 | 2 |");
    expect(t.html).toContain("&lt;b&gt;");
    expect(t.html).toContain("align=\"right\"");
});

test("Enter splits a block and carries the list on", () => {
    expect(B.split("hello world", 5)).toEqual({ rows: ["hello", " world"], row: 1, caret: 0 });
    expect(B.split("- milk", 6)).toEqual({ rows: ["- milk", "- "], row: 1, caret: 2 });
    expect(B.split("  * a", 5).rows).toEqual(["  * a", "  * "]);
    expect(B.split("9. nine", 7).rows).toEqual(["9. nine", "10. "]);
    expect(B.split("- [x] done", 10).rows).toEqual(["- [x] done", "- [ ] "]);
    expect(B.split("- ", 2)).toEqual({ rows: [""], row: 0, caret: 0 });
    expect(B.split("  - ", 4)).toEqual({ rows: ["- "], row: 0, caret: 2 });
    expect(B.split("> said", 6).rows).toEqual(["> said", "> "]);
    expect(B.split("> ", 2).rows).toEqual([""]);
    expect(B.split("# Title", 0)).toEqual({ rows: ["", "# Title"], row: 1, caret: 0 });
    expect(B.split("```py", 5)).toEqual({ rows: ["```py\n\n```"], row: 0, caret: 6 });
    expect(B.split("```\ncode\n```", 8)).toBeNull();
    expect(B.split("|a|\n|-|", 3)).toBeNull();
});

test("Tab and Shift+Tab move list items in and out", () => {
    expect(B.indent("- a")).toBe("  - a");
    expect(B.indent("1. a")).toBe("   1. a");
    expect(B.indent("\t- a")).toBe("\t\t- a");
    expect(B.indent("plain")).toBe("plain");
    expect(B.outdent("    - a")).toBe("  - a");
    expect(B.outdent("\t- a")).toBe("- a");
    expect(B.outdent("- a")).toBe("- a");
});

test("checkboxes flip in place and Ctrl+L makes or unmakes one", () => {
    expect(B.toggle("- [ ] a")).toBe("- [x] a");
    expect(B.toggle("  * [X] a")).toBe("  * [ ] a");
    expect(B.toggle("text [ ] x")).toBe("text [ ] x");
    expect(B.checklist("buy milk")).toBe("- [ ] buy milk");
    expect(B.checklist("  - eggs")).toBe("  - [ ] eggs");
    expect(B.checklist("  - [x] eggs")).toBe("  eggs");
    expect(B.checklist("")).toBe("- [ ] ");
    expect(B.count(B.parse("- [ ] a\n- [x] b\n```\n- [ ] c\n```"))).toEqual({ all: 2, done: 1 });
});

test("the slash menu turns a block into another kind", () => {
    expect(B.convert("hello", "h2")).toEqual({ raw: "## hello", caret: 8, rest: null });
    expect(B.convert("# hello", "bullet").raw).toBe("- hello");
    expect(B.convert("  - hello", "task").raw).toBe("  - [ ] hello");
    expect(B.convert("- [ ] hello", "paragraph").raw).toBe("hello");
    expect(B.convert("> hi", "code")).toEqual({ raw: "```\nhi\n```", caret: 6, rest: null });
    expect(B.convert("```\na\nb\n```", "paragraph").raw).toBe("a b");
    expect(B.convert("", "divider")).toEqual({ raw: "---", caret: 3, rest: "" });
    expect(B.convert("words", "divider").rest).toBe("words");
    expect(B.menu("head").map(e => e.kind)).toEqual(["h1", "h2", "h3"]);
    expect(B.menu("todo").map(e => e.kind)).toEqual(["task"]);
    expect(B.menu("").length).toBe(B.MENU.length);
    expect(B.slashAt("/he", 3)).toEqual({ at: 0, query: "he" });
    expect(B.slashAt("note /", 6)).toEqual({ at: 5, query: "" });
    expect(B.slashAt("a/b", 3)).toBeNull();
    expect(B.slashAt("/two words", 10)).toBeNull();
});

test("typing [] at the start of a line makes a checkbox", () => {
    expect(B.shortcut("[] ", 3)).toEqual({ raw: "- [ ] ", caret: 6 });
    expect(B.shortcut("[ ] buy", 4)).toEqual({ raw: "- [ ] buy", caret: 6 });
    expect(B.shortcut("- [] ", 5)).toEqual({ raw: "- [ ] ", caret: 6 });
    expect(B.shortcut("[] later", 1)).toBeNull();
    expect(B.shortcut("plain", 5)).toBeNull();
});

test("an edit keeps characters the editor showed differently", () => {
    expect(B.patch("a b c", "a b c", "a b cd")).toBe("a b cd");
    expect(B.patch("a b", "a b", "X b")).toBe("X b");
    expect(B.patch("abc", "ab", "xy")).toBe("xy");
});

test("the model avoids what Qt's JavaScript lacks", () => {
    const src = readFileSync(join(import.meta.dir, "..", "..", "shell/modules/notes/blocks.mjs"), "utf8");
    expect(src).not.toMatch(/\\p\{/);
    expect(src).not.toMatch(/\.at\(|replaceAll|\?\?=|\|\|=/);
    expect(B.slashAt("/héllo", 6)).toEqual({ at: 0, query: "héllo" });
    expect(B.render("日本_語_x").html).not.toContain("<i>");
});

test("diff finds the one changed run", () => {
    expect(B.diff(["a", "b", "c"], ["a", "x", "y", "c"])).toEqual({ at: 1, remove: 1, insert: ["x", "y"] });
    expect(B.diff(["a"], ["a"])).toEqual({ at: 1, remove: 0, insert: [] });
    expect(B.diff([], ["a"])).toEqual({ at: 0, remove: 0, insert: ["a"] });
});

test("shown and source positions map both ways", () => {
    const r = B.render("**ab** c");
    expect(B.sourceAt(r.map, 0)).toBe(2);
    expect(B.sourceAt(r.map, 3)).toBe(7);
    expect(B.shownAt(r.map, 7)).toBe(3);
    expect(B.shownAt(r.map, 0)).toBe(0);
});

test("a big note parses and serialises fast", () => {
    const lines = [];
    for (let i = 0; i < 5000; i++) lines.push(i % 10 === 0 ? "## Section " + i : i % 3 === 0 ? "- [ ] item **" + i + "**" : "Line " + i + " with `code` and [a link](https://x.y/" + i + ")");
    const text = lines.join("\n");
    const t0 = performance.now();
    const rows = B.parse(text);
    const t1 = performance.now();
    const back = B.serialise(rows);
    const t2 = performance.now();
    for (const r of rows.slice(0, 60)) B.render(B.classify(r.raw).body);
    const t3 = performance.now();
    expect(back).toBe(text);
    console.log(`notes-blocks perf: parse ${(t1 - t0).toFixed(2)} ms, serialise ${(t2 - t1).toFixed(2)} ms, 60 rows rendered ${(t3 - t2).toFixed(2)} ms (5000 lines)`);
    expect(t1 - t0).toBeLessThan(200);
    expect(t2 - t1).toBeLessThan(100);
});

test("typing a fence and Enter opens a closed code block with the caret inside", () => {
    for (const [line, fence] of [["```", "```"], ["```python", "```"], ["~~~sh", "~~~"], ["````md", "````"]]) {
        const r = B.split(line, line.length);
        expect(r.rows).toEqual([line + "\n\n" + fence]);
        expect(r.caret).toBe(line.length + 1);
        expect(B.classify(r.rows[0])).toMatchObject({ kind: "code", closed: true, body: "" });
    }
    expect(B.classify("```python").lang).toBe("python");
    expect(B.classify("```python title=x").lang).toBe("python");
});

test("Enter inside a code block is a newline: the block never splits", () => {
    const raw = "```js\nconst a = 1;\nconst b = 2;\n```";
    for (let at = 6; at < raw.length; at++) expect(B.split(raw, at)).toBeNull();
    expect(B.split("```\nunclosed", 6)).toBeNull();
});

test("a closing fence typed inside a block closes it where the file would", () => {
    expect(B.parse("```\nabc\n```").length).toBe(1);
    const typed = "```\nabc\n```\nmore\n```";
    const parts = B.parse(typed).map(r => r.raw);
    expect(parts).toEqual(["```\nabc\n```", "more", "```"]);
    expect(B.serialise(B.parse(typed))).toBe(typed);
    expect(B.parse("```\nabc\n``").length).toBe(1);
    expect(B.classify("```\nabc\n``").closed).toBe(false);
    expect(B.classify("```\nabc\n```").closed).toBe(true);
    expect(B.classify("````\nabc\n```").closed).toBe(false);
    expect(B.classify("~~~\nabc\n```").closed).toBe(false);
});

test("an open fence left with blocks after it is closed, nothing else is touched", () => {
    expect(B.sealed("```")).toBe("```\n```");
    expect(B.sealed("```js")).toBe("```js\n```");
    expect(B.sealed("```js\nx = 1")).toBe("```js\nx = 1\n```");
    expect(B.sealed("```js\nx = 1\n")).toBe("```js\nx = 1\n```");
    expect(B.sealed("```js\n")).toBe("```js\n\n```");
    expect(B.sealed("~~~~\nx")).toBe("~~~~\nx\n~~~~");
    expect(B.sealed("```\r\nx\r\n")).toBe("```\r\nx\r\n```\r");
    for (const keep of ["```\nx\n```", "plain", "", "- item", "| a |\n|---|"]) expect(B.sealed(keep)).toBe(keep);
    for (const raw of ["```", "```js\nx", "```js\nx\n"]) expect(B.classify(B.sealed(raw)).closed).toBe(true);
});

test("the / menu's Code wraps the line and puts the caret inside", () => {
    expect(B.convert("", "code", 0)).toEqual({ raw: "```\n\n```", caret: 4, rest: null });
    const c = B.convert("print(1)", "code", 3);
    expect(c.raw).toBe("```\nprint(1)\n```");
    expect(c.caret).toBe(7);
    expect(B.classify(c.raw)).toMatchObject({ kind: "code", closed: true, body: "print(1)" });
});

test("Tab inside code indents with the block's own unit; Shift+Tab outdents; fences stay", () => {
    expect(B.tabUnit("```\nx\n```")).toBe("    ");
    expect(B.tabUnit("```\nif x:\n  y\n```")).toBe("  ");
    expect(B.tabUnit("```\nif x:\n\ty\n```")).toBe("\t");
    const raw = "```py\nif x:\n    y = 1\nz\n```";
    const at = raw.indexOf("z");
    expect(B.codeTab(raw, at, at, false)).toEqual({ raw: "```py\nif x:\n    y = 1\n    z\n```", a: at + 4, b: at + 4 });
    const lines = B.codeTab(raw, 6, at + 1, false);
    expect(lines.raw).toBe("```py\n    if x:\n        y = 1\n    z\n```");
    expect(lines.raw.slice(lines.a, lines.b)).toBe("    if x:\n        y = 1\n    z");
    const back = B.codeTab(lines.raw, lines.a, lines.b, true);
    expect(back.raw).toBe(raw);
    expect(back.raw.slice(back.a, back.b)).toBe("if x:\n    y = 1\nz");
    const caret = raw.indexOf("y =");
    const out = B.codeTab(raw, caret, caret, true);
    expect(out.raw).toBe("```py\nif x:\ny = 1\nz\n```");
    expect(out.a).toBe(caret - 4);
    expect(B.codeTab(raw, 0, 0, true).raw).toBe(raw);
    expect(B.codeTab(raw, 2, 2, false).raw.startsWith("```py\n")).toBe(true);
    expect(B.codeTab("plain", 0, 0, false)).toEqual({ raw: "plain", a: 0, b: 0 });
});

test("a note with code blocks round-trips, and so does every block on its own", () => {
    const note = "intro\n```python\ndef f():\n\treturn 1\n```\n\n```sh\necho \"$HOME\" | grep x\n```\n```mermaid\ngraph TD\n  A --> B\n```\nend\n";
    expect(roundTrip(note)).toBe(note);
    expect(roundTrip(note.replace(/\n/g, "\r\n"))).toBe(note.replace(/\n/g, "\r\n"));
    const rows = B.parse(note);
    expect(rows.map(r => B.classify(r.raw).kind)).toEqual(["paragraph", "code", "blank", "code", "code", "paragraph", "blank"]);
    expect(rows.map(r => B.classify(r.raw).lang).filter(Boolean)).toEqual(["python", "sh", "mermaid"]);
    for (const r of rows) expect(B.serialise([r])).toBe(r.raw);
});
