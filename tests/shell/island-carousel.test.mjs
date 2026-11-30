import { describe, expect, test } from "bun:test";
import { readFileSync } from "node:fs";
import { resolve } from "node:path";
import {
    clampIndex,
    stepIndex,
    shortAgent,
    formatWait,
    agentPillText,
    agentHoverDetail,
    usageHoverDetail,
    reminderDue,
    agentStackSummary,
    agentFanRows
} from "../../shell/modules/island/islandCarousel.mjs";
import { carouselLimits } from "../../shell/services/limits.mjs";
import { pillSwipeOutcome, notchSwipeOutcome } from "../../shell/modules/island/islandGestures.mjs";

const ROOT = resolve(import.meta.dir, "../..");

describe("islandCarousel", () => {
    test("clampIndex and stepIndex wrap cleanly across bounds", () => {
        expect(clampIndex(0, 0)).toBe(0);
        expect(clampIndex(-1, 3)).toBe(2);
        expect(clampIndex(4, 3)).toBe(1);
        expect(stepIndex(0, 1, 3)).toBe(1);
        expect(stepIndex(2, 1, 3)).toBe(0);
        expect(stepIndex(0, -1, 3)).toBe(2);
        expect(stepIndex(0, 1, 1)).toBe(0);
    });

    test("agentPillText stays concise and agentHoverDetail includes task and wait time", () => {
        const now = 1_700_000_000_000;
        const item = { agent: "devin", title: "Execute the PR Program", word: "Needs you", t: now - 4 * 60000 };
        expect(shortAgent("devin", "")).toBe("Devin");
        expect(agentPillText(item)).toBe("Devin");
        expect(formatWait(now - 4 * 60000, now)).toBe("4m");
        const detail = agentHoverDetail(item, 0, 3, now);
        expect(detail).toContain("Devin · Execute the PR Program · waiting 4m");
        expect(detail).toContain("1/3");
    });

    test("carouselLimits merges resetting soon, exhausted, and approaching providers without duplicates", () => {
        const now = 1_700_000_000_000;
        const soonMs = 15 * 60000;
        const list = carouselLimits(
            [
                { key: "c1", id: "claude", brand: "claude.svg", tint: "#d97757", name: "Claude", account: "", resetsAt: now + 10 * 60000, windowLabel: "Session", source: "quota" },
                { key: "o1", id: "openai", brand: "openai.svg", tint: "#10a37f", name: "Codex", account: "", resetsAt: now + 90 * 60000, windowLabel: "Weekly", source: "quota" }
            ],
            [
                { key: "c2", id: "claude", brand: "claude.svg", tint: "#d97757", name: "Claude", account: "", resetsAt: now + 5 * 3600000, windowLabel: "Weekly", usedPct: 88, source: "quota" },
                { key: "g1", id: "gemini", brand: "googlegemini.svg", tint: "#4285f4", name: "Gemini", account: "", resetsAt: now + 3 * 3600000, windowLabel: "Daily", usedPct: 84, source: "quota" }
            ],
            [],
            now,
            soonMs
        );
        expect(list.map(x => [x.id, x.tone, x.label])).toEqual([
            ["claude", "soon", "10m"],
            ["openai", "out", "1h"],
            ["gemini", "near", "3h"]
        ]);
        const tip = usageHoverDetail(list[2], 2, 3, now);
        expect(tip).toContain("Gemini · Daily · 84% used · resets in 3h");
        expect(tip).toContain("3/3");
    });

    test("carousel gestures support swipe right to step and notch swipe priority", () => {
        expect(pillSwipeOutcome({
            axis: "x", rawX: 40, rawY: 0, pullY: 0, vx: 0, vy: 0,
            pullLine: 32, dismissible: true, carousel: true, swipeThreshold: 40, swipeFlick: 0.45
        })).toBe("next");
        expect(notchSwipeOutcome({
            axis: "x", rawX: 36, vx: 0, hasHidden: false, askCarousel: true, usageCarousel: true,
            mediaOnStage: false, mediaDetached: false, splitOn: true, swipeThreshold: 40, swipeFlick: 0.45
        })).toBe("nextAsk");
        expect(notchSwipeOutcome({
            axis: "x", rawX: 36, vx: 0, hasHidden: false, askCarousel: false, usageCarousel: true,
            mediaOnStage: false, mediaDetached: false, splitOn: true, swipeThreshold: 40, swipeFlick: 0.45
        })).toBe("nextUsage");
        expect(reminderDue(1000, 91000, 90000)).toBe(true);
        expect(reminderDue(1000, 30000, 90000)).toBe(false);
    });

    test("Moments leaves Needs-you to the split capsules only while they can show it", () => {
        const moments = readFileSync(resolve(ROOT, "shell/services/Moments.qml"), "utf8");
        expect(moments).toContain("readonly property bool splitOwnsNeeds: Settings.islandSplit && !Settings.islandTucked");
        expect(moments).toContain("if (needs && root.splitOwnsNeeds) return;");
        expect(moments).toContain('if (tone === "caution" && !/limit/.test(s) && root.splitOwnsNeeds) return;');
        expect(moments).not.toContain("if (needs && Settings.islandSplit) return;");
    });

    test("the notch menu gives the keyboard back when you click another window", () => {
        const bar = readFileSync(resolve(ROOT, "shell/modules/island/IslandBar.qml"), "utf8");
        expect(bar).toMatch(/HyprlandFocusGrab \{\s*windows: \[win\]\s*active: win\.notchMenuOpen && !win\.panelHere/);
    });

    test("NotchMenu offers all six actions with keyboard and Esc support", () => {
        const menu = readFileSync(resolve(ROOT, "shell/modules/island/NotchMenu.qml"), "utf8");
        for (const label of ["Settings", "Wi-Fi", "Bluetooth", "Sound", "Notifications", "Do Not Disturb"]) {
            expect(menu).toContain(`text: "${label}"`);
        }
        expect(menu).toContain("Qt.Key_Escape");
        expect(menu).toContain("origin.x: card.width / 2");
        expect(menu).toContain("origin.y: 0");
    });

    test("agentStackSummary caps overlapping avatars at 3, uses total count, and prioritizes single status dot", () => {
        const one = agentStackSummary([{ key: "a", agent: "claude", state: "working", title: "Lint" }], 0);
        expect(one.avatars.length).toBe(1);
        expect(one.total).toBe(1);
        expect(one.status).toBe("working");

        const six = agentStackSummary([
            { key: "1", agent: "claude", state: "working", title: "T1" },
            { key: "2", agent: "devin", state: "working", title: "T2" },
            { key: "3", agent: "antigravity", state: "working", title: "T3" },
            { key: "4", agent: "codex", state: "working", title: "T4" },
            { key: "5", agent: "cursor", state: "working", title: "T5" },
            { key: "6", agent: "gemini", state: "done", title: "T6" }
        ], 1);
        expect(six.avatars.length).toBe(3);
        expect(six.total).toBe(6);
        expect(six.status).toBe("working");

        const mixed = agentStackSummary([
            { key: "w1", agent: "claude", state: "working", title: "Build" },
            { key: "d1", agent: "codex", state: "done", title: "Tests" },
            { key: "n1", agent: "devin", state: "needs", title: "Approve PR", t: 1000 }
        ], 1);
        expect(mixed.status).toBe("needs");
        expect(mixed.avatars[0].agent).toBe("devin");
        expect(mixed.total).toBe(3);

        const doneOnly = agentStackSummary([{ key: "d1", agent: "claude", state: "done", title: "Done" }], 1);
        expect(doneOnly.status).toBe("done");
    });

    test("agentFanRows sorts needs-you first with concise labels", () => {
        const now = 1_700_000_000_000;
        const fan = agentFanRows([
            { key: "w1", agent: "claude", state: "working", title: "Refactor notch" },
            { key: "n1", agent: "devin", state: "needs", title: "Approve PR", t: now - 3 * 60000 },
            { key: "d1", agent: "antigravity", state: "done", title: "Audit passed" }
        ], now, 6);
        expect(fan.more).toBe(0);
        expect(fan.rows.map(r => [r.who, r.stateLabel])).toEqual([
            ["Devin", "Needs you · 3m"],
            ["Claude", "Working"],
            ["Agy", "Done"]
        ]);
    });
});
