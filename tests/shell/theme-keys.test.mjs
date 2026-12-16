import { describe, expect, test } from "bun:test";
import { readFileSync } from "node:fs";
import * as Nav from "../../shell/services/keynav.mjs";
import { functions } from "../helpers/qml.mjs";
import { surface } from "../helpers/surfaces.mjs";

const read = path => readFileSync(new URL("../../" + path, import.meta.url), "utf8");
const Qt = {
    Key_G: 0x47, Key_S: 0x53, Key_F: 0x46, Key_P: 0x50, Key_X: 0x58, Key_Slash: 0x2f, Key_Question: 0x3f,
    Key_Return: Nav.KEY.Return, Key_Enter: Nav.KEY.Enter, Key_Space: Nav.KEY.Space, Key_Tab: Nav.KEY.Tab, Key_Backtab: Nav.KEY.Backtab,
    Key_Escape: Nav.KEY.Escape,
    ShiftModifier: Nav.MOD.Shift, ControlModifier: Nav.MOD.Control, AltModifier: Nav.MOD.Alt, MetaModifier: Nav.MOD.Meta,
};
const ev = (key, modifiers = 0, text = "", isAutoRepeat = false) => ({ key, modifiers, text, isAutoRepeat });

function panel(over = {}) {
    const log = [];
    const scope = {
        Qt, Nav, log,
        mode: "themes", modes: ["themes", "wallpapers", "lock", "live", "saver"],
        showPacks: false, guide: false, listed: true, canPreview: false, previewPlaying: false,
        wallTargets: [{ name: "DP-3" }, { name: "eDP-1" }], wallTarget: "", current: 2,
        gridKeys: {
            options: () => ({ axis: "grid", columns: 4 }),
            handle: e => { log.push(["grid", e.key]); return false; },
        },
        togglePacks() { log.push(["packs"]); scope.showPacks = !scope.showPacks; },
        toggleFav(i) { log.push(["fav", i]); },
        previewSaver() { log.push(["saver"]); },
        previewLockOrLogin() { log.push(["lockPreview"]); },
        openFilter(t) { log.push(["filter", t]); },
        apply(i) { log.push(["apply", i]); },
        ...over,
    };
    return functions("shell/modules/island/ThemePanel.qml", ["verb", "gridKey", "cycleWallTarget"], scope);
}

