import { describe, expect, test } from "bun:test";
import { readFileSync } from "node:fs";
import { countText, detail, extra, keyAction, markText, nameOf, read, tabName, takesOver, toScreen } from "../../shell/services/agentDesktops.mjs";
import { awakeReasons } from "../../shell/services/idleLadder.mjs";

const src = p => readFileSync(new URL("../../" + p, import.meta.url), "utf8");
const one = { id: "k7q2", agent: "claude", folder: "shop", net: false, tools: false, since: 1000, w: 1280, h: 800 };

describe("the index the helper writes", () => {
    test("reads what is there and drops what isn't a desktop", () => {
        const text = JSON.stringify({ v: 1, desktops: [one, { id: "../x", w: 1, h: 1 }, { id: "ok", w: 0, h: 5 }, null] });
        expect(read(text)).toEqual([one]);
        for (const bad of ["", "{", "[]", "null", '{"v":2,"desktops":[]}', '{"v":1}']) expect(read(bad)).toEqual([]);
    });
});

describe("starting one from the panel", () => {
    test("only what the helper found, and its own reason for a failure", () => {
        const text = JSON.stringify({ v: 1, desktops: [], startable: ["opencode", "../sh", 3], failed: { at: 12.5, message: "x".repeat(300) } });
        expect(extra(text).startable).toEqual(["opencode"]);
        expect(extra(text).failedAt).toBe(12.5);
        expect(extra(text).failed.length).toBe(200);
        for (const bad of ["", "{", "null", "[]", '{"startable":"x","failed":{"message":4}}']) expect(extra(bad)).toEqual({ startable: [], failed: "", failedAt: 0 });
    });
});

describe("touching the picture while only watching", () => {
    test("letters, Enter and Space take it; keys that move through the panel don't", () => {
        for (const e of [{ key: 65, text: "a" }, { key: 16777220, text: "\r" }, { key: 32, text: " " }]) expect(takesOver(e)).toBe(true);
        for (const e of [{ key: 16777217, text: "\t" }, { key: 16777216, text: "\u001b" }, { key: 16777235, text: "" }, { key: 65, text: "a", ctrl: true }, { key: 49, text: "1", alt: true }])
            expect(takesOver(e)).toBe(false);
    });
    test("a press or the wheel takes it before anything is sent, and that press isn't passed on", () => {
        const panel = src("shell/modules/island/DesktopsPanel.qml");
        expect(panel).toContain("onPressed: e => { taking = !dp.held; if (taking) dp.take();");
        expect(panel).toContain("if (taking) return;");
        expect(panel).toContain("onWheel: e => { if (!dp.held) { dp.take(); return; }");
        expect(panel).toMatch(/enabled: dp\.frame !== ""\n\s+property bool taking/);
    });
});

describe("what the island and the lock say", () => {
    test("the lock says how many, and nothing else", () => {
        expect([0, 1, 3].map(countText)).toEqual(["", "1 agent desktop running", "3 agent desktops running"]);
        const lock = src("shell/modules/lock/LockView.qml") + src("shell/modules/lock/LockFace.qml") + src("shell/modules/lock/LockIsland.qml") + src("shell/modules/lock/LockCorner.qml");
        const uses = [...lock.matchAll(/AgentDesktops\.(\w+)/g)].map(m => m[1]);
        expect(uses.length).toBeGreaterThan(0);
        expect(uses.every(u => u === "count" || u === "countText")).toBe(true);
    });
    test("the island names one agent, counts more", () => {
        expect(markText([])).toBe("");
        expect(markText([one])).toBe("Claude has a desktop open, apart from yours · click to look");
        expect(markText([one, one])).toStartWith("2 agents have");
        const two = [one, { ...one, id: "b", agent: "codex" }, { ...one, id: "c", agent: "codex" }];
        expect(two.map((_, i) => tabName(two, i))).toEqual(["Claude", "Codex 1", "Codex 2"]);
        expect(nameOf("zed")).toBe("Zed");
        expect(nameOf("")).toBe("An agent");
    });
    test("says what it can see", () => {
        expect(detail(one, 1000 + 125 * 60)).toBe("Sees shop · no network · 2 h 5 min");
        expect(detail({ ...one, folder: "", net: true }, 1010)).toBe("Sees none of your files · network on · just started");
        expect(detail({ ...one, tools: true }, 1010)).toContain("Sees shop and your own tools");
        expect(detail({ ...one, folder: "", tools: true }, 1010)).toContain("Sees your own tools");
    });
});

describe("the person's keys and pointer, once they take over", () => {
    test("letters are text, everything else a chord", () => {
        expect(keyAction({ key: 65, text: "é" })).toEqual({ type: "text", text: "é" });
        expect(keyAction({ key: 76, text: "\f", ctrl: true })).toEqual({ type: "key", key: "CTRL+l" });
        expect(keyAction({ key: 84, text: "", ctrl: true, shift: true })).toEqual({ type: "key", key: "CTRL+SHIFT+t" });
        expect(keyAction({ key: 16777220, text: "\r" })).toEqual({ type: "key", key: "Return" });
        expect(keyAction({ key: 16777218, text: "", shift: true })).toEqual({ type: "key", key: "SHIFT+Tab" });
        expect(keyAction({ key: 16777268, text: "" })).toEqual({ type: "key", key: "F5" });
        expect(keyAction({ key: 16777248, text: "", shift: true })).toBeNull();
    });
    test("a point lands inside the screen", () => {
        expect(toScreen(360, 720, 1280)).toBe(640);
        expect(toScreen(-5, 720, 1280)).toBe(0);
        expect(toScreen(900, 720, 1280)).toBe(1279);
        expect(toScreen(10, 0, 1280)).toBe(0);
    });
    test("the viewer only runs while the panel is up and the session isn't away", () => {
        const p = src("shell/modules/island/DesktopsPanel.qml");
        expect(p).toMatch(/watching: d && !Saver\.sessionAway \? d\.id : ""/);
        expect(p).toMatch(/onWatchingChanged: \{ viewer\.running = false; frame = "";/);
    });
});

describe("lock as usual, keep the computer awake", () => {
    test("stays up for work, an open agent desktop or a tracked job", () => {
        expect(awakeReasons([], 0, false)).toEqual([]);
        expect(awakeReasons(["an agent is working"], 2, true)).toEqual(["an agent is working", "2 agent desktops are open", "a task is running"]);
    });
    test("the lock isn't held, and locking doesn't drop the job", () => {
        const caf = src("shell/services/Caffeine.qml"), jobs = src("shell/services/JobHolds.qml");
        expect(jobs).toContain('readonly property bool holdsLock: policy !== "awake"');
        expect(caf).toContain("jobActive: jobs.active && jobs.holdsLock");
        expect(caf).toMatch(/holdsUnlocked: Ladder\.caffeineHoldsUnlocked\(mode\) \|\| jobActive\n/);
        expect(caf).toContain("(!Saver.sessionAway || !holdsLock)");
    });
    test("the default stays Manual", () => {
        const s = JSON.parse(src("shell/config/settings-schema.json"));
        const row = (Array.isArray(s) ? s : s.settings).find(x => x.key === "idleJobHold");
        expect(row.default).toBe("manual");
        expect(row.enum).toEqual(["manual", "tests", "work", "awake"]);
    });
});
