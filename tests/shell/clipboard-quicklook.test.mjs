import { expect, test } from "bun:test";
import { readFileSync } from "node:fs";
import { functions } from "../helpers/qml.mjs";
import * as ClipState from "../../shell/services/clipstate.mjs";

const dir = "shell/modules/clipboard/";
const read = file => readFileSync(new URL("../../" + dir + file + ".qml", import.meta.url), "utf8");
const shelf = read("ClipboardShelf");
const look = read("QuickLook");

test("wheel settle follows the card without scheduling a snap and arrows reclaim the shelf", () => {
    const shown = [], pending = [];
    const rows = ["a", "b", "c"].map(key => ({ key }));
    const panel = functions(dir + "ClipboardPanel.qml", ["followPointer", "move", "retarget", "settleRows"], {
        ClipState, rows, entries: rows, curKey: "a", marked: {}, markedCount: 0, toStart: false,
        pointerSelecting: false, revealed: true, Qt: { callLater: fn => pending.push(fn) },
        listView: { letGo() {}, show: i => shown.push(i) },
    });
    const changed = read("ClipboardPanel").match(/onCurKeyChanged: \{([^}]+)\}/)[1];
    Object.defineProperty(panel, "selKey", {
        get() { return this.curKey; },
        set(key) { this.curKey = key; new Function("panel", "with(panel) {" + changed + "}")(panel); },
    });
    expect(shelf).toContain("if (j >= 0) panel.followPointer(panel.rows[j].key)");
    panel.followPointer("b");
    expect(panel.curKey).toBe("b");
    expect(panel.revealed).toBe(false);
    expect(pending).toHaveLength(0);
    for (const step of [1, -1]) {
        panel.move(step);
        for (const fn of new Set(pending.splice(0))) fn();
    }
    expect(shown).toEqual([2, 1]);
});

test("both menu anchors unregister only their own instances", () => {
    for (const id of ["type", "actions"]) {
        expect(shelf).toContain(`Component.onCompleted: panel.${id}Button = ${id}Btn`);
        expect(shelf).toContain(`if (panel.${id}Button === ${id}Btn) panel.${id}Button = null`);
    }
});

function fixture(entry) {
    const writes = [], requests = [], messages = [];
    const Clipboard = {
        run: (args, input) => writes.push([args, input]),
        ocr: (item, done) => requests.push({ item, done }),
        probes: 0,
        probeLiveText() { Clipboard.probes++; },
    };
    const panel = functions(dir + "ClipboardPanel.qml", ["run"], {
        entry, shots: !!entry.shot, dictation: false, mode: "browse", qlOpen: false,
        openQuickLook() { panel.qlOpen = true; panel.mode = "quicklook"; return true; },
        setMode(mode) { panel.mode = mode; },
        focusSearch() {}, touched() {}, searchField: null, say: msg => messages.push(msg),
    });
    const ql = functions(dir + "QuickLook.qml", ["detectText", "resetText", "closeText", "copyText"], {
        panel, entry, Clipboard, open: true, masked: false, ocrOpen: false, detecting: false,
        detectedText: "", ocrRequest: 0, ocrView: {}, finding: false, liveTextPath: entry.shot ? entry.path || "" : "", ocrText: { selectedText: "" },
        rawView: { visible: true }, richView: { visible: false },
        editor: { selectedText: "" }, richText: { selectedText: "" },
    });
    Object.defineProperty(ql, "shownText", { get: () => ql.detectedText });
    panel.quickLook = ql.ql = ql;
    const Qt = new Proxy({ ControlModifier: 1, ShiftModifier: 2, AltModifier: 4 }, {
        get: (object, key) => object[key] ?? key,
    });
    const keys = functions(dir + "ClipboardKeys.qml", ["key", "chordOf"], { panel, Qt, ClipState });
    function press(key, modifiers = 1) {
        const event = { key: "Key_" + key, modifiers };
        keys.key(event);
        expect(event.accepted).toBe(true);
    }
    return { panel, ql, press, writes, requests, messages, Clipboard };
}

