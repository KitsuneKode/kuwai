import { describe, expect, test } from "bun:test";
import { functions } from "../helpers/qml.mjs";
import * as LK from "../../shell/modules/island/launcher/launcherKeys.mjs";
import * as Modes from "../../shell/modules/island/launcherModes.mjs";
import { indexOf, matchScore, searchIndex } from "../../shell/services/shortcutMeta.mjs";

const HANDS = "shell/modules/island/launcher/LauncherHands.qml";
const app = { kind: "app", name: "Zen", entry: { id: "zen", name: "Zen" } };
const bind = { kind: "bind", name: "Screenshot", text: "Screenshot", aid: "SUPER+P" };
const quit = { kind: "bind", name: "Quit Hyprland", text: "Quit Hyprland", aid: "SUPER+SHIFT+Q" };

describe("what a result is called", () => {
    test("targets survive the round trip, and only for things that can be opened again", () => {
        expect([app, { kind: "action", action: { name: "Stop", was: "Pomodoro" } }, { kind: "setting", page: "sound" }, bind].map(LK.targetOf))
            .toEqual(["app:zen", "action:Pomodoro", "setting:sound", "bind:SUPER+P"]);
        expect([null, { kind: "file" }, { kind: "app" }, { ...bind, fixed: true }].map(LK.targetOf)).toEqual(["", "", "", ""]);
        expect(LK.splitTarget("bind:SUPER+CODE:12")).toEqual({ kind: "bind", id: "SUPER+CODE:12" });
        expect(LK.splitTarget("sh:rm")).toEqual({ kind: "", id: "" });
    });
    test("copying never takes a vault secret", () => {
        expect(LK.copyOf({ kind: "vault", name: "Bank" }).text).toBe("");
        expect(LK.copyOf({ kind: "file", name: "a", path: "/x/a" })).toEqual({ text: "/x/a", what: "path" });
        expect(LK.copyOf({ kind: "calc", name: "1,234,567.5" }).text).toBe("1234567.5");
        expect(LK.copyOf(app)).toEqual({ text: "Zen", what: "name" });
    });
});

describe("aliases", () => {
    test("one alias opens one thing, one thing has one alias", () => {
        let list = LK.withAlias([], "app:zen", "  WW ");
        expect(LK.aliasesOf(list)).toEqual([{ alias: "ww", target: "app:zen" }]);
        list = LK.withAlias(list, "action:Notes", "ww");
        expect(LK.aliasesOf(list)).toEqual([{ alias: "ww", target: "action:Notes" }]);
        expect(LK.withAlias(list, "action:Notes", "")).toEqual([]);
    });
    test("an alias can't hide a mode, and junk in the file is ignored", () => {
        for (const word of ["=", ">x", "todo", "f x", "/etc", "pw", ":a"]) expect(LK.aliasFault(word)).not.toBe("");
        expect(LK.aliasFault("a".repeat(25))).toContain("24");
        for (const word of ["", "w", "my notes", "é"]) expect(LK.aliasFault(word)).toBe("");
        expect(LK.aliasesOf(["nothing", "\tapp:x", "a\tsh:rm", null])).toEqual([]);
    });
});

describe("getting around", () => {
    const rows = ["header", "app", "app", "header", "bind", "header", "file"].map(kind => ({ kind }));
    test("sections, both ways and round the ends", () => {
        expect([1, 2, 4, 6].map(i => LK.sectionFrom(rows, i, 1))).toEqual([4, 4, 6, 1]);
        expect([1, 2, 4, 6].map(i => LK.sectionFrom(rows, i, -1))).toEqual([6, 1, 1, 4]);
        expect(LK.sectionFrom([], 0, 1)).toBe(0);
    });
    test("searches are remembered once, never a password lookup", () => {
        expect(LK.remembered(["b", "a"], "a")).toEqual(["b", "a"]);
        expect(LK.remembered(["bb", "aa"], "aa")).toEqual(["aa", "bb"]);
        expect(LK.remembered([], "pw bank")).toEqual([]);
        expect(LK.remembered(Array.from({ length: 30 }, (_, i) => "q" + i), "new")).toHaveLength(LK.HISTORY);
    });
    test("the number row works whatever the layout types", () => {
        expect(LK.digitOf(0x21, 10)).toBe(1);
        expect(LK.digitOf(0, 19)).toBe(0);
        expect(LK.digitOf(0x35)).toBe(5);
        expect(LK.digitOf(0x41, 38)).toBe(-1);
    });
    test("held Alt says what it does; a chord is told from words", () => {
        expect(Modes.hints({ query: "f", held: true })[0]).toEqual(["1–9", "Open that one"]);
        expect(["super+shift+p", "ctrl + t", "super p"].map(Modes.isChord)).toEqual([true, true, true]);
        expect(["", "c++", "1+1", "sound", "super"].map(Modes.isChord)).toEqual([false, false, false, false, false]);
    });
});

