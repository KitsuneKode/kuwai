import * as LiveLogic from "../../shell/services/liveThings.mjs";
import { describe, expect, test } from "bun:test";
import { readFileSync } from "node:fs";
import { resolve } from "node:path";
import { functions } from "../helpers/qml.mjs";
import { surface } from "../helpers/surfaces.mjs";

const ROOT = resolve(import.meta.dir, "../..");
const read = rel => readFileSync(resolve(ROOT, rel), "utf8");

const hoverSrc = read("shell/modules/island/IslandHover.qml");
const machineSrc = read("shell/modules/island/HoverMachine.qml");
const glanceSrc = read("shell/modules/island/IslandGlance.qml");
const bodySrc = read("shell/modules/island/IslandBody.qml");
const barSrc = surface("shell/modules/island/IslandBar.qml");
const splitSrc = read("shell/modules/island/IslandSplit.qml");
const islandSrc = read("shell/services/Island.qml");
const shortcutsSrc = read("shell/modules/Shortcuts.qml");

describe("expanded island agent indicators: full rings and +N overflow to usage", () => {
    const { fitAgentSlots } = functions("shell/modules/island/HoverMachine.qml", ["fitAgentSlots"], {});

    test("HoverMachine removes horizontal Flickable, ScrollFade, and half-ring peek clipping", () => {
        expect(machineSrc).not.toContain("Flickable");
        expect(machineSrc).not.toContain("ScrollFade");
        expect(machineSrc).not.toMatch(/\bpeek\b/);
        expect(machineSrc).toContain("fitAgentSlots(");
        expect(machineSrc).toContain('Island.open("usage"');
        expect(machineSrc).toContain('text: "+" + agents.overflowCount');
    });

    test("fitAgentSlots shows all full indicators when they fit with zero overflow", () => {
        expect(fitAgentSlots(0, 400, 66, 8, 66)).toEqual({ shown: 0, overflow: 0, width: 0 });
        expect(fitAgentSlots(3, 400, 66, 8, 66)).toEqual({ shown: 3, overflow: 0, width: 214 });
        expect(fitAgentSlots(4, 288, 66, 8, 66)).toEqual({ shown: 4, overflow: 0, width: 288 });
    });

    test("fitAgentSlots fits only full indicators plus a full +N overflow button within available width", () => {
        const nine = fitAgentSlots(9, 469, 66, 8, 66);
        expect(nine).toEqual({ shown: 5, overflow: 4, width: 436 });
        expect(nine.width).toBeLessThanOrEqual(469);

        const tight = fitAgentSlots(4, 280, 66, 8, 66);
        expect(tight).toEqual({ shown: 2, overflow: 2, width: 214 });
        expect(tight.width).toBeLessThanOrEqual(280);

        const narrow = fitAgentSlots(5, 90, 66, 8, 66);
        expect(narrow).toEqual({ shown: 0, overflow: 5, width: 66 });
        expect(narrow.width).toBeLessThanOrEqual(90);

        const scaled = fitAgentSlots(6, 300, 66, 8, 84);
        expect(scaled.shown + scaled.overflow).toBe(6);
        expect(scaled.overflow).toBeGreaterThan(0);
        expect(scaled.width).toBeLessThanOrEqual(300);
    });
});