test("Ctrl+C copies only visible raw, edited or rendered text, preserving whitespace", () => {
    const { panel, ql, press, writes, messages } = fixture({ kind: "text" });
    panel.openQuickLook();
    ql.editor.selectedText = "  one\ntwo ";
    press("C");
    panel.mode = "edit";
    ql.editor.selectedText = "edited";
    press("C");
    panel.mode = "quicklook";
    ql.richView.visible = true;
    ql.rawView.visible = false;
    ql.richText.selectedText = "plain";
    press("C");
    ql.richText.selectedText = "";
    press("C");
    expect(writes).toEqual(["  one\ntwo ", "edited", "plain"].map(s => [["copy-text", "-"], s]));
    expect(messages).toEqual(Array(3).fill("Copied selection"));
    expect(look).not.toContain("onDoubleTapped");
    expect(look).toContain('text: "Edit"');
});

test("indexed screenshot opens instantly, selection and all are explicit, Esc backs out one level", () => {
    const entry = { kind: "image", shot: true, ocr: "first\nsecond" };
    const { panel, ql, press, requests, writes } = fixture(entry);
    press("O");
    expect(panel.mode).toBe("quicklook");
    expect(ql.ocrOpen).toBe(true);
    expect(ql.detectedText).toBe(entry.ocr);
    expect(requests).toHaveLength(0);
    press("C");
    expect(writes).toHaveLength(0);
    ql.ocrText.selectedText = "second";
    press("C");
    press("C", 3);
    expect(writes).toEqual([[["copy-text", "-"], "second"], [["copy-text", "-"], entry.ocr]]);
    press("Escape", 0);
    expect(ql.ocrOpen).toBe(false);
    expect(ql.detectedText).toBe("");
    expect(panel.mode).toBe("quicklook");
    press("Escape", 0);
    expect(panel.mode).toBe("browse");
});

for (const entry of [{ kind: "image", id: "9" }, { kind: "image", shot: true, path: "/shots/a #1.png", ocr: "" }]) {
    test(`OCR for ${entry.path || entry.id} ignores stale replies and never auto-copies`, () => {
        const { ql, requests, press, writes, Clipboard } = fixture(entry);
        press("O");
        expect(Clipboard.probes).toBe(entry.shot ? 1 : 0);
        expect(ql.detecting).toBe(true);
        press("C", 3);
        press("Escape", 0);
        press("O");
        requests[0].done("old");
        expect(ql.detecting).toBe(true);
        expect(ql.detectedText).toBe("");
        requests[1].done("fresh");
        expect(ql.detecting).toBe(false);
        expect(ql.detectedText).toBe("fresh");
        expect(writes).toHaveLength(0);
        const commands = [];
        const service = functions("shell/services/Clipboard.qml", ["ocr"], {
            Paths: { bin: "/bin" }, ref: e => e.id, capture: args => commands.push(args), captureCommand: args => commands.push(args),
        });
        service.ocr(requests[0].item, () => {});
        expect(commands).toEqual([entry.shot ? ["/bin/kuwai-ocr", entry.path] : ["ocr", entry.id]]);
    });
}

test("Quick Look fits images and routes all three selectable views through panel shortcuts", () => {
    expect(look).not.toContain("Image.PreserveAspectCrop");
    for (const id of ["editor", "richText", "ocrText"]) {
        const block = look.split("id: " + id)[1].split("\n            }")[0];
        expect(block).toContain("selectByMouse: true");
        expect(block).toContain("ql.panel.searchKeys");
        if (id !== "richText") expect(block).toContain("textFormat: Text.PlainText");
    }
    expect(look).toContain('enabled: ocrText.selectedText !== ""');
    expect(look).toContain("onClicked: ql.copyText(false)");
    expect(look).toContain("onClicked: ql.copyText(true)");
    expect(look).toContain("onClicked: ql.closeText()");
});
