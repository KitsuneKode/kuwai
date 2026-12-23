import { expect, test } from "bun:test";
import { mkdtempSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { Glob } from "bun";
import { CALM, HOLD, HOLD_TOO } from "../helpers/commandRisks.mjs";

const root = new URL("../../shell/", import.meta.url).pathname;
const files = [...new Glob("**/*.mjs").scanSync(root)].filter(f => !f.endsWith(".test.mjs")).sort();
const qml = Bun.which("qml6");

const MISSING = ["allSettled", "any", "at", "difference", "finally", "findLast", "findLastIndex", "flat", "flatMap", "fromEntries", "getOrInsert", "groupBy", "hasOwn",
    "intersection", "matchAll", "replaceAll", "toReversed", "toSorted", "toSpliced", "trimEnd", "trimLeft", "trimRight", "trimStart", "union", "with", "withResolvers"];
const OURS = new Set(["Bowl.at", "usage.at"]);
const strange = new RegExp(`([\\w\\])]*)\\s*\\??\\.(${MISSING.join("|")})\\(`, "g");

test("nothing in the shell uses what Bun has and Qt's engine hasn't", () => {
    const all = [...files, ...new Glob("**/*.qml").scanSync(root)];
    const found = all.flatMap(f => {
        const src = readFileSync(root + f, "utf8").replace(/^\s*(?:\/\/|\*).*$/gm, "");
        const calls = [...src.matchAll(strange)].map(m => m[1] + "." + m[2]).filter(c => !OURS.has(c));
        const words = src.match(/\(\?<[=!]|String\.raw`|\bstructuredClone\(|\bnew Intl\b|\bnew WeakRef\b|\bqueueMicrotask\(/g) || [];
        return [...calls, ...words].map(c => `${f}: ${c}`);
    });
    expect(found).toEqual([]);
});

test.skipIf(!qml)("the list of what Qt's engine lacks is the engine's own", async () => {
    const dir = mkdtempSync(join(tmpdir(), "qt-"));
    try {
        writeFileSync(join(dir, "t.qml"), `import QtQml
QtObject {
    property Timer later: Timer { interval: 1; running: true; onTriggered: {
        const all = [String, Array, Object, Promise, Map, Set, RegExp, Math, Number];
        console.log("OUT" + JSON.stringify(all.map(o => Object.getOwnPropertyNames(o).concat(o.prototype ? Object.getOwnPropertyNames(o.prototype) : []))));
        Qt.quit();
    } }
}`);
        const p = Bun.spawn([String(qml), join(dir, "t.qml")], { stderr: "pipe", stdout: "ignore", timeout: 20000,
            env: { PATH: "/usr/bin:/bin", HOME: dir, XDG_RUNTIME_DIR: dir, LANG: "C.UTF-8", QT_QPA_PLATFORM: "offscreen", QT_FORCE_STDERR_LOGGING: "1" } });
        const has = new Set(JSON.parse(/OUT(.*)/.exec(await new Response(p.stderr).text())?.[1] || "[]").flat());
        expect(has.has("trim")).toBe(true);
        expect(MISSING.filter(n => has.has(n))).toEqual([]);
    } finally { rmSync(dir, { recursive: true, force: true }); }
}, 25000);

test.skipIf(!qml)("approvals and the live answer read the same in Qt's own engine", async () => {
    const dir = mkdtempSync(join(tmpdir(), "qt-"));
    try {
        const run = async (/** @type {string} */ expr) => {
            writeFileSync(join(dir, "t.qml"), `import QtQml
import ${JSON.stringify(root + "services/approvals.mjs")} as Ap
import ${JSON.stringify(root + "services/ai/turn.mjs")} as Turn
import ${JSON.stringify(root + "services/drives.mjs")} as Drives
import ${JSON.stringify(root + "services/computers.mjs")} as Computers
import ${JSON.stringify(root + "services/notifPrivacy.mjs")} as Privacy
import ${JSON.stringify(root + "services/meeting.mjs")} as Meeting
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
        expect(await run(`[Drives.usb([{ path: "/dev/sda", type: "disk", tran: "usb", hotplug: true, children: [{ path: "/dev/sda1", label: "PHOTOS", mountpoints: ["/x"] }] }], String)[0].mounted,
            Privacy.glance("one two three", 5), Meeting.oneLine("one two three", 5)]`)).toEqual([true, "one…", "one…"]);
        expect(await run(`[Computers.capsules({ computers: { studio: { link: "lost" } }, events: [] }, {}, { now: 1, after: 10, hide: false })[0].badge,
            Computers.actions([{ name: "studio" }], String, String).length, Computers.parseList('[{"name":"a"}]')[0].up]`)).toEqual(["Reconnecting", 2, null]);
    } finally { rmSync(dir, { recursive: true, force: true }); }
}, 25000);

test.skipIf(!qml)("every module loads in Qt's own engine", async () => {
    const dir = mkdtempSync(join(tmpdir(), "qt-"));
    try {
        const named = files.map((f, i) => ({ f, as: "M" + i, first: /^export (?:async )?(?:function|const|let) (\w+)/m.exec(readFileSync(root + f, "utf8"))?.[1] })).filter(m => m.first);
        writeFileSync(join(dir, "t.qml"), `import QtQml
${named.map(m => `import ${JSON.stringify(root + m.f)} as ${m.as}`).join("\n")}
QtObject {
    property Timer later: Timer { interval: 1; running: true; onTriggered: {
        const bad = [];
        ${named.map(m => `try { if (${m.as}.${m.first} === undefined) bad.push(${JSON.stringify(m.f)}); } catch (e) { bad.push(${JSON.stringify(m.f)} + ": " + e); }`).join("\n        ")}
        console.log("OUT" + JSON.stringify(bad));
        Qt.quit();
    } }
}`);
        const p = Bun.spawn([String(qml), join(dir, "t.qml")], { stderr: "pipe", stdout: "ignore", timeout: 20000,
            env: { PATH: "/usr/bin:/bin", HOME: dir, XDG_RUNTIME_DIR: dir, LANG: "C.UTF-8", QT_QPA_PLATFORM: "offscreen", QT_FORCE_STDERR_LOGGING: "1" } });
        const said = await new Response(p.stderr).text();
        expect(JSON.parse(/OUT(.*)/.exec(said)?.[1] || JSON.stringify(said))).toEqual([]);
    } finally { rmSync(dir, { recursive: true, force: true }); }
}, 25000);

test("no property is named on<X> beside a property x: QML reads it as x's handler and the value is lost", () => {
    const bad = [];
    const repo = new URL("../../", import.meta.url).pathname;
    for (const f of new Glob("{shell,shell-auth}/**/*.qml").scanSync(repo)) {
        const names = new Set([...readFileSync(repo + f, "utf8").matchAll(/\b(?:property\s+[\w.<>]+|signal)\s+(\w+)/g)].map(m => m[1]));
        for (const n of names) if (/^on[A-Z]/.test(n) && names.has(n[2].toLowerCase() + n.slice(3))) bad.push(f + " " + n);
    }
    expect(bad).toEqual([]);
});
