import { expect, test } from "bun:test";
import { readFileSync } from "node:fs";
import { execSync } from "node:child_process";
import { join } from "node:path";
import { blankCode } from "../helpers/qmlsource.mjs";
import { LETTERS } from "../../shell/services/keynav.mjs";

const ROOT = join(import.meta.dir, "..", "..");
const files = execSync("git ls-files 'shell/*.qml'", { cwd: ROOT, encoding: "utf8" }).split("\n").filter(Boolean)
    .filter(f => !f.startsWith("shell/modules/lock/"));
const read = f => readFileSync(join(ROOT, f), "utf8");
const PRESSED = /\bAccessible\.role\s*:[^\n]*Accessible\.(Button|CheckBox|RadioButton|PageTab|Link|ListItem|MenuItem|ComboBox|ButtonMenu|ButtonDropDown)\b/;

function around(code, at) {
    let start = at, depth = 0;
    while (start-- > 0) {
        if (code[start] === "}") depth++;
        else if (code[start] === "{" && depth-- === 0) break;
    }
    let own = "";
    for (let p = start + 1, d = 0; p < code.length; p++) {
        if (code[p] === "}" && d-- === 0) break;
        if (d === 0) own += code[p];
        if (code[p] === "{") d++;
    }
    return own;
}

export function unpressable(source) {
    const code = blankCode(source), out = [];
    for (const m of code.matchAll(/\bactiveFocusOnTab\s*:\s*([^;\n]+)/g)) {
        if (m[1].trim() === "false") continue;
        const own = around(code, m.index);
        if (PRESSED.test(own) && !/\bAccessible\.onPressAction\s*:/.test(own)) out.push(code.slice(0, m.index).split("\n").length);
    }
    return out;
}

test("every control Tab reaches that says it can be pressed answers Enter and Space through its press action", () => {
    expect(unpressable("Item {\n    activeFocusOnTab: true\n    Accessible.role: Accessible.Button\n}")).toEqual([2]);
    expect(unpressable("Item {\n    activeFocusOnTab: true\n    Accessible.role: Accessible.Button\n    Accessible.onPressAction: go()\n}")).toEqual([]);
    expect(files.flatMap(f => unpressable(read(f)).map(line => `${f}:${line}`))).toEqual([]);
});

test("a letter a surface answers to means the same on every surface", () => {
    const seen = files.flatMap(f => [...read(f).matchAll(/\{ k: "(.)", t: "([^"]+)", run:/g)].map(m => ({ f, k: m[1], t: m[2] })));
    expect(seen.length).toBeGreaterThan(3);
    for (const l of seen) expect(`${l.f} ${l.k} ${l.t}`).toBe(`${l.f} ${l.k} ${LETTERS[l.k.toLowerCase()]}`);
});

test("Enter and Space are spelled out by hand in no more places than now", () => {
    const by = files.flatMap(f => (blankCode(read(f)).match(/Key_Space\b[^\n]*Key_(Return|Enter)\b|Key_(Return|Enter)\b[^\n]*Key_Space\b/g) || []).map(() => f));
    expect(by.length).toBeLessThanOrEqual(12);
});
