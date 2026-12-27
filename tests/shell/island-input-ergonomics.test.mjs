import { describe, expect, test } from "bun:test";
import { readFileSync } from "node:fs";
import { join } from "node:path";
import { continuous, accumulate, hitRow, rowLook, WHEEL_IDLE_MS } from "../../shell/components/wheelPick.mjs";
import { range, contentYAt, dragTo, trackFraction } from "../../shell/components/scrollHint.mjs";
import { surfaceFiles } from "../helpers/surfaces.mjs";

const ROOT = join(import.meta.dir, "..", "..");
const code = f => surfaceFiles(f).map(p => readFileSync(join(ROOT, p), "utf8")).join("\n").split("\n").filter(l => !l.trim().startsWith("//")).join("\n");

describe("wheel picker: the wheel and the pointer", () => {
    test("a touchpad is continuous, a mouse wheel steps even when it also sends pixels", () => {
        expect(continuous(-12, 0, 0)).toBe(true);
        expect(continuous(-3, -15, 2)).toBe(true);
        expect(continuous(-15, -120, 0)).toBe(false);
        expect(continuous(0, -120, 0)).toBe(false);
    });

    test("rows commit as soon as a whole one is crossed, and a stale remainder is dropped", () => {
        let s = accumulate(0, 0, 1, 1000);
        expect(s).toEqual({ rows: 1, acc: 0, at: 1000 });
        s = accumulate(0, 1000, 0.6, 1010);
        expect(s.rows).toBe(0);
        s = accumulate(s.acc, s.at, 0.6, 1020);
        expect(s.rows).toBe(1);
        expect(s.acc).toBeCloseTo(0.2);
        const late = accumulate(0.9, 1000, 0.2, 1000 + WHEEL_IDLE_MS + 1);
        expect(late.rows).toBe(0);
        expect(late.acc).toBeCloseTo(0.2);
        expect(accumulate(-0.5, 1000, -0.6, 1050).rows).toBe(-1);
        expect(accumulate(0, 0, 15 / 120, 10).rows).toBe(0);
    });

    test("a click picks the row drawn under it, never past the visible ones", () => {
        const h = 36;
        expect(hitRow(0, 7, 7, h, 5)).toBe(7);
        expect(hitRow(rowLook(1, h, 5).y, 7, 7, h, 5)).toBe(8);
        expect(hitRow(rowLook(-2, h, 5).y, 7, 7, h, 5)).toBe(5);
        expect(hitRow(h * 2.5, 7, 7, h, 5)).toBe(9);
        expect(hitRow(-h * 2.5, 7, 7, h, 5)).toBe(5);
        expect(hitRow(rowLook(1, h, 5).y + 2, 7.4, 8, h, 5)).toBe(8);
    });
});

describe("scroll hint: the track and the thumb", () => {
    const f = { contentHeight: 1000, height: 200, topMargin: 20, bottomMargin: 30, originY: 50 };

    test("the scroll range counts margins and origin", () => {
        expect(range(f)).toEqual({ lo: 30, hi: 880 });
        expect(range({ contentHeight: 100, height: 200 })).toEqual({ lo: 0, hi: 0 });
    });

    test("a click on the track goes to that place, a drag follows the thumb", () => {
        expect(contentYAt(0, f)).toBe(30);
        expect(contentYAt(1, f)).toBe(880);
        expect(contentYAt(0.5, f)).toBe(455);
        expect(trackFraction(12, 200, 24)).toBe(0);
        expect(trackFraction(188, 200, 24)).toBe(1);
        expect(trackFraction(100, 200, 24)).toBeCloseTo(0.5);
        expect(dragTo(30, 176, 176, f)).toBe(880);
        expect(dragTo(455, -1000, 176, f)).toBe(30);
        expect(dragTo(100, 10, 0, f)).toBe(100);
    });
});

describe("source: what the island and controls promise", () => {
    test("a fullscreen window keeps the resting island under it, mic or camera on", () => {
        const bar = code("shell/modules/island/IslandBar.qml");
        const over = bar.match(/readonly property bool overFilm:[^\n]*/)[0];
        const rest = bar.match(/readonly property bool filmRest:[^\n]*/)[0];
        expect(over).not.toContain("filmRest");
        expect(rest).not.toContain("micInUse");
        expect(rest).not.toContain("camInUse");
    });

    test("over a fullscreen window the corner dot says mic and camera apart", () => {
        const dot = code("shell/modules/island/PrivacyOverFilm.qml");
        expect(code("shell/modules/island/IslandBar.qml")).toContain("Activities.micInUse");
        expect(code("shell/modules/island/IslandBar.qml")).toContain("Activities.camInUse");
        expect(dot).toContain("Theme.green");
        expect(dot).toContain("Theme.orange");
        expect(dot).not.toMatch(/wanted:\s*Meeting\.active/);
    });

    test("paused music stays until its player closes or it is dismissed", () => {
        for (const f of ["shell/modules/island/IslandRest.qml", "shell/modules/island/IslandSplit.qml", "shell/modules/island/IslandBar.qml"])
            expect(code(f)).not.toMatch(/pauseStale/i);
        const rest = code("shell/modules/island/IslandRest.qml");
        expect(rest).toMatch(/else if \(way < 0\) rest\.pullDown\(p\.x, p\.y\);/);
        expect(rest).toContain("if (musicSides) { Island.open(\"media\"");
        expect(code("shell/modules/island/IslandBar.qml")).toContain("restRow.musicSides && restRow.musicHovered");
    });

    test("a hover preview has a grace and never folds while it grows", () => {
        const bar = code("shell/modules/island/IslandBar.qml");
        const out = bar.slice(bar.indexOf("id: previewOut"), bar.indexOf("Island.close();", bar.indexOf("id: previewOut")));
        expect(out).toContain("Theme.hoverLeaveMs + Theme.durBase");
        expect(out).toContain("!sh.settled");
    });

    test("holding Super opens the shortcuts to stay; only a key during the hold closes them on release", () => {
        const keys = code("shell/modules/Shortcuts.qml");
        expect(keys).toContain("Island.open(\"keys\", Screens.focusedName, \"key\")");
        expect(keys).toContain("onPressed: if (Island.panel === \"keys\") Island.close()");
    });

    test("the focus ring never trusts a reason a plain Item does not have", () => {
        const ring = code("shell/components/FocusRing.qml");
        expect(ring).not.toContain("focusReason");
        expect(ring).toContain("FocusVia.keyed(focusOf)");
        const via = code("shell/config/FocusVia.qml");
        expect(via).toContain("item.focusReason !== undefined");
        expect(via).toContain("PointHandler");
    });

    test("a slider takes the wheel at once, unless its page is still scrolling", () => {
        const slider = code("shell/components/Slider.qml");
        expect(slider).not.toContain("wheelArm");
        expect(slider).not.toContain("wheelReady");
        expect(slider).toContain("s.pageMoving()");
    });

    test("wheel columns take the pointer across their whole width", () => {
        expect(code("shell/components/DurationWheel.qml")).toMatch(/id: picker\s+anchors\.fill: parent/);
        const time = code("shell/components/TimeWheel.qml");
        expect(time).toContain("width: cols.hourEnd");
        expect(time).toContain("x: cols.hourEnd");
        expect(code("shell/components/WheelPicker.qml")).not.toContain("settleTrack");
    });
});
