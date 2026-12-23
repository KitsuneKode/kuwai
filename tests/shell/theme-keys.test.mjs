import { describe, expect, test } from "bun:test";
import { readFileSync } from "node:fs";
import * as Nav from "../../shell/services/keynav.mjs";
import { functions } from "../helpers/qml.mjs";
import { surface } from "../helpers/surfaces.mjs";

const read = path => readFileSync(new URL("../../" + path, import.meta.url), "utf8");
const Qt = {
    Key_G: 0x47, Key_S: 0x53, Key_F: 0x46, Key_P: 0x50, Key_X: 0x58, Key_D: 0x44, Key_R: 0x52, Key_Slash: 0x2f, Key_Question: 0x3f,
    Key_1: 0x31, Key_5: 0x35, Key_6: 0x36,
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
        showPacks: false, guide: false, listed: true, canPreview: false, previewPlaying: false, searchOpen: false,
        wallTargets: [{ name: "DP-3" }, { name: "eDP-1" }], wallTarget: "", current: 2,
        gridKeys: {
            options: () => ({ axis: "grid", columns: 4 }),
            handle: e => { log.push(["grid", e.key]); return false; },
        },
        togglePacks() { log.push(["packs"]); scope.showPacks = !scope.showPacks; },
        toggleFav(i) { log.push(["fav", i]); },
        toggleFavsOnly() { log.push(["favsOnly"]); },
        pickRandom() { log.push(["random"]); },
        previewSaver() { log.push(["saver"]); },
        previewLockOrLogin() { log.push(["lockPreview"]); },
        openFilter(t) { log.push(["filter", t]); },
        apply(i) { log.push(["apply", i]); },
        ...over,
    };
    return functions("shell/modules/island/ThemePanel.qml", ["verb", "chord", "gridKey", "cycleWallTarget"], scope);
}

