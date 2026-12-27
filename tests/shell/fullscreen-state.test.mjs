import { describe, expect, test } from "bun:test";
import { readFileSync } from "node:fs";
import {
    edgeArmed, edgeLeave, edgeWidth, overFilm, toastsAllowedOverFilm, toastsShown, toastsTakeKeys, workspaceHasTrueFullscreen
} from "../../shell/services/fullscreenState.mjs";
import { placeFor, rankOf, fullscreenAllows } from "../../shell/services/notifTriage.mjs";

const read = (p) => readFileSync(new URL(`../../${p}`, import.meta.url), "utf8");
const ws = (id, hasFullscreen = true) => ({ id, hasFullscreen });
const top = (id, fullscreen, extra = {}) => ({ workspace: { id }, lastIpcObject: fullscreen === undefined ? {} : { fullscreen }, ...extra });
const row = (o) => ({ app: "", title: "", body: "", status: "", statusTone: "", severity: "normal", urgency: 1, category: "", replyable: false, island: false, quiet: false, jump: "", agentState: "", agentTool: false, echo: "", ...o });

describe("true fullscreen, not a maximized window", () => {
    test("no workspace, or one Hyprland says holds nothing fullscreen, is never a film", () => {
        expect(workspaceHasTrueFullscreen(null, [top(1, 2)])).toBe(false);
        expect(workspaceHasTrueFullscreen(undefined, [])).toBe(false);
        expect(workspaceHasTrueFullscreen(ws(1, false), [top(1, 2)])).toBe(false);
    });
    test("a maximized window keeps the bar: fullscreen 1 is not a film", () => {
        expect(workspaceHasTrueFullscreen(ws(1), [top(1, 1)])).toBe(false);
        expect(workspaceHasTrueFullscreen(ws(1), [top(1, 1), top(1, 0)])).toBe(false);
        expect(workspaceHasTrueFullscreen(ws(1), [top(1, "1")])).toBe(false);
    });
    test("maximizing never flashes a film while Hyprland's fresh reply is on its way", () => {
        expect(workspaceHasTrueFullscreen(ws(1), [top(1, 0)])).toBe(false);
        expect(workspaceHasTrueFullscreen(ws(1), [top(1, 0), top(1, undefined)])).toBe(false);
        expect(workspaceHasTrueFullscreen(ws(1), [top(1, undefined, { wayland: { fullscreen: false } })])).toBe(false);
        expect(workspaceHasTrueFullscreen(ws(1), [top(1, 0), top(1, 2)])).toBe(true);
        expect(workspaceHasTrueFullscreen(ws(1), [top(1, 0, { wayland: { fullscreen: true } })])).toBe(true);
    });
    test("a movie, a game or F11 is a film: fullscreen 2 or 3", () => {
        expect(workspaceHasTrueFullscreen(ws(1), [top(1, 2)])).toBe(true);
        expect(workspaceHasTrueFullscreen(ws(1), [top(1, 3)])).toBe(true);
        expect(workspaceHasTrueFullscreen(ws(1), [top(1, 1), top(1, 2)])).toBe(true);
        expect(workspaceHasTrueFullscreen(ws(1), [top(1, "2")])).toBe(true);
    });
    test("a brand-new fullscreen window with no metadata yet never flashes the bar", () => {
        expect(workspaceHasTrueFullscreen(ws(1), [])).toBe(true);
        expect(workspaceHasTrueFullscreen(ws(1), null)).toBe(true);
        expect(workspaceHasTrueFullscreen(ws(1), [top(1, undefined)])).toBe(true);
        expect(workspaceHasTrueFullscreen(ws(1), [{ workspace: { id: 1 }, lastIpcObject: null }])).toBe(true);
        expect(workspaceHasTrueFullscreen(ws(1), [top(2, 1)])).toBe(true);
    });
    test("the live Wayland state wins over a stale Hyprland reply", () => {
        expect(workspaceHasTrueFullscreen(ws(1), [top(1, undefined, { wayland: { fullscreen: true } })])).toBe(true);
        expect(workspaceHasTrueFullscreen(ws(1), [top(1, 1, { wayland: { fullscreen: true } })])).toBe(true);
        expect(workspaceHasTrueFullscreen(ws(1), [top(1, 1, { wayland: { fullscreen: false } })])).toBe(false);
    });
    test("each monitor answers for its own workspace", () => {
        const all = [top(1, 1), top(2, 2), { workspace: null, lastIpcObject: { fullscreen: 2, workspace: { id: 3 } } }];
        expect(workspaceHasTrueFullscreen(ws(1), all)).toBe(false);
        expect(workspaceHasTrueFullscreen(ws(2), all)).toBe(true);
        expect(workspaceHasTrueFullscreen(ws(3), all)).toBe(true);
        expect(workspaceHasTrueFullscreen(ws(4, false), all)).toBe(false);
    });
    test("Quickshell's list model works as well as an array", () => {
        expect(workspaceHasTrueFullscreen(ws(1), { length: 1, 0: top(1, 1) })).toBe(false);
    });
});

