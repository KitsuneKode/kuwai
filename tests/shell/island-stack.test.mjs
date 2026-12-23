import { describe, expect, test } from "bun:test";
import { readFileSync } from "node:fs";
import {
    arrangeStacks, stackOf, nextFront, stackDwell, stackTurns, calmTone, tour, turn,
    STACK_PRIORITY_MS, STACK_ROUTINE_MS
} from "../../shell/modules/island/islandCarousel.mjs";
import { functions } from "../helpers/qml.mjs";
import { surface } from "../helpers/surfaces.mjs";

const split = surface("shell/modules/island/IslandSplit.qml");
const sides = { agents: -1, music: -1, min: -1, sys: 1, updates: 1, limits: 1, custom: 1, caffeine: 1 };

describe("two a side, then a stack in the outer slot", () => {
    test("four fit directly, two each side, nothing stacked", () => {
        const plan = arrangeStacks(["agents", "music", "sys", "limits"], sides, 3, 3, 2);
        expect(plan.sides).toEqual({ agents: -1, music: -1, sys: 1, limits: 1 });
        expect(plan.stacks).toEqual({});
        expect(plan.overflow).toEqual([]);
    });

    test("a third on one side stacks with the least urgent, the urgent keep their own slots", () => {
        const plan = arrangeStacks(["sys", "agents", "music", "updates", "limits"], sides, 3, 3, 2);
        expect(plan.sides.sys).toBe(1);
        expect(plan.stacks["1"].members).toEqual(["updates", "limits"]);
        expect(plan.stacks["1"].front).toBe("updates");
        expect(plan.sides.updates).toBe(1);
        expect(plan.sides.limits).toBeUndefined();
        expect(plan.overflow).toEqual(["limits"]);
        expect(Object.keys(plan.sides).length).toBe(4);
    });

    test("a side never shows more than two, however much room it has", () => {
        const plan = arrangeStacks(["agents", "music", "min"], sides, 9, 0, 2);
        expect(Object.values(plan.sides).filter(s => s === -1).length).toBe(2);
        expect(plan.stacks["-1"].members).toEqual(["music", "min"]);
    });

    test("music never takes turns: a place of its own in quiet and full pills alike", () => {
        const quiet = arrangeStacks(["agents", "music", "sys"], sides, 3, 3, 1, {}, true, ["music"]);
        expect(quiet.sides).toEqual({ music: -1, agents: -1, sys: 1 });
        expect(quiet.stacks).toEqual({});
        const busy = arrangeStacks(["agents", "music", "min"], sides, 5, 3, 1, { "-1": "min" }, true, ["music"]);
        expect(busy.sides).toEqual({ music: -1, min: -1 });
        expect(busy.stacks["-1"].members).toEqual(["agents", "min"]);
        const full = arrangeStacks(["agents", "music", "min"], sides, 9, 0, 2, {}, false, ["music"]);
        expect(full.sides).toEqual({ music: -1, agents: -1 });
        expect(full.stacks["-1"].members).toEqual(["agents", "min"]);
    });

    test("music shares again only where a second capsule cannot fit", () => {
        const plan = arrangeStacks(["agents", "music"], sides, 1, 1, 1, {}, true, ["music"]);
        expect(plan.stacks["-1"].members).toEqual(["agents", "music"]);
    });

    test("one full side spills to the other while it has room", () => {
        const plan = arrangeStacks(["agents", "music", "min"], sides, 2, 2, 2);
        expect(plan.sides.min).toBe(1);
        expect(plan.stacks).toEqual({});
    });

    test("the front is kept by key as the stack turns, and a stack is never empty", () => {
        const keys = ["sys", "agents", "music", "updates", "limits", "caffeine"];
        const a = arrangeStacks(keys, sides, 3, 3, 2, { "1": "caffeine" });
        expect(a.stacks["1"].front).toBe("caffeine");
        expect(a.sides.caffeine).toBe(1);
        expect(a.sides.updates).toBeUndefined();
        const gone = arrangeStacks(keys, sides, 3, 3, 2, { "1": "nothing-here" });
        expect(gone.stacks["1"].front).toBe(gone.stacks["1"].members[0]);
    });

    test("no room either side: one stack below the notch with everything", () => {
        const plan = arrangeStacks(["sys", "agents", "music"], sides, 0, 0, 2);
        expect(plan.stacks["0"].members).toEqual(["sys", "agents", "music"]);
        expect(plan.sides.sys).toBe(0);
        expect(plan.overflow).toEqual(["agents", "music"]);
    });

    test("stackOf finds a capsule's stack and side; nextFront wraps both ways", () => {
        const plan = arrangeStacks(["sys", "updates", "limits", "custom"], sides, 0, 2, 2);
        expect(stackOf(plan, "custom").side).toBe(1);
        expect(stackOf(plan, "sys")).toBeNull();
        expect(nextFront(["a", "b", "c"], "c", 1)).toBe("a");
        expect(nextFront(["a", "b", "c"], "a", -1)).toBe("c");
        expect(nextFront([], "a", 1)).toBe("");
    });
});