describe("Themes keys: modifier-safe verbs, a grid that owns its arrows, a guide that blocks", () => {
    test("F favourites only on Themes and only bare; elsewhere a letter opens the filter", () => {
        let p = panel();
        expect(p.gridKey(ev(Qt.Key_F, 0, "f"))).toBe(true);
        expect(p.log).toEqual([["fav", 2]]);
        p = panel();
        expect(p.gridKey(ev(Qt.Key_F, Qt.AltModifier, "f"))).toBe(false);
        expect(p.log).toEqual([]);
        p = panel({ mode: "wallpapers" });
        p.gridKey(ev(Qt.Key_F, 0, "f"));
        expect(p.log).toEqual([["filter", "f"]]);
    });

    test("Ctrl+D favourites on Themes, from the grid and from the filter field; nowhere else", () => {
        let p = panel();
        expect(p.gridKey(ev(Qt.Key_D, Qt.ControlModifier))).toBe(true);
        expect(p.chord(Qt.Key_D, Qt.ControlModifier)).toBe(true);
        expect(p.log).toEqual([["fav", 2], ["fav", 2]]);
        p = panel();
        expect(p.chord(Qt.Key_D, Qt.ControlModifier | Qt.ShiftModifier)).toBe(false);
        expect(p.chord(Qt.Key_D, 0)).toBe(false);
        expect(p.log).toEqual([]);
        p = panel({ mode: "wallpapers" });
        expect(p.gridKey(ev(Qt.Key_D, Qt.ControlModifier))).toBe(false);
        expect(p.log).toEqual([]);
        const theme = surface("shell/modules/island/ThemePanel.qml");
        expect(theme).toMatch(/Keys\.onPressed: event => \{\n\s*if \(event\.key !== Qt\.Key_Enter && !picker\.chord\(event\.key, event\.modifiers\)\) \{ if \(Readline\.handleKey\(searchInput, event\)\) searchInput\.textEdited\(\); return; \}\n\s*Island\.noteKey\(\); event\.accepted = true;/);
    });

    test("Shift+F shows only the favourites on Themes; elsewhere it types into the filter", () => {
        let p = panel();
        expect(p.gridKey(ev(Qt.Key_F, Qt.ShiftModifier, "F"))).toBe(true);
        expect(p.log).toEqual([["favsOnly"]]);
        p = panel();
        expect(p.gridKey(ev(Qt.Key_F, Qt.ShiftModifier | Qt.ControlModifier, "F"))).toBe(false);
        expect(p.log).toEqual([]);
        p = panel({ mode: "wallpapers" });
        p.gridKey(ev(Qt.Key_F, Qt.ShiftModifier, "F"));
        expect(p.log).toEqual([["filter", "F"]]);
    });

    test("Alt+1 to Alt+5 jump straight to each tab, even from the filter field", () => {
        const p = panel();
        for (let i = 0; i < 5; i++) {
            expect(p.gridKey(ev(Qt.Key_1 + i, Qt.AltModifier))).toBe(true);
            expect(p.mode).toBe(p.modes[i]);
        }
        expect(p.chord(Qt.Key_1 + 1, Qt.AltModifier)).toBe(true);
        expect(p.mode).toBe("wallpapers");
        expect(p.gridKey(ev(Qt.Key_6, Qt.AltModifier))).toBe(false);
        expect(p.gridKey(ev(Qt.Key_1, Qt.AltModifier | Qt.ShiftModifier))).toBe(false);
        expect(p.mode).toBe("wallpapers");
        const q = panel({ showPacks: true, mode: "wallpapers" });
        expect(q.gridKey(ev(Qt.Key_5, Qt.AltModifier))).toBe(true);
        expect(q.mode).toBe("saver");
    });

    test("R picks a random card on every tab, but types into an open filter", () => {
        let p = panel();
        expect(p.gridKey(ev(Qt.Key_R, 0, "r"))).toBe(true);
        p.mode = "live";
        expect(p.gridKey(ev(Qt.Key_R, 0, "r"))).toBe(true);
        expect(p.log).toEqual([["random"], ["random"]]);
        p = panel({ searchOpen: true });
        p.gridKey(ev(Qt.Key_R, 0, "r"));
        expect(p.gridKey(ev(Qt.Key_R, Qt.ControlModifier, ""))).toBe(false);
        expect(p.log).toEqual([["filter", "r"]]);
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

function favPanel(over = {}) {
    const later = [], positioned = [], notes = [];
    const scope = {
        mode: "themes", current: 0, touched: false, favsOnly: false, favs: ["b"], onIt: null,
        items: [{ name: "a" }, { name: "b" }, { name: "c" }],
        Settings: { set(_, v) { scope.favs = v; } },
        Qt: { callLater: fn => later.push(fn) },
        grid: { positionViewAtIndex: i => positioned.push(i) },
        GridView: { Contain: "contain" },
        said: t => notes.push(t), toGrid() {}, later, positioned, notes,
        ...over,
    };
    scope.picker = scope;
    scope.show = i => { scope.touched = true; scope.current = i; positioned.push(i); };
    return functions("shell/modules/island/ThemePanel.qml", ["toggleFav", "toggleFavsOnly", "reselect", "pickRandom", "refocus"], scope);
}

describe("Themes favourites: a calm word, a filter, a random pick", () => {
    test("favouriting says so, and unfavouriting the last one leaves the favourites filter", () => {
        const p = favPanel();
        p.toggleFav(0);
        expect(p.favs).toEqual(["b", "a"]);
        expect(p.notes).toEqual(["Added to favourites"]);
        p.favsOnly = true;
        p.toggleFav(1);
        p.toggleFav(0);
        expect(p.favs).toEqual([]);
        expect(p.favsOnly).toBe(false);
        expect(p.notes.slice(1)).toEqual(["Removed from favourites", "Removed from favourites"]);
    });

    test("the favourites filter needs a favourite, and keeps the same theme selected", () => {
        let p = favPanel({ favs: [] });
        p.toggleFavsOnly();
        expect(p.favsOnly).toBe(false);
        expect(p.notes).toEqual(["No favourites yet · F adds one"]);
        p = favPanel({ onIt: { name: "b" }, current: 1 });
        p.toggleFavsOnly();
        expect(p.favsOnly).toBe(true);
        p.items = [{ name: "b" }];
        p.later.forEach(fn => fn());
        expect(p.current).toBe(0);
        expect(p.notes).toEqual(["Showing favourites"]);
        p = favPanel({ mode: "wallpapers" });
        p.toggleFavsOnly();
        expect(p.favsOnly).toBe(false);
        expect(p.notes).toEqual([]);
    });

    test("a selection that left the list lands on its nearest neighbour", () => {
        const p = favPanel({ current: 2 });
        p.items = [{ name: "a" }];
        p.reselect("c");
        expect(p.current).toBe(0);
        expect(p.positioned).toEqual([0]);
    });

    test("R never picks the card already selected and never applies", () => {
        const p = favPanel({ current: 1 });
        const real = Math.random;
        try {
            for (const r of [0, 0.49, 0.99]) {
                Math.random = () => r;
                p.current = 1;
                p.pickRandom();
                expect(p.current).not.toBe(1);
            }
        } finally { Math.random = real; }
        const one = favPanel({ items: [{ name: "a" }] });
        one.pickRandom();
        expect(one.positioned).toEqual([]);
        expect(read("shell/modules/island/ThemePanel.qml")).toMatch(/function pickRandom\(\) \{ if \(items\.length > 1\) show\(/);
    });

    test("the shortcuts are on screen: Shift+F, R and Alt+1–5 join the hints, which drop from the end when narrow", () => {
        const theme = surface("shell/modules/island/ThemePanel.qml");
        expect(theme).toContain('[["Shift+F", picker.favsOnly ? "All themes" : "Favourites"]]');
        expect(theme).toContain('[["R", "Random"]]');
        expect(theme).toContain('[["Alt+1–5", "Tabs"]]');
        expect(theme).toMatch(/visible: x \+ width <= themeHints\.room/);
        expect(theme).toMatch(/text: "Favourites"; label: picker\.favsOnly \? "Show every theme \(Shift\+F\)" : "Show favourites only \(Shift\+F\)"/);
        expect(theme).toMatch(/onModeChanged: \{ touched = false; favsOnly = false;/);
    });
});

describe("tab bars, tab cycles, focus that survives", () => {
    test("a click on a tab, a card, a star or an action gives the keyboard back to the grid; keys on a tab bar stay there", () => {
        const p = favPanel();
        p.refocus({ reason: "key" });
        p.refocus({ reason: "program" });
        p.refocus(null);
        expect(p.later.length).toBe(0);
        p.refocus({ reason: "press" });
        expect(p.later.length).toBe(1);
        expect(p.later[0]).toBe(p.toGrid);
        const theme = surface("shell/modules/island/ThemePanel.qml");
        expect(theme).toMatch(/onPicked: id => picker\.mode = id\n\s*onChangeRequested: \(value, details\) => picker\.refocus\(details\)/);
        const card = read("shell/modules/island/ThemeCard.qml");
        expect(card).toContain("onClicked: { picker.touched = true; picker.current = card.index; picker.toGrid(); }");
        expect(card).toContain("onClicked: { picker.toggleFav(card.index); picker.toGrid(); }");
        const side = read("shell/modules/island/ThemeSide.qml");
        expect(side.match(/onChangeRequested: \(value, details\) => picker\.refocus\(details\)/g).length).toBeGreaterThanOrEqual(9);
        expect(side).toMatch(/onClicked: picker\.apply\(picker\.current\)\n\s*onChangeRequested: \(value, details\) => picker\.refocus\(details\)/);
    });

    test("every theme card shows a star you can find: on hover, when selected, or when it is a favourite", () => {
        const card = read("shell/modules/island/ThemeCard.qml");
        expect(card).toContain("opacity: card.isFav || card.on || cardArea.containsMouse || cardHover.hovered || starArea.containsMouse ? 1 : 0");
        expect(card).toMatch(/id: starArea\n\s*anchors\.fill: parent\n\s*hoverEnabled: true/);
        expect(card).toContain("width: Theme.sp(28); height: width");
        expect(card).not.toContain('card.on ? Theme.textTertiary : "transparent"');
        const side = read("shell/modules/island/ThemeSide.qml");
        expect(side).toMatch(/visible: picker\.mode === "themes" && !!preview\.it/);
        expect(side).toContain('label: (fav ? "Remove from favourites" : "Add to favourites") + " (F)"');
        expect(side).toContain("onClicked: picker.toggleFav(picker.current)");
    });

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
        expect(src).toMatch(/onClicked: mouse => \{\s*if \(mouse.button === Qt.RightButton\)[^}]+launcher\.hands\.menu\.openFor\(row\);\s*\} else launcher.run\(tile.modelData\);/);
        expect(src).toContain("launcher.run(launcher.results[launcher.current])");
    });
});