describe("the island over a film", () => {
    test("it stays on the overlay until its fold has settled, then drops under", () => {
        expect(overFilm({ fullscreen: true, wants: true, folding: false })).toBe(true);
        expect(overFilm({ fullscreen: true, wants: false, folding: true })).toBe(true);
        expect(overFilm({ fullscreen: true, wants: false, folding: false })).toBe(false);
        expect(overFilm({ fullscreen: false, wants: true, folding: true })).toBe(false);
    });
    test("a peek, the edge, a glance or a drop shelf lifts it, and closing one folds before it drops", () => {
        const bar = read("shell/modules/island/IslandBar.qml");
        const wants = bar.match(/readonly property bool filmWants:[^\n]*/)[0];
        for (const k of ["panelHere", "notchMenuOpen", "grown", "cardHere", "askingMoment", "voxHere", "peeked", "filmPeek", "dropShelf.open"])
            expect(wants).toContain(k);
        expect(bar).toContain("visible: (!GameSession.here(screenName) || panelHere) && (!filmRest || filmFolding || voxSat.out || recSat.out)");
        const folding = bar.match(/readonly property bool filmFolding:[^\n]*/)[0];
        for (const k of ["sh.value > 1", "pv.value", "mv.value", "m.value", "nv.value", "bv.value", "dv.value", "wv.value"])
            expect(folding).toContain(k);
        expect(bar).toMatch(/readonly property bool filmRest: screenFullscreen && !filmWants\n/);
        expect(bar).toContain("FilmState.overFilm({ fullscreen: screenFullscreen, wants: filmWants, folding: filmFolding })");
        expect(bar).toContain("readonly property bool screenFullscreen: Island.filmWs(screenWs)");
        expect(bar).toContain("IslandFilmEdge { win: win }");
    });
    test("an asking moment follows Settings → fullscreen notifications like every other card", () => {
        const bar = read("shell/modules/island/IslandBar.qml");
        const asking = bar.match(/readonly property bool askingMoment:[^\n]*/)[0];
        expect(asking).toContain('Notifs.fullscreenLevelOk(Moments.now.sticky ? "crit" : "warn", screenFullscreen)');
        expect(asking).not.toContain('=== "important"');
    });
    test("the island file stays under 900 lines", () => {
        expect(read("shell/modules/island/IslandBar.qml").split("\n").length).toBeLessThan(900);
    });
});