describe("taking turns, weighted by what matters", () => {
    test("what asks for you stays in front twice as long", () => {
        expect(STACK_PRIORITY_MS).toBe(9000);
        expect(STACK_ROUTINE_MS).toBe(4500);
        expect(stackDwell("sys", ["sys", "agents"])).toBe(9000);
        expect(stackDwell("updates", ["sys"])).toBe(4500);
    });

    test("never under the pointer, with its card out, when not seen, or with reduced motion", () => {
        const base = { on: true, atRest: true, hovered: false, card: false, locked: false, off: false, saver: false, reduceMotion: false };
        expect(stackTurns(base)).toBe(true);
        for (const k of ["hovered", "card", "locked", "off", "saver", "reduceMotion", "rehearsing"]) expect(stackTurns({ ...base, [k]: true })).toBe(false);
        expect(stackTurns({ ...base, atRest: false })).toBe(false);
    });

    test("the split island wires the stack: no +N pill, turns per side, steps on scroll and swipe, fans out on hover", () => {
        expect(split).not.toMatch(/id: morePill/);
        expect(split).not.toMatch(/"\+" \+ Math\.max/);
        expect(split).toMatch(/IslandCarousel\.arrangeStacks\(priorityKeys, sideOf, leftSlots, rightSlots, perSide, Object\.assign\(\{\}, stackFronts, engagedFront\), quiet, \["music"\]\)/);
        expect(split).toMatch(/readonly property int marks: Island\.rehearseHover === "held" \? 8 : quiet \? 2 : 4/);
        expect(split).toContain("StackRotation {");
        expect(split).toContain("split.bar.near || split.bar.hovered");
        expect(split).toContain("!!split.engagedPill");
        expect(split).toMatch(/MouseArea \{\s*parent: hitTarget\s*anchors\.fill: parent\s*enabled: pill\.enabled && pill\.cycles\s*acceptedButtons: Qt\.NoButton/);
        expect(split).toMatch(/carousel: pill\.cycles,/);
        expect(split).toMatch(/if \(stacked\) split\.stepStack\(stack\.side, delta\)/);
        expect(split).toMatch(/readonly property string pillHoverKind: hoverStackSide !== 2 \? "stack"/);
        expect(split).toMatch(/if \(row\.stackKey\) split\.pillOf\(row\.stackKey\)\.activate\(\)/);
        expect(split).toMatch(/model: pill\.stackDepth\s*SquirclePill \{/);
        expect(split).not.toMatch(/readonly property int layer:/);
    });

    test("news and warnings are two capsules: updates calm, warnings in their tone", () => {
        const pills = split.match(/readonly property var pills: \[([^\]]*)\]/)[1];
        expect(pills).toContain("updatesPill");
        expect(pills).not.toContain("morePill");
        const sys = split.slice(split.indexOf("id: sysPill"), split.indexOf("id: updatesPill"));
        expect(sys).toMatch(/showUpdates: false/);
        expect(sys).toMatch(/attention: Alerts\.active\.some\(a => !split\.quiet \|\| a\.level === "crit"\)/);
        const upd = split.slice(split.indexOf("id: updatesPill"), split.indexOf("id: caffeinePill"));
        expect(upd).toMatch(/showWarn: false/);
        expect(upd).not.toMatch(/tone:|attention: true/);
        const marks = readFileSync(new URL("../../shell/modules/island/SysMarks.qml", import.meta.url), "utf8");
        expect(marks).toMatch(/readonly property bool any: news \|\| warns \|\| \(showLimit && Limits\.markShown\)/);
    });
});

describe("glows are for what asks for you", () => {
    test("the music capsule's tone is cool glass, never a white ring, and has no halo", () => {
        const white = calmTone(1, 1, 1);
        expect(Math.max(white.r, white.g, white.b)).toBeLessThanOrEqual(0.8 + 1e-9);
        expect(white.a).toBeGreaterThanOrEqual(0.26);
        expect(white.a).toBeLessThanOrEqual(0.35);
        const red = calmTone(0.9, 0.1, 0.1);
        expect(red.r).toBeGreaterThan(red.g);
        expect(red.a).toBeCloseTo(0.32, 5);
        const music = split.slice(split.indexOf("id: musicPill"), split.indexOf("id: musicPillRow"));
        expect(music).toMatch(/attention: false/);
        expect(music).toMatch(/IslandCarousel\.calmTone\(/);
        expect(music).not.toMatch(/tone: Media\.playing \? Media\.artColor/);
    });

    test("agents glow only waiting or failed", () => {
        const agents = split.slice(split.indexOf("id: agentsPill"), split.indexOf("id: agentsContent"));
        expect(agents).toMatch(/attention: split\.agentsStatus === "needs" \|\| split\.agentsStatus === "error"/);
    });
});

test("quiet sides keep system and quota together even when work disappears", () => {
    for (const keys of [["agents","sys","limits"], ["sys","limits"], ["sys","limits","updates","min"]]) {
        const plan = arrangeStacks(keys, sides, 4, 4, 1, {}, true);
        expect(plan.sides.sys).toBe(1);
        expect(plan.stacks[1].members).toContain("limits");
        expect(Object.keys(plan.sides).length).toBeLessThanOrEqual(2);
        expect([...Object.keys(plan.sides), ...plan.overflow].sort()).toEqual(keys.slice().sort());
    }
    expect(arrangeStacks(["sys","limits"], sides, 2, 0, 1, {}, true).sides.sys).toBe(-1);
    expect(arrangeStacks(["sys","limits"], sides, 1, 1, 1, {1:"limits"}, true).sides.limits).toBe(1);
});

test("the engaged item stays put when a critical alert arrives, then gives way", () => {
    const items = ["sys", "agents", "limits", "music"];
    const user = {"-1":"music"};
    const engaged = {1:"limits"};
    const held = arrangeStacks(items, sides, 1, 1, 1, {...user, ...engaged}, true);
    expect(held.sides).toEqual({music:-1, limits:1});
    expect(held.stacks[1].members).toContain("sys");
    expect(arrangeStacks(items, sides, 1, 1, 1, user, true).sides).toEqual({music:-1, sys:1});
});

describe("a shared turn for left, right and the narrow fallback", () => {
    const pair = (front, ...others) => ({front, members:[front, ...others]});
    test("a change shows each item once and settles on its primary, alternating sides", () => {
        const stacks = {"-1":pair("agents","music"),"1":pair("sys","updates","limits")};
        const plans = Object.fromEntries(Object.entries(stacks).map(([side,s])=>[side,tour(s,[])]));
        const shown = [];
        let prev = 0;
        for (let i=0; i<8; i++) {
            const move = turn(stacks,plans,[],prev,"changes");
            if (!move) break;
            prev = move.side;
            shown.push(move.key);
            stacks[prev].front=move.key;
            plans[prev].shift();
        }
        expect(shown).toEqual(["music","updates","agents","limits","sys"]);
        expect(turn(stacks,plans,[],prev,"changes")).toBeNull();
        expect(turn(stacks,plans,[],prev,"always")).toEqual({side:-1,key:"music"});
        expect(turn(stacks,plans,[],prev,"manual")).toBeNull();
    });
    test("an urgent lane stays put without freezing the other side", () => {
        const stacks = {"-1":pair("agents","music"),"1":pair("sys","updates")};
        expect(tour(stacks[1],["sys"])).toEqual([]);
        expect(turn(stacks,{},["sys"],0,"always")).toEqual({side:-1,key:"music"});
        expect(turn(stacks,{},["agents","sys"],1,"always")).toBeNull();
        expect(turn({0:pair("music","updates")},{},[],0,"always")).toEqual({side:0,key:"updates"});
        expect(turn(stacks,{1:["gone"]},[],0,"changes")).toBeNull();
    });
});


test("a pill resets live springs on reveal and skips partially destroyed springs", () => {
    const calls = [];
    const spring = key => ({ alive: true, target: 7, snap(n) { calls.push([key, n]); } });
    const state = functions("shell/modules/island/SplitPill.qml", ["resetOnReveal"], {
        out: false, wv: { alive: true }, pull: spring("y"), swipeX: spring("x")
    });
    state.resetOnReveal();
    expect(calls).toEqual([]);
    state.wv.settle = () => calls.push("width");
    state.pull.alive = false;
    state.resetOnReveal();
    expect(calls).toEqual([]);
    state.pull.alive = true;
    state.resetOnReveal();
    expect(calls).toEqual(["width", ["y", 0], ["x", 0]]);
    state.out = true;
    state.resetOnReveal();
    expect([state.pull.target, state.swipeX.target, calls.length]).toEqual([0, 0, 3]);
    state.swipeX = null;
    expect(() => state.resetOnReveal()).not.toThrow();
});