describe("Themes keys: modifier-safe verbs, a grid that owns its arrows, a guide that blocks", () => {
    test("F favourites only on Themes and only bare; elsewhere a letter opens the filter", () => {
        let p = panel();
        expect(p.gridKey(ev(Qt.Key_F, 0, "f"))).toBe(true);
        expect(p.log).toEqual([["fav", 2]]);
        p = panel();
        expect(p.gridKey(ev(Qt.Key_F, Qt.AltModifier, "f"))).toBe(false);
        expect(p.gridKey(ev(Qt.Key_F, Qt.ShiftModifier, "F"))).toBe(true);
        expect(p.log).toEqual([["filter", "F"]]);
        p = panel({ mode: "wallpapers" });
        p.gridKey(ev(Qt.Key_F, 0, "f"));
        expect(p.log).toEqual([["filter", "f"]]);
    });

    test("Ctrl+F opens the filter; Ctrl+G, Ctrl+S, Ctrl+P do nothing here", () => {
        const p = panel({ mode: "wallpapers" });
        expect(p.gridKey(ev(Qt.Key_F, Qt.ControlModifier))).toBe(true);
        expect(p.gridKey(ev(Qt.Key_G, Qt.ControlModifier))).toBe(false);
        expect(p.gridKey(ev(Qt.Key_S, Qt.ControlModifier))).toBe(false);
        expect(p.gridKey(ev(Qt.Key_P, Qt.ControlModifier))).toBe(false);
        expect(p.log).toEqual([["filter", ""]]);
        expect(p.wallTarget).toBe("");
    });

    test("G opens the packs and G closes them again (K7)", () => {
        const p = panel({ mode: "wallpapers" });
        expect(p.gridKey(ev(Qt.Key_G, 0, "g"))).toBe(true);
        expect(p.showPacks).toBe(true);
        expect(p.gridKey(ev(Qt.Key_G, 0, "g"))).toBe(true);
        expect(p.showPacks).toBe(false);
        p.showPacks = true;
        expect(p.gridKey(ev(Qt.Key_X, 0, "x"))).toBe(false);
        expect(p.gridKey(ev(Qt.Key_G, Qt.ShiftModifier, "G"))).toBe(false);
    });

    test("S steps through every screen and back to all of them, only where there is one to choose", () => {
        let p = panel({ mode: "wallpapers" });
        const seen = [];
        for (let i = 0; i < 3; i++) { p.gridKey(ev(Qt.Key_S, 0, "s")); seen.push(p.wallTarget); }
        expect(seen).toEqual(["DP-3", "eDP-1", ""]);
        p = panel({ mode: "wallpapers", wallTargets: [{ name: "eDP-1" }] });
        p.gridKey(ev(Qt.Key_S, 0, "s"));
        expect(p.wallTarget).toBe("");
        expect(p.log).toEqual([["filter", "s"]]);
    });

    test("Space is always taken, and previews only where it can (K2)", () => {
        let p = panel();
        expect(p.gridKey(ev(Qt.Key_Space, 0, " "))).toBe(true);
        expect(p.previewPlaying).toBe(false);
        p = panel({ canPreview: true });
        p.gridKey(ev(Qt.Key_Space, 0, " "));
        expect(p.previewPlaying).toBe(true);
    });

    test("Space on Lock opens the lock or login preview once, even with no clip to play", () => {
        const p = panel({ mode: "lock", onIt: { name: "rain", path: "/w/rain" } });
        expect(p.gridKey(ev(Qt.Key_Space, 0, " "))).toBe(true);
        expect(p.gridKey(ev(Qt.Key_Space, 0, " ", true))).toBe(true);
        expect(p.previewPlaying).toBe(false);
        expect(p.log).toEqual([["lockPreview"]]);
        const theme = surface("shell/modules/island/ThemePanel.qml");
        expect(theme).toContain('text: "Open preview"');
        expect(theme).toContain('[["space", "Open preview"]]');
        expect(theme).toContain('text: "Use and show"');
        expect(theme).toContain('" · P to use and show")');
    });

    test("Return applies once: a held key repeats nothing", () => {
        const p = panel();
        expect(p.gridKey(ev(Qt.Key_Return))).toBe(true);
        expect(p.gridKey(ev(Qt.Key_Return, 0, "", true))).toBe(true);
        expect(p.gridKey(ev(Qt.Key_Enter, 0, "", true))).toBe(true);
        expect(p.log).toEqual([["apply", 2]]);
    });

    test("arrows go to the grid and are taken even at its edges, so the panel never scrolls them", () => {
        const p = panel();
        for (const k of [Nav.KEY.Up, Nav.KEY.Down, Nav.KEY.Left, Nav.KEY.Right, Nav.KEY.Home, Nav.KEY.End, Nav.KEY.PageUp, Nav.KEY.PageDown])
            expect(p.gridKey(ev(k))).toBe(true);
        expect(p.log.length).toBe(8);
        expect(p.gridKey(ev(Nav.KEY.Down, Qt.ControlModifier))).toBe(false);
    });

    test("with the guide open the grid takes no arrows or Return (K12); ? and Esc still work", () => {
        const p = panel({ guide: true });
        expect(p.gridKey(ev(Nav.KEY.Down))).toBe(true);
        expect(p.gridKey(ev(Qt.Key_Return))).toBe(true);
        expect(p.gridKey(ev(Qt.Key_Escape))).toBe(false);
        expect(p.log).toEqual([]);
        expect(p.gridKey(ev(Qt.Key_Question, Qt.ShiftModifier, "?"))).toBe(true);
        expect(p.guide).toBe(false);
    });

    test("Ctrl+Tab and Ctrl+Shift+Tab cycle the tabs both ways; bare Tab moves focus", () => {
        const p = panel();
        expect(p.gridKey(ev(Qt.Key_Tab, Qt.ControlModifier))).toBe(true);
        expect(p.mode).toBe("wallpapers");
        expect(p.gridKey(ev(Qt.Key_Backtab, Qt.ControlModifier | Qt.ShiftModifier))).toBe(true);
        expect(p.gridKey(ev(Qt.Key_Backtab, Qt.ControlModifier | Qt.ShiftModifier))).toBe(true);
        expect(p.mode).toBe("saver");
        expect(p.gridKey(ev(Qt.Key_Tab))).toBe(false);
    });

    test("opening the packs closes the filter; closing them gives the grid the keyboard back", () => {
        const theme = surface("shell/modules/island/ThemePanel.qml");
        expect(theme).toMatch(/function openPacks\(\) \{\n\s*guide = false;\n\s*closeFilter\(\);/);
        expect(theme).toMatch(/function closePacks\(\) \{\n\s*if \(!showPacks\) return;\n\s*showPacks = false;\n\s*Qt\.callLater\(picker\.toGrid\);/);
        expect(theme).toMatch(/\["S", picker\.wallTarget \|\| "All screens"\]/);
        expect(theme).toMatch(/Keys\.onPressed: event => \{\n\s*Island\.noteKey\(\);\n\s*if \(gridKey\(event\)\) event\.accepted = true;/);
    });
});

describe("tab bars, tab cycles, focus that survives", () => {
    test("System and Clipboard cycle with Ctrl+Tab both ways; bare Tab is left to focus (K9, K10)", () => {
        const sys = read("shell/modules/island/SystemPanel.qml");
        expect(sys).toMatch(/const step = Nav\.tabCycle\(e\.key, e\.modifiers\);/);
        const clip = surface("shell/modules/clipboard/ClipboardPanel.qml");
        expect(clip).toMatch(/else if \(Nav\.tabCycle\(k, m\)\) \{/);
        expect(clip).not.toMatch(/k === Qt\.Key_Tab \|\| k === Qt\.Key_Backtab/);
        expect(clip).toMatch(/\{ k: \["Ctrl", "Tab"\], t: "Next filter \(Ctrl\+Shift\+Tab back\)" \}/);
    });

    test("a tab bar takes Up and Down, and Down moves into its content (K6)", () => {
        const seg = read("shell/components/Segmented.qml");
        expect(seg).toMatch(/if \(\(e\.key === Qt\.Key_Up \|\| e\.key === Qt\.Key_Down\)/);
        expect(seg).toMatch(/if \(e\.key === Qt\.Key_Down\) seg\.leaveDown\(\);\n\s*e\.accepted = true;/);
        let forced = null;
        const target = { visible: true, enabled: true, forceActiveFocus: r => { forced = ["target", r]; } };
        const s = functions("shell/components/Segmented.qml", ["leaveDown"], { Qt: { TabFocusReason: 7 }, seg: { downTarget: target, nextItemInFocusChain: () => null } });
        s.leaveDown();
        expect(forced).toEqual(["target", 7]);
        const next = { forceActiveFocus: r => { forced = ["next", r]; } };
        const t = functions("shell/components/Segmented.qml", ["leaveDown"], { Qt: { TabFocusReason: 7 }, seg: { downTarget: { visible: false }, nextItemInFocusChain: () => next } });
        t.leaveDown();
        expect(forced).toEqual(["next", 7]);
    });

    test("a pack's Download button stays mounted and focusable while it downloads (K8)", () => {
        const packs = read("shell/modules/island/WallpaperPacksView.qml");
        expect(packs).toMatch(/visible: !card\.modelData\.installed\n/);
        expect(packs).toMatch(/enabled: card\.downloading \|\| !view\.activePack/);
        expect(packs).toMatch(/text: card\.downloading \? "Downloading " \+ view\.done \+ "\/" \+ view\.total/);
        expect(packs).toMatch(/onClicked: if \(!view\.activePack\) view\.download\(card\.modelData\)/);
    });

    test("hover never changes the Enter target, even after deliberate movement (K13)", () => {
        for (const panel of ["Launcher", "Switcher"]) {
            const src = surface(`shell/modules/island/${panel}Panel.qml`);
            expect(src).not.toMatch(/on(?:Entered|PositionChanged|ContainsMouseChanged|HoveredChanged):/);
            expect(src).toContain("containsMouse && !");
            expect(src).toContain("Theme.rowHover");
        }
        const src = surface("shell/modules/island/LauncherPanel.qml");
        expect(src).toContain("onClicked: launcher.run(tile.modelData)");
        expect(src).toContain("launcher.run(launcher.results[launcher.current])");
    });
});