describe("the top-centre edge over a film", () => {
    test("it is there only over a film, with the island under it and nobody away", () => {
        const base = { showBar: true, film: true, overFilm: false, peeking: false, away: false };
        expect(edgeArmed(base)).toBe(true);
        expect(edgeArmed({ ...base, film: false })).toBe(false);
        expect(edgeArmed({ ...base, showBar: false })).toBe(false);
        expect(edgeArmed({ ...base, away: true })).toBe(false);
        expect(edgeArmed({ ...base, overFilm: true })).toBe(false);
        expect(edgeArmed({ ...base, overFilm: true, peeking: true })).toBe(true);
        expect(edgeArmed({ ...base, overFilm: true, peeking: true, away: true })).toBe(false);
    });
    test("a peek waits to fold only once nothing holds it", () => {
        expect(edgeLeave({ peeking: false, holding: false })).toBe("idle");
        expect(edgeLeave({ peeking: false, holding: true })).toBe("idle");
        expect(edgeLeave({ peeking: true, holding: true })).toBe("keep");
        expect(edgeLeave({ peeking: true, holding: false })).toBe("wait");
    });
    test("the strip covers the notch band only, never a corner", () => {
        expect(edgeWidth(200)).toBe(240);
        expect(edgeWidth(600)).toBe(320);
        expect(edgeWidth(0)).toBe(40);
        expect(edgeWidth(NaN)).toBe(40);
    });
    test("the strip is its own small overlay that takes no keys and needs a dwell", () => {
        const edge = read("shell/modules/island/IslandFilmEdge.qml");
        expect(edge).toContain("WlrLayer.Overlay");
        expect(edge).toContain("WlrKeyboardFocus.None");
        expect(edge).toContain("mask: Region { item: strip }");
        expect(edge).toContain("LazyLoader");
        expect(edge).toMatch(/id: dwell; interval: 3[0-5]\d/);
        expect(edge).toMatch(/id: leave; interval: 4[0-9]\d/);
        expect(edge).toContain('"kuwai.filmedge"');
    });
});

describe("toasts over a film", () => {
    test("hidden over a film unless one may show there, or you are typing or holding them open", () => {
        expect(toastsAllowedOverFilm({ typing: false, pinned: false, ranksOk: [false, false] })).toBe(false);
        expect(toastsAllowedOverFilm({ typing: false, pinned: false, ranksOk: [false, true] })).toBe(true);
        expect(toastsAllowedOverFilm({ typing: true, pinned: false, ranksOk: [] })).toBe(true);
        expect(toastsAllowedOverFilm({ typing: false, pinned: true, ranksOk: [] })).toBe(true);
        expect(toastsShown({ film: false, allowed: false })).toBe(true);
        expect(toastsShown({ film: true, allowed: false })).toBe(false);
        expect(toastsShown({ film: true, allowed: true })).toBe(true);
    });
    test("a hidden toast window never holds the keyboard", () => {
        expect(toastsTakeKeys({ shown: false, wants: true })).toBe(false);
        expect(toastsTakeKeys({ shown: true, wants: true })).toBe(true);
        expect(toastsTakeKeys({ shown: true, wants: false })).toBe(false);
        const popups = read("shell/modules/notifications/Popups.qml");
        expect(popups).toContain("visible: shown");
        expect(popups).toContain("FilmState.toastsTakeKeys({ shown: win.shown");
        expect(popups).toContain("(overFilm && allowOverFilm) || win.typingHere || root.pinnedOpen ? WlrLayer.Overlay : WlrLayer.Top");
    });
    test("typing a reply claims the keyboard on that toast's screen only", () => {
        const popups = read("shell/modules/notifications/Popups.qml");
        const card = read("shell/modules/notifications/NotifCard.qml");
        expect(popups).toContain('property string typingOn: ""');
        expect(popups).toContain("readonly property bool typingHere: root.typing > 0 && root.typingOn === name");
        expect(popups).toContain("wants: win.typingHere || (root.pinnedOpen && win.keys)");
        expect(popups).toContain("FilmState.toastsAllowedOverFilm({ typing: typingHere,");
        expect(popups).not.toMatch(/root\.typing > 0 && (win\.)?here/);
        expect(card).toContain("if (typingHere) card.stack.typingOn = card.lane.name;");
    });
    test("over a film only the toasts allowed there are drawn: a quiet one never rides along with a critical one", () => {
        const popups = read("shell/modules/notifications/Popups.qml");
        expect(popups).toContain("readonly property var stack: overFilm && !typingHere && !(root.pinnedOpen && keys) ? slot.stack.filter(i => Notifs.fullscreenRankOk(i, true)) : slot.stack");
        expect(popups).toContain("readonly property var live: stack.filter(i => !i.leaving && !i.flung)");
        expect(popups).toContain("model: ScriptModel { values: win.stack }");
        expect(popups).toContain("readonly property bool overFilm: Island.filmWs(screenWs)");
    });
    test("an agent's toast over a film follows the same fullscreen setting as the notch", () => {
        const auth = row({ app: "Kitty", jump: "41:7", agentTool: true, agentState: "waiting" });
        const needs = row({ app: "Codex", jump: "41:7", agentState: "waiting" });
        expect(rankOf(auth)).toBe(1);
        expect(placeFor(auth, { bar: "waybar", fullscreen: true, fullscreenMode: "important" })).toBe("side");
        expect(placeFor(auth, { bar: "waybar", fullscreen: true })).toBe("side");
        expect(placeFor(auth, { bar: "waybar", fullscreen: true, fullscreenMode: "critical" })).toBe("centre");
        expect(placeFor(auth, { bar: "waybar", fullscreen: true, fullscreenMode: "off" })).toBe("centre");
        expect(placeFor(auth, { bar: "island", covered: true, fullscreen: true, fullscreenMode: "important" })).toBe("side");
        expect(placeFor(auth, { bar: "waybar", fullscreen: true, muted: true })).toBe("centre");
        expect(placeFor(needs, { bar: "waybar", fullscreen: true, fullscreenMode: "important" })).toBe("centre");
        for (const mode of ["important", "critical", "off"])
            expect(placeFor(auth, { bar: "waybar", fullscreen: true, fullscreenMode: mode }) === "side").toBe(fullscreenAllows(mode, rankOf(auth), false));
    });
});