describe("clock stability and narrow-scale non-overlap", () => {
    const { glanceLayout } = functions("shell/modules/island/IslandGlance.qml", ["glanceLayout"], {});
    const { hoverLayout } = functions("shell/modules/island/IslandHover.qml", ["hoverLayout"], {
        Theme: { s3: 12, s4: 16, sp: n => n },
    });
    const { hoverLayout: hoverLayout2x } = functions("shell/modules/island/IslandHover.qml", ["hoverLayout"], {
        Theme: { s3: 12, s4: 16, sp: n => Math.round(n * 2) },
    });

    test("IslandGlance centers the clock with no asymmetric offset", () => {
        expect(glanceSrc).not.toContain("horizontalCenterOffset");
        expect(glanceSrc).toMatch(/id: when\s+anchors\.horizontalCenter: parent\.horizontalCenter/);
    });

    test("IslandGlance keeps sides clear of the centered clock on wide and narrow scales", () => {
        const cases = [
            [1080, 145, 70, 180, 22, 20],
            [1080, 145, 170, 80, 22, 20],
            [600, 290, 170, 210, 16, 12],
            [420, 290, 170, 210, 16, 12],
            [320, 220, 120, 120, 16, 12],
        ];
        for (const [maxW, whenW, lw, rw, pad, gap] of cases) {
            const r = glanceLayout(maxW, whenW, lw, rw, pad, gap);
            expect(r.width).toBeLessThanOrEqual(maxW);
            expect(r.leftW).toBeLessThanOrEqual(r.sideRoom);
            expect(r.rightW).toBeLessThanOrEqual(r.sideRoom);
            if (r.sideRoom > 0) {
                const centerLeft = (r.width - whenW) / 2;
                expect(pad + r.leftW + gap).toBeLessThanOrEqual(centerLeft + 0.5);
                expect(r.width - pad - r.rightW - gap).toBeGreaterThanOrEqual(centerLeft + whenW - 0.5);
            }
        }
    });

    test("IslandHover keeps QuickShelf in a fixed slot and avoids overlap on narrow and 2x scales", () => {
        expect(hoverSrc).toMatch(/width: 26; height: 26[\s\S]*id: quickShelf/);
        expect(hoverSrc).not.toMatch(/maxW:\s*Math\.max\(720,/);
        expect(bodySrc).toContain("Math.min(720, win.maxWinW - 40)");
        expect(barSrc).toContain("Math.min(720, maxWinW - 40)");

        const desktop1x = hoverLayout({
            maxW: 1080, clockCoreW: 195, weatherW: 70, wantWeather: true,
            minSideForWeather: 140, minTopSide: 140, tightRightAt: 220, media: false,
        });
        expect(desktop1x.showWeather).toBe(true);
        expect(desktop1x.topStacked).toBe(false);
        expect(desktop1x.tightRight).toBe(false);
        expect(2 * (desktop1x.sidePad + desktop1x.gap + desktop1x.topSideRoom) + desktop1x.timeW).toBeLessThanOrEqual(1080);

        const narrow1x = hoverLayout({
            maxW: 540, clockCoreW: 195, weatherW: 70, wantWeather: true,
            minSideForWeather: 140, minTopSide: 140, tightRightAt: 220, media: false,
        });
        expect(narrow1x.showWeather).toBe(false);
        expect(narrow1x.tightRight).toBe(true);
        expect(2 * (narrow1x.sidePad + narrow1x.gap + narrow1x.topSideRoom) + narrow1x.timeW).toBeLessThanOrEqual(540);

        const narrow2x = hoverLayout2x({
            maxW: 640, clockCoreW: 350, weatherW: 130, wantWeather: true,
            minSideForWeather: 280, minTopSide: 280, tightRightAt: 440, media: false,
        });
        expect(narrow2x.showWeather).toBe(false);
        expect(narrow2x.topStacked).toBe(true);
        expect(narrow2x.tightRight).toBe(true);
        expect(2 * narrow2x.sidePad + 2 * narrow2x.sideCap + narrow2x.gap).toBeLessThanOrEqual(640);
    });
});

describe("intentional keyboard access via Super+Alt+I without hover stealing keys", () => {
    test("Shortcuts wires island-peek to togglePeekKeys and dismiss/island-card release peekKeys", () => {
        expect(shortcutsSrc).toMatch(/name: "island-peek"[\s\S]*Island\.togglePeekKeys\(\)/);
        expect(shortcutsSrc).toContain("Island.closePeek();");
        expect(shortcutsSrc).toContain('Island.peekKeys ? "peek" : ""');
    });

    test("Island.togglePeekKeys toggles keyboard peek on focused screen and closePeek clears state", () => {
        let stopped = 0;
        let closedNotch = 0;
        let closedPanel = 0;
        const scope = {
            peek: false,
            peekKeys: false,
            peekScreen: "",
            panel: "calendar",
            authShowing: false,
            Saver: { locked: false, showing: false, screensOff: false },
            Screens: { focusedName: "DP-1", place: n => n, refresh(fn) { fn("DP-2"); }, underPointer(fn) { fn("DP-1"); } },
            peekTimer: { interval: 0, stop() { stopped++; }, restart() {} },
            closeNotchMenu() { closedNotch++; },
            close() { closedPanel++; scope.panel = ""; },
        };
        const api = functions("shell/services/Island.qml", ["closePeek", "togglePeekKeys", "peekFor"], scope);

        api.togglePeekKeys();
        expect(scope.peek).toBe(true);
        expect(scope.peekKeys).toBe(true);
        expect(scope.peekScreen).toBe("DP-2");
        expect(closedNotch).toBe(1);
        expect(closedPanel).toBe(1);
        expect(stopped).toBeGreaterThanOrEqual(1);

        api.togglePeekKeys();
        expect(scope.peek).toBe(false);
        expect(scope.peekKeys).toBe(false);
        expect(scope.peekScreen).toBe("");

        api.peekFor(2500);
        expect(scope.peek).toBe(true);
        expect(scope.peekKeys).toBe(false);
        expect(scope.peekScreen).toBe("DP-1");

        api.togglePeekKeys();
        expect(scope.peek).toBe(true);
        expect(scope.peekKeys).toBe(true);
    });

    test("hover alone never grabs keyboardFocus; only peekKeysHere grants Exclusive focus and Escape returns focus", () => {
        const kbLine = barSrc.match(/WlrLayershell\.keyboardFocus:[^\n]+/)[0];
        expect(kbLine).toContain("peekKeysHere");
        expect(kbLine).not.toContain("grown");
        expect(kbLine).not.toContain("hovered");
        expect(kbLine).not.toContain("hoverFull");
        expect(barSrc).toMatch(/readonly property bool peekKeysHere: peeked && Island\.peekKeys/);
        expect(barSrc).toMatch(/PanelGrab \{\s*windows: \[win\]\s*active: win\.peekKeysHere && win\.peekArmed/);
        expect(barSrc).toMatch(/!win\.hovered && win\.menus === 0 && !win\.notchMenuOpen && !win\.peeked/);
        expect(bodySrc).toMatch(/id: hoverLoader[\s\S]*focus: win\.peekKeysHere[\s\S]*hoverLoader\.item\.focusFirst\(\)/);
        expect(hoverSrc).toMatch(/FocusScope \{\s*id: hover\s*focus: hover\.bar\.peekKeysHere/);
        expect(hoverSrc).toContain("hover.bar.closePeekKeys()");
    });

    test("IslandBar.closePeekKeys clears peek, folds grown, and latches pushed when pointer is still hovered", () => {
        let closedPeek = 0;
        let exited = 0;
        let held = 0;
        const scope = {
            peekKeysHere: true,
            peeked: true,
            grown: true,
            hovered: true,
            pushed: false,
            Island: { closePeek() { closedPeek++; } },
            markExit() { exited++; },
            win: { holdNear() { held++; } },
        };
        const api = functions("shell/modules/island/IslandBar.qml", ["closePeekKeys"], scope);
        api.closePeekKeys();
        expect(closedPeek).toBe(1);
        expect(exited).toBe(1);
        expect(held).toBe(1);
        expect(scope.grown).toBe(false);
        expect(scope.pushed).toBe(true);
    });
});

describe("hidden capsule menu with names and selective restore", () => {
    test("IslandSplit names hidden capsules and restores a single key selectively", () => {
        const scope = {
            LiveLogic,
            stackOf: () => null,
            agentsMasked: true,
            agentsPresent: true,
            agentsHiddenKey: "needs:1",
            musicMasked: false,
            musicHiddenKey: "",
            player: { trackTitle: "Starlight", identity: "Spotify" },
            shelfMasked: false,
            shelfPresent: false,
            shelfHiddenKey: "",
            limitsMasked: true,
            limitList: [{ key: "claude", tone: "out" }],
            limitsHidden: "claude:out",
            sysMasked: false,
            sysPresent: false,
            sysHidden: "",
            updatesMasked: false,
            updatesPresent: false,
            updatesHidden: "",
            caffeineDismissed: false,
            caffeineHidden: true,
            caffeineFold: { restart() {} },
            Caffeine: { on: false, label: "Caffeine" },
            Alerts: { active: [] },
            Updates: { running: false, fresh: false, restartPending: false, restartReview: false },
            Sweep: { fresh: false },
            Media: { title: p => p.trackTitle },
            Theme: { textSecondary: "#aaa" },
            Island: { shelfFiles: [], rehearseHiddenMarks: ["ask", "limits"] },
            titleFor: k => k,
            stateFor: k => (k === "agents" ? "1 needs you" : k === "limits" ? "12m" : ""),
            iconFor: k => (k === "agents" ? "robot" : "timer"),
            sourceFor: () => "",
            pillOf: () => ({ toned: false }),
        };
        const api = functions("shell/modules/island/IslandSplit.qml", ["hiddenNameFor", "nameFor", "hiddenItemsFor", "restoreOne"], scope);

        const items = api.hiddenItemsFor(0);
        expect(items.map(i => ({ key: i.key, name: i.name, state: i.state }))).toEqual([
            { key: "agents", name: "Agents", state: "1 needs you" },
            { key: "limits", name: "Usage limits", state: "12m" },
        ]);

        expect(api.restoreOne("agents")).toBe(true);
        expect(scope.agentsHiddenKey).toBe("");
        expect(scope.limitsHidden).toBe("claude:out");
        expect(scope.Island.rehearseHiddenMarks).toEqual(["limits"]);
    });

    test("IslandHover and IslandGlance build a named hidden-capsule menu with selective restore and Show all", () => {
        for (const file of ["shell/modules/island/HiddenCapsules.qml"]) {
            const { hiddenMenuItems } = functions(file, ["hiddenMenuItems"], {});
            const restored = [];
            let all = 0;

            const one = hiddenMenuItems(
                [{ key: "agents", name: "Agents", state: "Working", icon: "robot" }],
                k => restored.push(k),
                () => all++,
            );
            expect(one.map(i => i.text)).toEqual(["Hidden capsules", "Agents · Working"]);
            expect(one[0].enabled).toBe(false);
            expect(one[1].keepOpen).toBe(false);
            one[1].triggered();
            expect(restored).toEqual(["agents"]);
            expect(all).toBe(0);

            const many = hiddenMenuItems(
                [
                    { key: "agents", name: "Agents", state: "2 need you", icon: "robot" },
                    { key: "limits", name: "Usage limits", state: "12m", icon: "timer" },
                ],
                k => restored.push(k),
                () => all++,
            );
            expect(many.map(i => i.isSeparator ? "---" : i.text)).toEqual([
                "Hidden capsules",
                "Agents · 2 need you",
                "Usage limits · 12m",
                "---",
                "Show all hidden",
            ]);
            expect(many[1].keepOpen).toBe(true);
            many[2].triggered();
            expect(restored).toEqual(["agents", "limits"]);
            expect(all).toBe(0);
            many[4].triggered();
            expect(all).toBe(1);
        }
        expect(hoverSrc).toContain("HiddenCapsules {");
        expect(glanceSrc).toContain("HiddenCapsules {");
        const hidden = read("shell/modules/island/HiddenCapsules.qml");
        expect(hidden).toContain("anchorItem: chip");
        expect(hidden).toContain("onClicked: menu.togglePinned(false)");
    });
});

describe("provider rings share the lower row with the actual side content", () => {
    const { rowPosition } = functions("shell/modules/island/IslandHover.qml", ["rowPosition"], {});
    const { providerRings } = functions("shell/modules/island/HoverMediaRow.qml", ["providerRings"], {});

    test("unequal sides let the lower row use free space without moving the clock", () => {
        const width = 1080, pad = 44, left = 155, right = 307, middle = 513;
        const x = rowPosition(width, middle, left, right, pad, false);
        expect(x).toBeGreaterThanOrEqual(pad + left);
        expect(x + middle).toBeLessThanOrEqual(width - pad - right);
        expect(rowPosition(width, 400, 100, 100, pad, false)).toBe(340);
        expect(rowPosition(640, 560, 200, 180, pad, true)).toBe(40);
    });

    test("changing quota and account ties never reorder providers or change a click's destination", () => {
        const providers = [{driver:"a"},{driver:"b"}];
        const a = {pid:"a",id:"a1",worst:0.4};
        const b = {pid:"b",id:"b1",worst:0.1};
        const c = {pid:"a",id:"a2",worst:0.3};
        expect(providerRings([b,c,a],providers)).toEqual([c,b]);
        c.worst = a.worst;
        expect(providerRings([c,b,a],providers)).toEqual([a,b]);
        expect(providerRings([a,c,b],providers)).toEqual([a,b]);
    });

    test("clicking a preview pins it and another click dismisses it", () => {
        const state = {open:true,preview:true,close(){ this.open = false; },openByKeys(){this.open = true;}};
        const menu = functions("shell/components/TrayMenu.qml", ["togglePinned"], state);
        menu.togglePinned(false);
        expect(menu.preview).toBe(false);
        expect(menu.open).toBe(true);
        menu.togglePinned(false);
        expect(menu.open).toBe(false);
        menu.togglePinned(true);
        expect(menu.open).toBe(true);
    });
});
