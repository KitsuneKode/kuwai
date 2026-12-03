import { describe, expect, test } from "bun:test";
import { readFileSync, readdirSync, statSync } from "node:fs";
import { join, relative } from "node:path";

const ROOT = new URL("../../", import.meta.url).pathname;
const qml = [];
(function walk(dir) {
    for (const name of readdirSync(dir)) {
        const p = join(dir, name);
        if (statSync(p).isDirectory()) walk(p);
        else if (name.endsWith(".qml")) qml.push(p);
    }
})(join(ROOT, "shell"));

const bare = (line) => line.replace(/"(?:[^"\\]|\\.)*"|'(?:[^'\\]|\\.)*'/g, '""').replace(/\/\/.*$/, "");

function ownProperties(lines, at, col = 0) {
    const text = lines.map(bare).join("\n");
    const pos = lines.slice(0, at).reduce((n, l) => n + bare(l).length + 1, 0) + col;
    let depth = 0, open = -1;
    for (let c = pos - 1; c >= 0; c--) {
        if (text[c] === "}") depth++;
        else if (text[c] === "{") { if (depth === 0) { open = c; break; } depth--; }
    }
    let own = text.slice(text.lastIndexOf("\n", open) + 1, open + 1);
    depth = 1;
    for (let c = open + 1; c < text.length && depth > 0; c++) {
        if (text[c] === "{") depth++;
        else if (text[c] === "}") depth--;
        else if (depth === 1) own += text[c];
    }
    return own;
}

function blockOf(lines, at) {
    let depth = 0;
    const own = [];
    for (let i = at; i >= 0; i--) {
        const l = bare(lines[i]);
        own.unshift(l);
        for (let c = l.length - 1; c >= 0; c--) {
            if (l[c] === "}") depth++;
            else if (l[c] === "{") { if (depth === 0) return own.join("\n") + "\n" + lines.slice(at + 1, at + 12).map(bare).join("\n"); depth--; }
        }
    }
    return own.join("\n");
}

function roughLayers(source) {
    const lines = source.split("\n");
    const out = [];
    lines.forEach((raw, i) => {
        const l = bare(raw);
        const declared = l.match(/(?:^|[\s;{])layer\.enabled\s*:\s*([^;]+)/);
        if (declared && declared[1].trim() !== "false" && !/layer\.smooth\s*:\s*true\b/.test(ownProperties(lines, i, declared.index)))
            out.push({ line: i + 1, why: "layer without layer.smooth: true", text: raw.trim() });
        const assigned = l.match(/([\w.]+)\.layer\.enabled\s*=\s*([^;]+)/);
        if (assigned && assigned[2].trim() !== "false") {
            const smooth = new RegExp(assigned[1].replace(/\./g, "\\.") + String.raw`\.layer\.smooth\s*=\s*true\b`);
            if (!smooth.test(blockOf(lines, i))) out.push({ line: i + 1, why: "layer without layer.smooth = true", text: raw.trim() });
        }
        if (/\blayer\.textureSize\b/.test(l)) out.push({ line: i + 1, why: "a scaled layer texture", text: raw.trim() });
        const rough = l.match(/(?:^|[\s;{])smooth\s*:\s*false\b/);
        if (rough && /ShaderEffectSource/.test(ownProperties(lines, i, rough.index).split("\n")[0]))
            out.push({ line: i + 1, why: "an unsmoothed texture", text: raw.trim() });
    });
    return out;
}

describe("rule 9: text and numbers are never pixelated", () => {
    test("a planted layer without smoothing is caught", () => {
        const planted = [
            "Item {\n    Label { text: n }\n    layer.enabled: true\n    layer.effect: MultiEffect { blurEnabled: true }\n}",
            "Item {\n    layer.enabled: shown; layer.effect: MultiEffect {}\n}",
            "Item {\n    layer.enabled: true\n    layer.smooth: false\n}",
            "Item {\n    layer.enabled: true\n    Item { layer.smooth: true }\n}",
            "Item {\n    function on() {\n        list.layer.enabled = true;\n        list.layer.effect = fx;\n    }\n}",
            "Item {\n    layer.enabled: true; layer.smooth: true\n    layer.textureSize: Qt.size(64, 16)\n}",
            "ShaderEffectSource {\n    sourceItem: digits\n    smooth: false\n}",
        ];
        for (const p of planted) expect([p, roughLayers(p).length > 0]).toEqual([p, true]);
    });

    test("smoothed and disabled layers pass", () => {
        const fine = [
            "Item {\n    layer.enabled: true\n    layer.smooth: true\n    layer.effect: MultiEffect {}\n}",
            "Item {\n    layer.enabled: true; layer.samples: 4; layer.smooth: true\n}",
            "Item {\n    layer.enabled: false\n}",
            "Item {\n    layer.enabled: k < 1\n    Rectangle { color: \"red\" }\n    layer.smooth: true\n}",
            "Item {\n    function on() {\n        list.layer.enabled = true;\n        list.layer.smooth = true;\n    }\n    function off() { list.layer.enabled = false; }\n}",
            "ShaderEffectSource {\n    sourceItem: digits\n    live: false\n}",
        ];
        for (const p of fine) expect([p, roughLayers(p)]).toEqual([p, []]);
    });

    test("found the shell's layers", () => {
        const layered = qml.filter((p) => /layer\.enabled/.test(readFileSync(p, "utf8")));
        expect(layered.length).toBeGreaterThanOrEqual(10);
    });

    test("every layer in the shell samples smoothly", () => {
        const hits = qml.flatMap((p) => roughLayers(readFileSync(p, "utf8")).map((h) => `${relative(ROOT, p)}:${h.line} ${h.why}: ${h.text}`));
        expect(hits).toEqual([]);
    });
});
