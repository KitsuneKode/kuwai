import { expect, test } from "bun:test";
import { readFileSync } from "node:fs";
import { execSync } from "node:child_process";
import { join } from "node:path";
import { blankCode } from "../helpers/qmlsource.mjs";

const ROOT = join(import.meta.dir, "..", "..");
const CARET_IS_THE_RING = /^(TextInput|LineInput|TextField|TextEdit|TextArea)$/;

function objectAround(code, at) {
    let depth = 0;
    let start = -1;
    for (let p = at - 1; p >= 0; p--) {
        if (code[p] === "}") depth++;
        else if (code[p] === "{") {
            if (depth === 0) { start = p; break; }
            depth--;
        }
    }
    let end = code.length;
    for (let p = start, d = 0; p < code.length; p++) {
        if (code[p] === "{") d++;
        else if (code[p] === "}" && --d === 0) { end = p; break; }
    }
    const type = (code.slice(0, start).match(/([A-Za-z_][\w.]*)\s*$/) || [])[1] || "";
    return { type, body: code.slice(start + 1, end) };
}

function directText(body) {
    let depth = 0;
    let out = "";
    for (const c of body) {
        if (c === "}") depth--;
        if (depth === 0) out += c;
        if (c === "{") depth++;
    }
    return out;
}

const ownRing = new Set(execSync("git ls-files 'shell/*.qml'", { cwd: ROOT, encoding: "utf8" }).split("\n").filter(Boolean)
    .filter(f => /\bFocusRing\s*\{[^}]*\bcursor\s*:[^}]*\bkeyFocus\b/.test(readFileSync(join(ROOT, f), "utf8")))
    .map(f => f.split("/").pop().replace(".qml", "")));

export function ringless(source) {
    const code = blankCode(source);
    const missing = [];
    for (const m of code.matchAll(/\bactiveFocusOnTab\s*:\s*([^;\n]+)/g)) {
        if (/^\s*false\s*$/.test(m[1])) continue;
        const { type, body } = objectAround(code, m.index);
        if (CARET_IS_THE_RING.test(type.split(".").pop())) continue;
        const direct = directText(body);
        if (/\bFocusRing\s*\{/.test(direct)) continue;
        if (/\bonActiveFocusChanged\s*:\s*if \(activeFocus\) enter\(\)/.test(direct)) continue;
        if (/\bFluidHighlight\s*\{[^}]*\bring\s*:/.test(body)) continue;
        if (ownRing.has(type)) continue;
        const id = (direct.match(/\bid\s*:\s*(\w+)/) || [])[1];
        if (id && new RegExp(`\\bFocusRing\\s*\\{[^}]*\\bfocusOf\\s*:\\s*${id}\\b`).test(body)) continue;
        missing.push({ type, line: code.slice(0, m.index).split("\n").length });
    }
    return missing;
}

test("every control Tab reaches draws the focus ring", () => {
    const files = execSync("git ls-files 'shell/*.qml' 'shell/**/*.qml'", { cwd: ROOT, encoding: "utf8" })
        .split("\n").filter(Boolean);
    const bad = [];
    for (const f of files)
        for (const m of ringless(readFileSync(join(ROOT, f), "utf8")))
            bad.push(`${f}:${m.line} ${m.type} takes Tab focus without a FocusRing`);
    expect(bad).toEqual([]);
});

test("the ring may sit on a part that names the focused control", () => {
    expect(ringless("Grid {\n    id: days\n    activeFocusOnTab: true\n    Item { Rectangle { FocusRing { focusOf: days } } }\n}")).toEqual([]);
    expect(ringless("Grid {\n    id: days\n    activeFocusOnTab: true\n    Item { Rectangle { FocusRing { focusOf: other } } }\n}").length).toBe(1);
    expect(ringless("Rectangle {\n    activeFocusOnTab: true\n    // FocusRing {}\n}").length).toBe(1);
    expect(ringless("Rectangle {\n    activeFocusOnTab: true\n    FocusRing {}\n}")).toEqual([]);
    expect(ringless("TextInput {\n    activeFocusOnTab: true\n}")).toEqual([]);
    expect(ringless("Rectangle {\n    activeFocusOnTab: false\n}")).toEqual([]);
});
