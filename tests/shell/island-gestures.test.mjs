import { describe, expect, test } from "bun:test";
import { readFileSync } from "node:fs";
import { resolve } from "node:path";
import { lockAxis, notchSwipeOutcome, pillAct, mediaAside, canAttachMedia, mediaFolds, MEDIA_FOLD_MS } from "../../shell/modules/island/islandGestures.mjs";
import { surface } from "../helpers/surfaces.mjs";

const root = resolve(import.meta.dir, "../..");

describe("islandGestures", () => {
    test("lockAxis stays unlocked below threshold and locks to dominant axis", () => {
        expect(lockAxis(3, 4, "")).toBe("");
        expect(lockAxis(-10, 3, "")).toBe("x");
        expect(lockAxis(3, 12, "")).toBe("y");
        expect(lockAxis(2, 40, "x")).toBe("x");
        expect(lockAxis(-40, 2, "y")).toBe("y");
    });

    test("a capsule: left or up dismisses, sideways steps a carousel, down opens", () => {
        const left = { axis: "x", way: 1, dismissible: true }, up = { axis: "y", way: -1, dismissible: true };
        expect(pillAct(left)).toBe("dismiss");
        expect(pillAct({ ...left, dismissible: false })).toBe("none");
        expect(pillAct({ ...left, way: -1 })).toBe("none");
        expect(pillAct({ ...left, carousel: true, way: -1 })).toBe("next");
        expect(pillAct({ ...left, carousel: true })).toBe("prev");
        expect(pillAct(up)).toBe("dismiss");
        expect(pillAct({ ...up, dismissible: false })).toBe("none");
        expect(pillAct({ ...up, way: 1 })).toBe("open");
    });

    test("notchSwipeOutcome hands the music over, restoring only toward a side with hidden capsules", () => {
        const base = { axis: "x", rawX: 0, vx: 0, hasHidden: false, mediaOnStage: true, mediaDetached: false, splitOn: true, swipeThreshold: 40, swipeFlick: 0.45 };
        expect(notchSwipeOutcome({ ...base, rawX: -30 })).toBe("detachMedia");
        expect(notchSwipeOutcome({ ...base, rawX: -30, splitOn: false })).toBe("none");
        expect(notchSwipeOutcome({ ...base, rawX: 30, hasHidden: true, mediaDetached: true })).toBe("attachMedia");
        expect(notchSwipeOutcome({ ...base, rawX: 30, hasHidden: true, hiddenRight: 1, hiddenLeft: 0, mediaOnStage: false })).toBe("restoreRight");
        expect(notchSwipeOutcome({ ...base, rawX: 30, hasHidden: true, hiddenRight: 0, hiddenLeft: 1, mediaOnStage: false })).toBe("none");
        expect(notchSwipeOutcome({ ...base, rawX: -30, hasHidden: true, hiddenLeft: 1, hiddenRight: 0, mediaOnStage: false })).toBe("restoreLeft");
        expect(notchSwipeOutcome({ ...base, rawX: -30, hasHidden: true, hiddenLeft: 0, hiddenRight: 1, mediaOnStage: false })).toBe("none");
        expect(notchSwipeOutcome({ ...base, rawX: -30, hasHidden: true, mediaOnStage: false })).toBe("restoreHidden");
        expect(notchSwipeOutcome({ ...base, rawX: 30, hasHidden: false, mediaDetached: true })).toBe("attachMedia");
        expect(notchSwipeOutcome({ ...base, axis: "y", rawX: 60, hasHidden: true })).toBe("none");
    });

    test("IslandSplit supports swipe-up/left dismiss, state-key auto-reappear, hideable Agents pill, and compact media pill", () => {
        const split = surface("shell/modules/island/IslandSplit.qml");
        expect(split).toContain('property string agentsHiddenKey: ""');
        expect(split).toContain("function restoreHidden()");
        expect(split).toContain("function restoreSide(side)");
        expect(split).toContain("HiddenBud");
        expect(split).toContain("IslandGestures.pillAct");
        expect(split).toContain("id: musicPillBars");
    });

    test("IslandRest wires horizontal swipe through IslandBar.sideSwipe", () => {
        const rest = surface("shell/modules/island/IslandRest.qml");
        const bar = surface("shell/modules/island/IslandBar.qml");
        expect(bar).toContain("win.sideSwipe(drag.travel * drag.outX");
        expect(bar).toContain("IslandGestures.notchSwipeOutcome");
        expect(bar).toContain("function sideSwipe(");
        expect(bar).toContain("split.restoreSide(");
    });

    test("the music capsule: swipe left merges it into the notch, up hides it, down opens Now Playing", () => {
        const music = { axis: "x", way: 1, dismissible: true, mergeable: true };
        expect(pillAct(music)).toBe("merge");
        expect(pillAct({ ...music, carousel: true })).toBe("merge");
        expect(pillAct({ ...music, carousel: true, way: -1 })).toBe("next");
        expect(pillAct({ ...music, mergeable: false })).toBe("dismiss");
        expect(pillAct({ ...music, axis: "y", way: -1 })).toBe("dismiss");
        expect(pillAct({ ...music, axis: "y" })).toBe("open");
    });

    test("the notch only takes the music back where it can stay (the screen you're on)", () => {
        const base = { axis: "x", rawX: 30, vx: 0, hasHidden: false, mediaOnStage: false, mediaDetached: true, splitOn: true, swipeThreshold: 40, swipeFlick: 0.45 };
        expect(notchSwipeOutcome({ ...base, canAttach: true })).toBe("attachMedia");
        expect(notchSwipeOutcome({ ...base, canAttach: false })).toBe("none");
    });

    test("a screen you aren't on keeps its notch for the time: its music is always in the capsule", () => {
        expect(mediaAside({ split: true, detached: false, focused: false })).toBe(true);
        expect(mediaAside({ split: true, detached: false, focused: true })).toBe(false);
        expect(mediaAside({ split: true, detached: true, focused: true })).toBe(true);
        expect(mediaAside({ split: false, detached: true, focused: false })).toBe(false);
        expect(canAttachMedia({ split: true, detached: true, focused: false })).toBe(false);
        expect(canAttachMedia({ split: true, detached: true, focused: true })).toBe(true);
    });

    test("playing in the focused notch, the music hands itself aside after 10 s, waiting while you're on it", () => {
        const on = { split: true, focused: true, onStage: true, hovered: false, panel: false, grown: false, stale: false };
        expect(MEDIA_FOLD_MS).toBe(10000);
        expect(mediaFolds(on)).toBe(true);
        for (const k of ["hovered", "panel", "grown"]) expect(mediaFolds({ ...on, [k]: true })).toBe(false);
        for (const k of ["split", "focused", "onStage"]) expect(mediaFolds({ ...on, [k]: false })).toBe(false);
        const bar = surface("shell/modules/island/IslandBar.qml");
        expect(bar).toMatch(/interval: IslandGestures\.MEDIA_FOLD_MS/);
        expect(bar).toMatch(/running: IslandGestures\.mediaFolds\(/);
        expect(bar).toMatch(/onTriggered: win\.detachMedia\(\)/);
        expect(bar).toMatch(/readonly property bool mediaAside: IslandGestures\.mediaAside\(\{ split: splitOn, detached: mediaDetached, focused: focusedHere \}\)/);
        const rest = surface("shell/modules/island/IslandRest.qml");
        expect(rest).toMatch(/musicInPill: splitHere && \(!!bar\.mediaAside/);
        expect(rest).toMatch(/!bar\.mediaAside \? "media"/);
        const split = surface("shell/modules/island/IslandSplit.qml");
        expect(split).toMatch(/mergeable: !!split\.bar\.canAttachMedia/);
        expect(split).toMatch(/onMerged: if \(split\.bar\.attachMedia\) split\.bar\.attachMedia\(\)/);
    });

    test("dismissing the detached music capsule keeps mediaDetached latched so it never bounces back to the notch", () => {
        const split = surface("shell/modules/island/IslandSplit.qml");
        const musicBlock = split.slice(split.indexOf("id: musicPill"), split.indexOf("id: musicPillRow"));
        expect(musicBlock).toContain("onDismissed: { split.musicHiddenKey = split.musicKey; }");
        expect(musicBlock).not.toContain("mediaDetached = false");
    });

    test("the hover view and the glance fold on the island's own pull; only the glance also takes the wheel", () => {
        const hover = readFileSync(resolve(root, "shell/modules/island/IslandHover.qml"), "utf8");
        expect(hover).toMatch(/z: -1\n\s+PullHandler \{ pull: hover\.bar\.drag \}/);
        expect(hover).toMatch(/PullGrip \{\n\s+id: foldGrabber/);
        expect(hover).not.toMatch(/id: hoverWheel/);
        const glance = readFileSync(resolve(root, "shell/modules/island/IslandGlance.qml"), "utf8");
        expect(glance).toMatch(/acceptedButtons: Qt\.NoButton/);
        expect(glance).toMatch(/PullHandler \{ pull: glance\.bar\.drag;/);
        expect(glance).toMatch(/glance\.bar\.drag\.wheel\(up\)/);
    });

    test("specific restore exposes restoreOne, hiddenItemsFor, and minimized-only Switcher shortcut", () => {
        const split = surface("shell/modules/island/IslandSplit.qml");
        expect(split).toContain("function restoreOne(");
        expect(split).toContain("function hiddenItemsFor(");
        expect(split).toContain("function pinHoverCard(");
        const switcher = readFileSync(resolve(root, "shell/services/Switcher.qml"), "utf8");
        expect(switcher).toContain("function beginMinimized(");
        expect(switcher).toContain("function restoreAddress(");
        const binds = readFileSync(resolve(root, "hypr/kuwai/binds.lua"), "utf8");
        expect(binds).toContain('kuwai("switch-minimized")');
    });
});
