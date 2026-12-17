import { expect, test } from "bun:test";
import { readFileSync } from "node:fs";
import * as OcrText from "../../shell/modules/clipboard/ocrText.mjs";
import * as ClipState from "../../shell/services/clipstate.mjs";
import { functions } from "../helpers/qml.mjs";

const dir = "shell/modules/clipboard/";
const look = readFileSync(new URL("../../" + dir + "QuickLook.qml", import.meta.url), "utf8");
const service = readFileSync(new URL("../../shell/services/Clipboard.qml", import.meta.url), "utf8");

test("joining lines folds wrapped breaks into spaces and keeps paragraphs", () => {
    expect(OcrText.joinLines("The quick brown\nfox jumps   over\r\n  the dog\n\n\nNext  para\ngraph\n")).toBe("The quick brown fox jumps over the dog\n\nNext para graph");
    expect(OcrText.joinLines("one line")).toBe("one line");
    expect(OcrText.joinLines("\n \n")).toBe("");
    expect(OcrText.joinLines("")).toBe("");
});

test("find matches every occurrence case-insensitively and literally", () => {
    expect(OcrText.findMatches("Error: error ERROR", "error")).toEqual([{ start: 0, end: 5 }, { start: 7, end: 12 }, { start: 13, end: 18 }]);
    expect(OcrText.findMatches("a.b axb a.b", "a.b")).toEqual([{ start: 0, end: 3 }, { start: 8, end: 11 }]);
    expect(OcrText.findMatches("(x) [y] $z", "[y]")).toEqual([{ start: 4, end: 7 }]);
    expect(OcrText.findMatches("abc", "")).toEqual([]);
    expect(OcrText.findMatches("abc", "  ")).toEqual([]);
    expect(OcrText.findMatches("", "a")).toEqual([]);
    expect(OcrText.findMatches("a".repeat(5000), "a")).toHaveLength(OcrText.MAX_HITS);
});

test("stepping through matches wraps both ways and labels i/N", () => {
    expect(OcrText.stepMatch(-1, 3, 1)).toBe(0);
    expect(OcrText.stepMatch(-1, 3, -1)).toBe(2);
    expect(OcrText.stepMatch(2, 3, 1)).toBe(0);
    expect(OcrText.stepMatch(0, 3, -1)).toBe(2);
    expect(OcrText.stepMatch(5, 3, 1)).toBe(0);
    expect(OcrText.stepMatch(0, 0, 1)).toBe(-1);
    expect(OcrText.matchLabel(0, 3, "x")).toBe("1/3");
    expect(OcrText.matchLabel(-1, 3, "x")).toBe("0/3");
    expect(OcrText.matchLabel(-1, 0, "x")).toBe("No matches");
    expect(OcrText.matchLabel(-1, 0, "")).toBe("");
    expect(OcrText.matchLabel(4, OcrText.MAX_HITS, "a")).toBe("5/999+");
});

test("Live Text only takes a screenshot's own absolute file path", () => {
    expect(OcrText.liveTextPath({ shot: true, path: "/home/u/Pictures/a #1.png" })).toBe("/home/u/Pictures/a #1.png");
    expect(OcrText.liveTextPath({ shot: false, path: "/tmp/a.png" })).toBe("");
    expect(OcrText.liveTextPath({ kind: "image", id: "9" })).toBe("");
    expect(OcrText.liveTextPath({ shot: true, path: "relative.png" })).toBe("");
    expect(OcrText.liveTextPath({ shot: true, path: "--ocr-file=/x" })).toBe("");
    expect(OcrText.liveTextPath({ shot: true, path: "/a/../etc/passwd" })).toBe("");
    expect(OcrText.liveTextPath({ shot: true, path: "/a\nb.png" })).toBe("");
    expect(OcrText.liveTextPath({ shot: true, path: 7 })).toBe("");
    expect(OcrText.liveTextPath(null)).toBe("");
});

test("Live Text is probed once, launched argv-safe through Apps.run, and hidden until reaper offers it", () => {
    const runs = [];
    const probe = { running: false };
    const clip = functions("shell/services/Clipboard.qml", ["probeLiveText", "liveText"], {
        liveTextBin: "", liveTextProbed: false, liveTextProbe: probe, Apps: { run: argv => runs.push(argv) },
    });
    clip.liveText("/shots/a.png");
    expect(runs).toHaveLength(0);
    clip.probeLiveText();
    expect(probe.running).toBe(true);
    probe.running = false;
    clip.probeLiveText();
    expect(probe.running).toBe(false);
    clip.liveTextBin = "/home/u/.local/bin/reaper-overlay";
    clip.liveText("/shots/a $(x).png");
    expect(runs).toEqual([["/home/u/.local/bin/reaper-overlay", "--ocr-select", "/shots/a $(x).png"]]);
    expect(service).toContain(`grep -qaF -- --ocr-select "$p"`);
    expect(look).toContain('visible: ql.liveTextPath !== "" && Clipboard.liveTextBin !== ""');
    expect(look).toContain("onClicked: Clipboard.liveText(ql.liveTextPath)");
});

