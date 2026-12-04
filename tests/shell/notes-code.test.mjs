import { expect, test } from "bun:test";
import { spawnSync } from "node:child_process";
import { join } from "node:path";
import * as C from "../../shell/modules/notes/code.mjs";
import * as B from "../../shell/modules/notes/blocks.mjs";

const ROOT = join(import.meta.dir, "..", "..");

test("a block's label is the language's usual name, or the guess", () => {
    expect(C.label("py")).toBe("Python");
    expect(C.label("Python")).toBe("Python");
    expect(C.label("sh")).toBe("Shell");
    expect(C.label("bash")).toBe("Bash");
    expect(C.label("ts")).toBe("TypeScript");
    expect(C.label("mermaid")).toBe("Mermaid");
    expect(C.label("brainfudge")).toBe("brainfudge");
    expect(C.label("x".repeat(40)).length).toBe(24);
    expect(C.label("", "Rust")).toBe("Rust");
    expect(C.label("")).toBe("");
    expect(C.isMermaid("Mermaid")).toBe(true);
    expect(C.isMermaid("mmd")).toBe(true);
    expect(C.isMermaid("md")).toBe(false);
});

test("the cache key changes with the text and the language, not with case of the language", () => {
    const k = C.keyOf("py", "print(1)");
    expect(C.keyOf("PY", "print(1)")).toBe(k);
    expect(C.keyOf("py", "print(2)")).not.toBe(k);
    expect(C.keyOf("js", "print(1)")).not.toBe(k);
    expect(C.keyOf("", "a\u0000b")).not.toBe(C.keyOf("a", "b"));
    const seen = new Set();
    for (let i = 0; i < 20000; i++) seen.add(C.keyOf("py", "x = " + i));
    expect(seen.size).toBe(20000);
});

test("the cache keeps the newest blocks within its count and size", () => {
    const s = C.store(3, 1000);
    for (const k of ["a", "b", "c"]) C.put(s, k, { name: "N", html: k.repeat(10) });
    expect(C.get(s, "a")).not.toBeNull();
    C.put(s, "d", { html: "d" });
    expect(C.has(s, "b")).toBe(false);
    expect([...s.map.keys()]).toEqual(["c", "a", "d"]);
    C.put(s, "e", { html: "e".repeat(990) });
    expect(s.chars).toBeLessThanOrEqual(1000);
    expect(C.has(s, "e")).toBe(true);
    C.put(s, "e", { image: "/x.png" });
    expect(C.get(s, "e")).toEqual({ name: "", html: "e".repeat(990), image: "/x.png" });
    const big = C.store(300, 2000000);
    for (let i = 0; i < 1000; i++) C.put(big, "k" + i, { html: "x".repeat(100) });
    expect(big.map.size).toBe(300);
});

test("a helper run takes a bounded share of the queue, in order", () => {
    const q = Array.from({ length: 30 }, (_, i) => ({ key: "k" + i, lang: "", text: "x".repeat(10) }));
    const b = C.batch(q);
    expect(b.take.length).toBe(C.BATCH);
    expect(b.rest[0].key).toBe("k" + C.BATCH);
    const big = [{ key: "a", lang: "", text: "x".repeat(150000) }, { key: "b", lang: "", text: "x".repeat(100000) }];
    expect(C.batch(big).take.map(a => a.key)).toEqual(["a"]);
    expect(C.batch([]).take).toEqual([]);
});

test("only escaped text in coloured spans is accepted as highlighting", () => {
    expect(C.safe("<span style=\"color:#ff7ab2\">def</span> f<br>&lt;b&gt; &amp; &quot;x&quot; &#x27;")).toBe(true);
    expect(C.safe("")).toBe(true);
    for (const bad of ["<img src=x>", "<span style=\"color:red\">x</span>", "<a href=\"https://x\">x</a>", "<span style=\"color:#ffffff\">x",
        "x</span>", "<span style=\"color:#ffffff\"><span style=\"color:#ffffff\">x</span></span>", "&nbsp;", "a > b", "<script>", "<br/>"]) {
        expect(C.safe(bad)).toBe(false);
    }
    expect(C.shownText("<span style=\"color:#ff7ab2\">if</span> a &lt; b &amp;&amp; c<br>&quot;&#x27;")).toBe("if a < b && c\n\"'");
});

test("a helper's line is checked before it is used", () => {
    expect(C.reply("{\"id\":\"1\",\"name\":\"Python\",\"html\":\"x &lt; y\"}")).toEqual({ id: "1", name: "Python", html: "x &lt; y" });
    expect(C.reply("{\"id\":\"1\",\"html\":\"<img src=x>\"}")).toEqual({ id: "1", html: "" });
    expect(C.reply("{\"id\":\"1\",\"image\":\"/home/me/.cache/kuwai/clip/render/mermaid-ab.png\"}").image).toBe("/home/me/.cache/kuwai/clip/render/mermaid-ab.png");
    expect(C.reply("{\"id\":\"1\",\"image\":\"https://x/y.png\"}").image).toBeUndefined();
    expect(C.reply("{\"id\":\"1\",\"image\":\"/a/../../etc/x.png\"}").image).toBeUndefined();
    expect(C.reply("{\"id\":1}")).toBeNull();
    expect(C.reply("not json")).toBeNull();
    expect(C.reply("null")).toBeNull();
});

test("highlighting shows the same characters as the plain block, so a click lands where it did", () => {
    const raw = "```python\r\ndef f(x):\r\n\treturn \"<b>\" & 1  # é 😀\r\n```";
    const info = B.classify(raw);
    const text = C.source(info.body);
    const r = spawnSync("python3", ["-I", join(ROOT, "bin/kuwai-render"), "--code"], { input: JSON.stringify({ id: "a", lang: info.lang, text }) + "\n", encoding: "utf8" });
    if (r.status !== 0 && /No module named 'pygments'/.test(r.stderr)) return;
    expect(r.status).toBe(0);
    const out = C.reply(r.stdout.trim());
    expect(out && out.name).toBe("Python");
    expect(C.safe(out && out.html)).toBe(true);
    expect(C.shownText(out ? out.html || "" : "")).toBe(text);
    const plain = B.renderCode(raw);
    expect(plain.map.length).toBe(text.length + 1);
    expect(C.wrap("x")).toBe("<span style=\"white-space:pre-wrap\">x</span>");
});

test("the request lines are one JSON object each", () => {
    const lines = C.requests([{ id: "1", lang: "py", text: "a\nb" }, { id: "2", lang: "", text: "\"q\"" }]).trim().split("\n");
    expect(lines.map(l => JSON.parse(l))).toEqual([{ id: "1", lang: "py", text: "a\nb" }, { id: "2", lang: "", text: "\"q\"" }]);
});
