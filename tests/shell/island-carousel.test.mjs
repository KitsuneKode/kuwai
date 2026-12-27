import { describe, expect, test } from "bun:test";
import { readFileSync } from "node:fs";
import { resolve } from "node:path";
import {
    clampIndex,
    stepIndex,
    shortAgent,
    formatWait,
    agentStackSummary,
    waitingSummary,
    onlyNeeded,
    agentFanRows,
    asksGrew
} from "../../shell/modules/island/islandCarousel.mjs";
import { carouselLimits } from "../../shell/services/limits.mjs";
import { pillAct } from "../../shell/modules/island/islandGestures.mjs";
import { surface } from "../helpers/surfaces.mjs";

const ROOT = resolve(import.meta.dir, "../..");

describe("only what needs you", () => {
    const sess = (key, agent, state) => ({ key, agent, state, t: 1 });
    test("work under way is left out, and a finished run is counted behind it", () => {
        const every = agentStackSummary([sess("a", "claude", "working"), sess("b", "codex", "done"), sess("c", "devin", "working")], 3);
        expect(every.status).toBe("working");
        const calm = waitingSummary(every);
        expect(calm).toMatchObject({ status: "done", done: 3, total: 3, working: 0 });
        expect(calm.avatars.map(a => a.agent)).toEqual(["codex"]);
    });
    test("nothing shows while agents only work", () => {
        expect(waitingSummary(agentStackSummary([sess("a", "claude", "working")], 0))).toMatchObject({ status: "", total: 0, avatars: [] });
    });
    test("a question comes before a failure and a finish", () => {
        const s = [sess("a", "claude", "done"), sess("b", "codex", "error"), sess("c", "devin", "needs")];
        expect(waitingSummary(agentStackSummary(s, 1)).status).toBe("needs");
        expect(waitingSummary(agentStackSummary(s.slice(0, 2), 1)).status).toBe("error");
    });
    test("finished runs without a session still count", () => {
        expect(waitingSummary(agentStackSummary([], 2))).toMatchObject({ status: "done", total: 2, done: 2 });
    });
    test("limits and plain update news wait inside, warnings and your own things stay", () => {
        const all = { music: true, agents: true, sys: true, updates: true, limits: true, shelf: true, caffeine: true };
        const idle = { updating: false, reviewRestart: false, chosenAwake: false, awakeNews: false };
        expect(onlyNeeded(all, idle)).toEqual({ music: true, agents: true, sys: true, updates: false, limits: false, shelf: true, caffeine: false });
        expect(onlyNeeded(all, { ...idle, updating: true }).updates).toBe(true);
        expect(onlyNeeded(all, { ...idle, reviewRestart: true }).updates).toBe(true);
        expect(onlyNeeded(all, { ...idle, chosenAwake: true }).caffeine).toBe(true);
        expect(onlyNeeded({ ...all, updates: false, caffeine: false }, { updating: true, reviewRestart: true, chosenAwake: true, awakeNews: true })).toMatchObject({ updates: false, caffeine: false });
    });
    test("at rest nothing beside the clock repeats a movement", () => {
        const split = surface("shell/modules/island/IslandSplit.qml");
        expect(split).not.toContain("askReminderTimer");
        expect(split).toContain("on: split.on && !split.calm");
        expect(readFileSync(resolve(ROOT, "shell/modules/island/IslandRestRight.qml"), "utf8")).not.toContain("Animation.Infinite");
    });
});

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

    test("shortAgent and formatWait name the agent and how long it waited", () => {
        const now = 1_700_000_000_000;
        expect(shortAgent("devin", "")).toBe("Devin");
        expect(formatWait(now - 4 * 60000, now)).toBe("4m");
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
    });

    test("carousel gestures support swipe right to step", () => {
        expect(pillAct({ axis: "x", way: -1, dismissible: true, carousel: true })).toBe("next");
    });

    test("Moments leaves Needs-you to the split capsules only while they can show it", () => {
        const moments = readFileSync(resolve(ROOT, "shell/services/Moments.qml"), "utf8");
        expect(moments).toContain("readonly property bool splitOwnsNeeds: needsPrefs.split && !needsPrefs.tucked && needsPrefs.activities !== \"quiet\"");
        expect(moments).toContain("if (root.splitOwnsNeeds && (needs || st === \"done\" || st === \"limited\")) return;");
        expect(moments).toContain('if (tone !== "critical" && root.splitOwnsNeeds) return;');
        expect(moments).not.toContain("if (needs && Settings.islandSplit) return;");
    });

    test("the notch menu gives the keyboard back when you click another window", () => {
        const bar = surface("shell/modules/island/IslandBar.qml");
        expect(bar).toMatch(/PanelGrab \{\s*windows: \[win\]\s*active: win\.notchMenuOpen && win\.menuArmed && drag\.claims && !win\.panelHere/);
    });

    test("NotchMenu offers curated actions with keyboard and Esc support inside the notch", () => {
        const menu = readFileSync(resolve(ROOT, "shell/modules/island/NotchMenu.qml"), "utf8");
        for (const label of ["Settings", "Controls", "Themes & Wallpapers", "Quick Notes", "Keyboard Shortcuts", "Do Not Disturb", "Caffeine", "Updates", "Lock", "Power"]) {
            expect(menu).toContain(`text: "${label}"`);
        }
        expect(menu).toContain("Qt.Key_Escape");
        expect(menu).not.toContain("MenuSurface");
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

        const dupes = agentStackSummary([
            { key: "a1", agent: "antigravity", state: "needs", title: "One" },
            { key: "a2", agent: "antigravity", state: "working", title: "Two" }
        ], 0);
        expect(dupes.avatars.map(a => a.agent)).toEqual(["antigravity"]);

        const splitSrc = surface("shell/modules/island/IslandSplit.qml");
        expect(splitSrc).not.toContain("id: agentCount");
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

    test("the capsule shows only what finished since you last looked; the fan still lists every finished one", () => {
        const t3done = { key: "tT1", agent: "codex", state: "done", title: "Old run", t: 1000 };
        const fresh = { key: "tT2", agent: "claude", state: "done", title: "New run", t: 9000 };
        expect(agentStackSummary([t3done], 0)).toMatchObject({ status: "", total: 0, done: 0 });
        expect(agentStackSummary([t3done, fresh], 1)).toMatchObject({ status: "done", total: 1, done: 1 });
        expect(agentStackSummary([t3done, fresh], 1).items.map(i => i.key)).toEqual(["tT2"]);
        expect(agentStackSummary([t3done, { key: "w", agent: "claude", state: "working" }], 0)).toMatchObject({ status: "working", total: 1 });
        expect(agentFanRows([t3done, fresh], 0, 6).rows.map(r => r.key)).toEqual(["tT1", "tT2"]);
    });

    test("every new ask blooms the capsule, also after the last one was answered", () => {
        const replay = lists => {
            let keys = [];
            const blooms = [];
            for (const l of lists) {
                const grew = asksGrew(keys, l);
                keys = l;
                blooms.push(grew);
            }
            return blooms;
        };
        expect(replay([["a"], [], ["b"]])).toEqual([true, false, true]);
        expect(replay([["a"], ["a"], ["a", "b"], ["b"]])).toEqual([true, false, true, false]);
        expect(replay([["a"], ["b"]])).toEqual([true, true]);
        expect(replay([["a"], [], ["a"]])).toEqual([true, false, true]);
    });
});