describe("shortcuts by name and by keys", () => {
    const list = [
        { text: "Close window", group: "Windows", keys: "SUPER + Q", aid: "SUPER+Q" },
        { text: "Close window", group: "Windows", keys: "ALT + F4", aid: "ALT+F4" },
        { text: "Screenshot", group: "Capture", keys: "SUPER + P", aid: "SUPER+P" }
    ];
    test("one action under two chords is one result that answers to both", () => {
        const index = indexOf(list);
        expect(index).toHaveLength(2);
        for (const q of ["super+q", "alt+f4"]) expect(searchIndex(index, q).map(x => x.e.text)).toEqual(["Close window"]);
        expect(searchIndex(index, "screenshot")[0].score).toBe(matchScore(list[2], "screenshot"));
        expect(searchIndex(index, "zzz")).toEqual([]);
        expect(list[0].altKeys).toBeUndefined();
    });
    test("Quit Hyprland is held, never tapped, numbered or repeated", () => {
        expect(Modes.commitOf(quit)).toBe("hold");
        expect(Modes.commitOf(bind)).not.toBe("hold");
        const ran = [];
        const { runBind } = functions(HANDS, ["runBind"], { Modes, Qt: { callLater: f => f() }, host: { used() {} }, Island: { close() {}, openShortcuts: t => ran.push("settings " + t) }, KeyBinds: { runBind: a => ran.push(a) } });
        runBind(quit);
        expect(ran).toEqual([]);
        runBind(quit, true);
        runBind(bind);
        runBind({ ...bind, fixed: true });
        expect(ran).toEqual([quit.aid, "SUPER+P", "settings Screenshot"]);
    });
    test("only a chord ever reaches the compositor", () => {
        const sent = [];
        const { runBind } = functions("shell/services/KeyBinds.qml", ["runBind"], { Hyprland: { dispatch: s => sent.push(s) } });
        for (const aid of ["SUPER+CODE:12", "') os.execute('x", "", null]) runBind(aid);
        expect(sent).toEqual(["kuwai.run('a:SUPER+CODE:12')"]);
    });
});

describe("keys in the launcher", () => {
    const Qt = { Key_Alt: 1, Key_Up: 2, Key_Down: 3, Key_Return: 4, Key_Enter: 5, Key_C: 67, Key_R: 82, Key_P: 80, Key_A: 65, Key_K: 75, Key_W: 87, ControlModifier: 1, AltModifier: 2, ShiftModifier: 4 };
    const names = ["press", "pressHeld", "pressShifted", "numberKey", "chosenRow"];
    const stage = (over = {}) => {
        const did = [];
        const log = name => (...args) => did.push([name, ...args.map(a => a && a.name || a)]);
        const scope = functions(HANDS, names, Object.assign({
            Qt, LK, Modes, numbers: false, searchAt: -1, last: null, input: { selectedText: "" }, Island: { launcherSearches: [] },
            host: { mode: "search", pickerMode: false, current: 0, firstRow: 0, query: "z", results: [app, bind, quit], run: log("run"), togglePin: log("pin"), pinCalc: log("pinCalc") },
            visibleRows: () => [0, 1, 2], another: log("another"), inWorkspace: log("workspace"), copyRow: log("copy"), assign: log("assign"), closeWindow: log("close"), recallSearch: log("recall"), jumpSection: log("section")
        }, over));
        return { did, scope, key: (key, modifiers = 0, more) => scope.press({ key, modifiers, nativeScanCode: 0, ...more }) };
    };
    test("Alt and a number opens that row, but only chooses one that must be held", () => {
        const s = stage();
        s.key(Qt.Key_Alt, 2);
        expect(s.scope.numbers).toBe(true);
        s.key(0x32, 2);
        s.key(0x33, 2);
        s.key(0x31, 2, { isAutoRepeat: true });
        expect(s.did).toEqual([["run", "Screenshot"]]);
        expect(s.scope.host.current).toBe(2);
    });
    test("each chord does one thing", () => {
        const s = stage({ last: bind });
        for (const [k, m] of [[0x33, 1], [0x30, 1], [67, 1], [82, 1], [4, 1], [80, 5], [65, 5], [75, 5], [3, 1], [2, 1]]) expect(s.key(k, m)).toBe(true);
        expect(s.did).toEqual([["workspace", "Zen", 3], ["workspace", "Zen", 0], ["copy", "Zen"], ["run", "Screenshot"], ["another", "Zen"], ["pin", "Zen"], ["assign", "alias", "Zen"], ["assign", "keys", "Zen"], ["section", 1], ["section", -1]]);
    });
    test("typing, selected text and the vault are left alone", () => {
        expect(stage().key(0x31)).toBe(false);
        expect(stage({ input: { selectedText: "z" } }).key(67, 1)).toBe(false);
        const vault = stage();
        vault.scope.host.mode = "vault";
        expect(vault.key(67, 1)).toBe(false);
        expect(vault.did).toEqual([]);
    });
    test("Up on an empty search walks earlier ones", () => {
        const s = stage({ Island: { launcherSearches: ["notes"] } });
        expect(s.key(2)).toBe(false);
        s.scope.host.query = "";
        expect(s.key(2)).toBe(true);
        expect(s.did).toEqual([["recall", 1]]);
    });
});

