import { expect, test } from "bun:test";
import { mkdtempSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { Glob } from "bun";
import { CALM, HOLD, HOLD_TOO } from "../helpers/commandRisks.mjs";

const root = new URL("../../shell/", import.meta.url).pathname;
const files = [...new Glob("**/*.mjs").scanSync(root)].filter(f => !f.endsWith(".test.mjs")).sort();
const qml = Bun.which("qml6");

test("nothing in the shell uses what Bun has and Qt's engine hasn't", () => {
    const all = [...files, ...new Glob("**/*.qml").scanSync(root)];
    expect(all.filter(f => /\(\?<[=!]|\.matchAll\(|String\.raw`/.test(readFileSync(root + f, "utf8")))).toEqual([]);
});

test.skipIf(!qml)("approvals and the live answer read the same in Qt's own engine", async () => {
    const dir = mkdtempSync(join(tmpdir(), "qt-"));
    try {
        const run = async (/** @type {string} */ expr) => {
            writeFileSync(join(dir, "t.qml"), `import QtQml
import ${JSON.stringify(root + "services/approvals.mjs")} as Ap
import ${JSON.stringify(root + "services/ai/turn.mjs")} as Turn
QtObject {
    property Timer later: Timer { interval: 1; running: true; onTriggered: {
        try { console.log("OUT" + JSON.stringify(${expr})); } catch (e) { console.log("OUT" + JSON.stringify(String(e))); }
        Qt.quit();
    } }
}`);
            const p = Bun.spawn([String(qml), join(dir, "t.qml")], { stderr: "pipe", stdout: "ignore", timeout: 20000,
                env: { PATH: "/usr/bin:/bin", HOME: dir, XDG_RUNTIME_DIR: dir, LANG: "C.UTF-8", QT_QPA_PLATFORM: "offscreen", QT_FORCE_STDERR_LOGGING: "1" } });
            const said = await new Response(p.stderr).text();
            return JSON.parse(/OUT(.*)/.exec(said)?.[1] || JSON.stringify(said));
        };
        const hold = [...HOLD, ...HOLD_TOO];
        const got = await run(`[${JSON.stringify([...hold, ...CALM])}.filter(c => Ap.risky(c, "run")),
            Ap.parse({ prompt: "ls\\nrm -rf ~ \\u202ex", kind: "command" }).target,
            Turn.liveMarkdown("\\\\\`![x](https://e.example)\\\\\` and \`a\` <b>")]`);
        expect(got).toEqual([hold, "ls ⏎ rm -rf ~ \ufffdx", "\\`[x](https://e.example)\\` and `a` \\<b>"]);
    } finally { rmSync(dir, { recursive: true, force: true }); }
}, 25000);