describe("every surface asks the same question", () => {
    test("no surface reads hasFullscreen for the film any more, except the wallpaper", () => {
        for (const p of ["shell/modules/island/IslandBar.qml", "shell/modules/notifications/Popups.qml", "shell/modules/island/PrivacyOverFilm.qml", "shell/services/Notifs.qml", "shell/services/Display.qml"])
            expect(read(p)).not.toMatch(/\.hasFullscreen/);
        expect(read("shell/modules/wallpaper/LiveWallpaper.qml")).toContain("ws.hasFullscreen");
        expect(read("shell/services/Notifs.qml")).toContain("readonly property bool fullscreenNow: Island.filmWs(Hyprland.focusedWorkspace)");
        const island = read("shell/services/Island.qml");
        expect(island).toContain("FilmState.workspaceHasTrueFullscreen(ws, Hyprland.toplevels.values)");
        expect(island).toContain("Hyprland.refreshToplevels()");
    });
    test("a maximized window never holds the screen awake; a film does", () => {
        const idle = read("shell/services/Idle.qml");
        expect(idle).toContain("FilmState.workspaceHasTrueFullscreen(w, Hyprland.toplevels.values)");
        expect(idle).toContain("Number(o.fullscreen) >= 2");
        expect(idle).not.toContain("Number(o.fullscreen) > 0");
    });
    test("the centre's scrim rises with its card over a film and never takes a click", () => {
        const center = read("shell/modules/notifications/Center.qml");
        expect(center).toContain("WlrLayershell.layer: Island.filmOn(modelData) ? WlrLayer.Overlay : WlrLayer.Top");
        const scrim = center.slice(center.indexOf("id: scrim"), center.indexOf('"kuwai.scrim"'));
        expect(scrim).toContain("mask: Region {}");
    });
    test("over a film the corner says a screen recording is running", () => {
        const dot = read("shell/modules/island/PrivacyOverFilm.qml");
        const bar = read("shell/modules/island/IslandBar.qml");
        expect(bar).toContain("row: rowVisible");
        expect(bar).toContain("recording: Clipboard.recSince > 0");
        expect(dot).toContain("Screen sharing active");
        expect(dot).toContain("Theme.red");
        expect(dot).toContain('Accessible.name: "Screen recording active"');
        expect(bar).toContain("win.corner.cam || win.corner.mic || win.corner.share || win.corner.rec");
    });
});