test("the quick look never drops what the full score would keep", () => {
    const words = ["window", "screen", "capture", "focus left", "wi-fi", "wifi", "overview", "split", "pair", "bright", "vol", "zoom out", "super q", "alt+f4", "term", "record", "x", "2"];
    const list = [["Window to the next screen", "Screens", "SUPER+SHIFT+PERIOD"], ["Screenshot", "Capture", "SUPER+P"], ["Focus left", "Windows|Focus", "SUPER+LEFT"], ["Wi-Fi", "Apps", "SUPER+F9"],
        ["Mission Control", "Windows", "SUPER+TAB"], ["Two halves", "Windows", "SUPER+ALT+F"], ["Brighter", "Hardware|Brightness", "XF86MonBrightnessUp"], ["Volume up", "Hardware|Audio", "XF86AudioRaiseVolume"],
        ["Zoom out", "Zoom", "SUPER+ALT+MINUS"], ["Close window", "Windows", "SUPER+Q"], ["Terminal", "Launch", "SUPER+T"], ["Workspace 2", "Workspaces", "SUPER+CODE:11"]].map(([text, group, aid]) => ({ text, group, aid, keys: aid }));
    const index = indexOf(list);
    for (const q of words) for (const floor of [0, 280, 550])
        expect([q, floor, searchIndex(index, q, floor).map(x => x.e.text).sort()]).toEqual([q, floor, list.filter(e => matchScore(e, q) > floor).map(e => e.text).sort()]);
});

test("send to phone offers exactly one local search result without touching the shelf", () => {
    const path = "/home/test/Summer report.pdf";
    const file = { kind: "file", dir: false, path };
    const indexed = { kind: "kura", onDisk: true, hit: { onDisk: true, path, kind: "pdf" } };
    const calls = [];
    const ui = functions("shell/modules/island/LauncherPanel.qml", ["offerFile"], {
        LK, Island: { screen: "test", close: () => calls.push("close"), phoneFile: (name, p) => calls.push([name, p]) },
        Saver: { sessionAway: false }, Clipboard: { recSince: 0 }, Notifs: { sharing: false },
    });
    for (const row of [null, { ...file, dir: true }, { ...indexed, onDisk: false },
        { ...file, kind: "vault" }, { ...file, path: "/home/test/.secret" }, { ...file, path: "https://example.org" },
        { ...file, path: "/tmp/a\n/tmp/b" }, { ...file, path: "/home/test/../file" }]) ui.offerFile(row);
    ui.Notifs.sharing = true;
    ui.offerFile(file);
    ui.Notifs.sharing = false;
    expect(calls).toEqual([]);
    ui.offerFile(file);
    ui.offerFile(indexed);
    expect(calls).toEqual(["close", ["test", path], "close", ["test", path]]);
});
