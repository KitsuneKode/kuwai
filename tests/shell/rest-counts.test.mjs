import { describe, expect, test } from "bun:test";
import { readFileSync } from "node:fs";
import { join } from "node:path";

const ROOT = new URL("../../", import.meta.url).pathname;

const RESTING = [
    "shell/modules/island/IslandRest.qml",
    "shell/modules/island/IslandSplit.qml",
    "shell/modules/island/IslandStatus.qml",
    "shell/modules/island/IslandClock.qml",
    "shell/modules/island/IslandGlance.qml",
    "shell/modules/island/Capsules.qml",
    "shell/modules/island/AgentStack.qml",
    "shell/modules/island/AgentMark.qml",
    "shell/modules/island/MarkStack.qml",
    "shell/modules/island/SysMarks.qml",
    "shell/modules/island/HiddenBud.qml",
    "shell/modules/island/MeetingMark.qml",
    "shell/modules/island/DictationMark.qml",
    "shell/modules/island/DictationSatellite.qml",
    "shell/modules/island/GlyphSlot.qml",
    "shell/modules/island/islandCarousel.mjs",
];

const PLUS_COUNT = [
    /["']\+["']\s*\+/,
    /["']\+\s*%\d/,
    /`\+\$\{/,
    /qsTr\(\s*["']\+/,
];
const POSITION = [
    /\+\s*1\s*\)\s*\+\s*["']\s*(\/|of)\s*["']/,
    /["']%\d\s*\/\s*%\d["']/,
    /\$\{[^}]*\}\s*\/\s*\$\{[^}]*(length|count|total)[^}]*\}/,
    /\+\s*["']\s*\/\s*["']\s*\+\s*[\w.]+\.(length|count)\b/,
];
const OFF_REST = [/\bTip\s*\{/, /\bAccessible\.\w+/, /\bconsole\./, /\bfooter\w*Label\b/];

const strip = (line) => line.replace(/^\s*\/\/.*$/, "").replace(/\s\/\/\s.*$/, "");

function restCounts(source, file = "<planted>") {
    const statements = [];
    source.split("\n").forEach((raw, i) => {
        const line = strip(raw);
        const last = statements[statements.length - 1];
        if (last && /^\s*([?:+]|&&|\|\|)/.test(line)) last.text += " " + line.trim();
        else statements.push({ line: i + 1, text: line.trim() });
    });
    const out = [];
    for (const { line, text } of statements) {
        if (!text || OFF_REST.some((r) => r.test(text))) continue;
        const kind = PLUS_COUNT.some((r) => r.test(text)) ? "+N" : POSITION.some((r) => r.test(text)) ? "n/m" : "";
        if (kind) out.push({ file, line, kind, text });
    }
    return out;
}

const KNOWN = [
    ["shell/modules/island/AgentStack.qml", 'text: "+" + stack.marks.more'],
    ["shell/modules/island/IslandRest.qml", 'text: hintBox.apps.length ? "+" + (hintBox.apps.length - 2) : "empty"'],
    ["shell/modules/island/DictationMark.qml", 'text: "+" + DictationLive.queued'],
];

const found = RESTING.flatMap((f) => restCounts(readFileSync(join(ROOT, f), "utf8"), f));
const known = (h) => KNOWN.some(([f, t]) => f === h.file && h.text === t);

describe("rule 1 and 2: resting island surfaces carry no counts", () => {
    test("a planted '+N' is caught in every way it is built", () => {
        const planted = [
            'Label { text: "+" + hidden.length }',
            "Label { text: '+' + n }",
            'Label { text: qsTr("+%1").arg(n) }',
            'Label { text: "+%1".arg(n) }',
            "const word = `+${more}`;",
        ];
        for (const p of planted) expect(restCounts(p).map((h) => h.kind)).toEqual(["+N"]);
    });

    test("a planted position counter is caught in every way it is built", () => {
        const planted = [
            'Label { text: (index + 1) + "/" + list.length }',
            'Label { text: (at + 1) + " of " + list.length }',
            'Label { text: qsTr("%1/%2").arg(i + 1).arg(n) }',
            "const pos = `${i + 1}/${rows.length}`;",
            'Label { text: shown + "/" + rows.count }',
        ];
        for (const p of planted) expect(restCounts(p).map((h) => h.kind)).toEqual(["n/m"]);
    });

    test("hover text, screen-reader names, comments and real arithmetic pass", () => {
        const fine = [
            'Tip { text: "+" + n + " more"; shown: hover.hovered }',
            'Accessible.name: (i + 1) + " of " + n',
            '// "+" + n would be a count',
            "readonly property string footerLabel: more > 0 ? \"+\" + more + \" more\" : \"\"",
            "width: a + 1 + b",
            'readonly property string footerLabel: isSys ? "Open System"\n    : more > 0 ? ("+" + more + " more")\n    : ""',
            'source: dir + "/" + name + ".svg"',
        ];
        for (const p of fine) expect(restCounts(p)).toEqual([]);
    });

    test("the scan reads every resting surface", () => {
        for (const f of RESTING) expect(readFileSync(join(ROOT, f), "utf8").length).toBeGreaterThan(0);
    });

    test("no new count on a resting surface", () => {
        expect(found.filter((h) => !known(h)).map((h) => `${h.file}:${h.line} ${h.kind}: ${h.text}`)).toEqual([]);
    });

    test("every known offender is still there (fixed ones leave the list)", () => {
        const gone = KNOWN.filter(([f, t]) => !found.some((h) => h.file === f && h.text === t));
        expect(gone).toEqual([]);
    });
});