function fixture(entry) {
    const writes = [], selections = [];
    const panel = { qlOpen: true, mode: "quicklook", searchField: null, touched() {}, focusSearch() {}, say() {}, setMode(m) { panel.mode = m; } };
    const ocrText = {
        selectedText: "",
        select(a, b) { selections.push([a, b]); ocrText.selectedText = ql.shownText.slice(a, b); },
        deselect() { selections.push(null); ocrText.selectedText = ""; },
        positionToRectangle: at => ({ y: at * 10, height: 10 }),
    };
    const findField = { text: "", taken: 0, take() { findField.taken++; } };
    const ql = functions(dir + "QuickLook.qml", ["resetText", "closeText", "copyText", "toggleJoin", "openFind", "closeFind", "stepFind"], {
        panel, entry, OcrText, open: true, masked: false, ocrOpen: true, detecting: false,
        detectedText: "alpha beta\ngamma beta\n\nbeta end", ocrRequest: 0, joinLines: false, finding: false, findQuery: "", findAt: -1,
        ocrView: { contentY: 0, height: 40, contentHeight: 400 }, ocrText, findField, focused: 0, forceActiveFocus() { ql.focused++; },
        rawView: { visible: false }, richView: { visible: false }, editor: { selectedText: "" }, richText: { selectedText: "" },
        Clipboard: { run: (args, input) => writes.push(input) },
    });
    Object.defineProperty(ql, "shownText", { get: () => ql.joinLines ? OcrText.joinLines(ql.detectedText) : ql.detectedText });
    Object.defineProperty(ql, "findHits", { get: () => ql.finding ? OcrText.findMatches(ql.shownText, ql.findQuery) : [] });
    panel.quickLook = ql.ql = ql;
    const Qt = new Proxy({ ControlModifier: 1, ShiftModifier: 2, AltModifier: 4 }, { get: (o, k) => o[k] ?? k });
    const keys = functions(dir + "ClipboardKeys.qml", ["key", "chordOf"], { panel, Qt, ClipState, Nav: { tabCycle: () => 0 } });
    const press = (key, modifiers = 0) => { const event = { key: "Key_" + key, modifiers }; keys.key(event); return event.accepted; };
    return { ql, panel, press, writes, selections, findField };
}

test("J joins and restores the lines, and Copy all copies what is shown", () => {
    const { ql, press, writes } = fixture({ kind: "image", shot: true, path: "/s/a.png" });
    expect(press("J")).toBe(true);
    expect(ql.joinLines).toBe(true);
    expect(ql.shownText).toBe("alpha beta gamma beta\n\nbeta end");
    press("C", 3);
    expect(writes).toEqual(["alpha beta gamma beta\n\nbeta end"]);
    press("J");
    expect(ql.shownText).toBe(ql.detectedText);
    press("J");
    ql.resetText();
    expect(ql.joinLines).toBe(false);
});

test("Ctrl+F finds, Enter and Shift+Enter walk the matches, Esc closes Find before the text pane", () => {
    const { ql, panel, press, selections, findField } = fixture({ kind: "image" });
    expect(press("F", 1)).toBe(true);
    expect(ql.finding).toBe(true);
    expect(findField.taken).toBe(1);
    ql.findQuery = "beta";
    ql.stepFind(1);
    expect(ql.findAt).toBe(0);
    expect(selections.at(-1)).toEqual([6, 10]);
    ql.stepFind(1);
    ql.stepFind(1);
    expect(selections.at(-1)).toEqual([23, 27]);
    expect(ql.ocrView.contentY).toBeGreaterThan(0);
    ql.stepFind(1);
    expect(ql.findAt).toBe(0);
    ql.stepFind(-1);
    expect(ql.findAt).toBe(2);
    expect(press("J")).toBeFalsy();
    expect(ql.joinLines).toBe(false);
    expect(press("Escape")).toBe(true);
    expect(ql.finding).toBe(false);
    expect(ql.findQuery).toBe("");
    expect(selections.at(-1)).toBe(null);
    expect(ql.ocrOpen).toBe(true);
    press("Escape");
    expect(ql.ocrOpen).toBe(false);
    expect(panel.mode).toBe("quicklook");
});

test("a query with no match deselects and the field keys route Enter, Shift+Enter and Esc", () => {
    const { ql, selections } = fixture({ kind: "image" });
    ql.openFind();
    ql.findQuery = "zzz";
    ql.stepFind(1);
    expect(ql.findAt).toBe(-1);
    expect(selections.at(-1)).toBe(null);
    const field = look.split("id: findField")[1].split("\n                }\n                Label")[0];
    expect(field).toContain("ql.stepFind((event.modifiers & Qt.ShiftModifier) ? -1 : 1)");
    expect(field).toContain("ql.closeFind()");
    expect(field).toContain('name: "Find in detected text"');
    expect(look).toContain("text: ql.shownText");
});
