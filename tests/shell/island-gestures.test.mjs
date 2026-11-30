import { describe, expect, test } from "bun:test";
import { readFileSync } from "node:fs";
import { resolve } from "node:path";
import { lockAxis, notchSwipeOutcome, pillSwipeOutcome } from "../../shell/modules/island/islandGestures.mjs";

const root = resolve(import.meta.dir, "../..");

describe("islandGestures", () => {
    test("lockAxis stays unlocked below threshold and locks to dominant axis", () => {
        expect(lockAxis(3, 4, "")).toBe("");
        expect(lockAxis(-10, 3, "")).toBe("x");
        expect(lockAxis(3, 12, "")).toBe("y");
        expect(lockAxis(2, 40, "x")).toBe("x");
        expect(lockAxis(-40, 2, "y")).toBe("y");
    });

    test("pillSwipeOutcome dismisses on swipe up/left, steps carousel on horizontal swipe, and opens on pull down", () => {
        const base = { axis: "x", rawX: 0, rawY: 0, pullY: 0, vx: 0, vy: 0, pullLine: 32, dismissible: true, swipeThreshold: 40, swipeFlick: 0.45 };
        expect(pillSwipeOutcome({ ...base, rawX: -30 })).toBe("dismiss");
        expect(pillSwipeOutcome({ ...base, vx: -300 })).toBe("dismiss");
        expect(pillSwipeOutcome({ ...base, rawX: -30, dismissible: false })).toBe("none");
        expect(pillSwipeOutcome({ ...base, rawX: 30 })).toBe("none");
        expect(pillSwipeOutcome({ ...base, carousel: true, rawX: 28 })).toBe("next");
        expect(pillSwipeOutcome({ ...base, carousel: true, rawX: -28 })).toBe("prev");
        expect(pillSwipeOutcome({ ...base, axis: "y", rawY: -24 })).toBe("dismissUp");
        expect(pillSwipeOutcome({ ...base, axis: "y", vy: -320 })).toBe("dismissUp");
        expect(pillSwipeOutcome({ ...base, axis: "y", rawY: -24, dismissible: false })).toBe("none");
        expect(pillSwipeOutcome({ ...base, axis: "y", pullY: 36 })).toBe("open");
        expect(pillSwipeOutcome({ ...base, axis: "y", vy: 600 })).toBe("open");
    });

    test("notchSwipeOutcome detaches media on swipe left and restores hidden capsules or attaches media on swipe right", () => {
        const base = { axis: "x", rawX: 0, vx: 0, hasHidden: false, mediaOnStage: true, mediaDetached: false, splitOn: true, swipeThreshold: 40, swipeFlick: 0.45 };
        expect(notchSwipeOutcome({ ...base, rawX: -30 })).toBe("detachMedia");
        expect(notchSwipeOutcome({ ...base, rawX: -30, splitOn: false })).toBe("none");
        expect(notchSwipeOutcome({ ...base, rawX: 30, hasHidden: true, mediaDetached: true })).toBe("restoreHidden");
        expect(notchSwipeOutcome({ ...base, rawX: 30, hasHidden: false, mediaDetached: true })).toBe("attachMedia");
        expect(notchSwipeOutcome({ ...base, axis: "y", rawX: 60, hasHidden: true })).toBe("none");
    });

    test("IslandSplit supports swipe-up/left dismiss, state-key auto-reappear, hideable Agents pill, and compact media pill", () => {
        const split = readFileSync(resolve(root, "shell/modules/island/IslandSplit.qml"), "utf8");
        expect(split).toContain('property string agentsHiddenKey: ""');
        expect(split).toContain("function restoreHidden()");
        expect(split).toContain("IslandGestures.pillSwipeOutcome");
        expect(split).toContain("id: musicPillBars");
    });

    test("IslandRest wires horizontal swipe-left media detach and swipe-right restore", () => {
        const rest = readFileSync(resolve(root, "shell/modules/island/IslandRest.qml"), "utf8");
        expect(rest).toContain("IslandGestures.notchSwipeOutcome");
        expect(rest).toContain("bar.restoreSplit()");
        expect(rest).toContain("bar.mediaDetached");
    });
});
