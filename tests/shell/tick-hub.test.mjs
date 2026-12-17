import { describe, expect, test } from "bun:test";
import { readFileSync } from "node:fs";
import { functions } from "../helpers/qml.mjs";
import { SURFACES } from "../helpers/surfaces.mjs";

const read = p => readFileSync(new URL("../../" + p, import.meta.url), "utf8");
const tick = read("shell/services/Tick.qml");
const listener = read("shell/services/TickListener.qml");

function timerBlocks(source) {
    const out = [];
    for (const m of source.matchAll(/\bTimer\s*\{/g)) {
        let depth = 0, i = m.index + m[0].length - 1;
        for (; i < source.length; i++) {
            if (source[i] === "{") depth++;
            else if (source[i] === "}" && --depth === 0) break;
        }
        out.push(source.slice(m.index, i + 1));
    }
    return out;
}

const runningOf = id => {
    const block = timerBlocks(tick).find(b => b.includes("id: " + id));
    return block.match(/running: ([^;\n]+)/)[1].trim();
};

describe("the shared tick", () => {
    test("one timer per cadence, each counted by its listeners and asleep while the session is away", () => {
        expect(tick).toMatch(/^pragma Singleton/);
        expect(tick).toContain("readonly property bool awake: !Saver.sessionAway");
        expect(timerBlocks(tick)).toHaveLength(3);
        expect(runningOf("secondTimer")).toBe("root.secondListeners > 0 && root.awake");
        expect(runningOf("fiveSecondTimer")).toBe("root.fiveSecondListeners > 0 && root.awake");
        expect(runningOf("minuteTimer")).toBe("root.minuteListeners > 0 && root.awake");
        for (const signal of ["second", "fiveSeconds", "minute"]) expect(tick).toContain(`signal ${signal}()`);
    });

    test("nothing runs with nobody listening, nothing runs while away", () => {
        for (const id of ["secondTimer", "fiveSecondTimer", "minuteTimer"]) {
            const running = new Function("root", "return " + runningOf(id));
            for (const listeners of [0, 1, 3]) for (const awake of [true, false]) {
                const root = { secondListeners: listeners, fiveSecondListeners: listeners, minuteListeners: listeners, awake };
                expect(running(root)).toBe(listeners > 0 && awake);
            }
        }
    });

    test("listeners are counted per cadence and never go below zero", () => {
        const s = functions("shell/services/Tick.qml", ["hold"], { secondListeners: 0, fiveSecondListeners: 0, minuteListeners: 0 });
        s.hold("second", true); s.hold("second", true); s.hold("minute", true);
        expect([s.secondListeners, s.fiveSecondListeners, s.minuteListeners]).toEqual([2, 0, 1]);
        s.hold("second", false); s.hold("second", false); s.hold("second", false); s.hold("minute", false); s.hold("minute", false);
        expect([s.secondListeners, s.fiveSecondListeners, s.minuteListeners]).toEqual([0, 0, 0]);
        s.hold("hour", true);
        expect([s.secondListeners, s.fiveSecondListeners, s.minuteListeners]).toEqual([0, 0, 0]);
    });

    test("the minute lands on the wall clock's minute, and is re-aimed on every start and every tick", () => {
        const s = functions("shell/services/Tick.qml", ["untilMinute"], {});
        for (let i = 0; i < 20; i++) {
            const ms = s.untilMinute();
            expect(ms).toBeGreaterThan(50);
            expect(ms).toBeLessThanOrEqual(60050);
        }
        const minute = timerBlocks(tick).find(b => b.includes("id: minuteTimer"));
        expect(minute).toContain("onRunningChanged: if (running) interval = root.untilMinute()");
        expect(minute).toContain("onTriggered: { root.minute(); interval = root.untilMinute(); }");
        expect(minute).not.toContain("restart()");
    });
});

describe("a listener", () => {
    test("holds its cadence only while running, once, and lets go when destroyed", () => {
        const holds = [];
        const s = functions("shell/services/TickListener.qml", ["sync"], {
            every: "fiveSeconds", running: true, held: false,
            Tick: { hold(every, on) { holds.push([every, on]); } },
        });
        s.sync(); s.sync();
        expect(holds).toEqual([["fiveSeconds", true]]);
        s.running = false; s.sync(); s.sync();
        s.running = true; s.sync();
        expect(holds).toEqual([["fiveSeconds", true], ["fiveSeconds", false], ["fiveSeconds", true]]);
        expect(listener).toContain("Component.onDestruction: if (held) { held = false; Tick.hold(every, false); }");
    });

    test("hears only its own cadence, only while held, and defers triggeredOnStart via Qt.callLater per instance", () => {
        expect(listener).toContain("readonly property bool live: held && Tick.awake");
        expect(listener).toContain("onLiveChanged: if (live && triggeredOnStart) Qt.callLater(fireStart)");
        expect(listener).toContain("enabled: listener.held");
        expect(listener).toContain('function onSecond() { if (listener.every === "second") listener.triggered(); }');
        expect(listener).toContain('function onFiveSeconds() { if (listener.every === "fiveSeconds") listener.triggered(); }');
        expect(listener).toContain('function onMinute() { if (listener.every === "minute") listener.triggered(); }');
        expect(listener).not.toMatch(/\bTimer\s*\{/);

        const fired = [];
        const a = functions("shell/services/TickListener.qml", ["fireStart"], {
            live: true, triggeredOnStart: true, triggered() { fired.push("a"); },
        });
        const b = functions("shell/services/TickListener.qml", ["fireStart"], {
            live: true, triggeredOnStart: true, triggered() { fired.push("b"); },
        });
        const c = functions("shell/services/TickListener.qml", ["fireStart"], {
            live: false, triggeredOnStart: true, triggered() { fired.push("c"); },
        });
        a.fireStart();
        b.fireStart();
        c.fireStart();
        expect(fired).toEqual(["a", "b"]);
    });
});

const MIGRATED = {
    "shell/modules/island/IslandRest.qml": "second",
    "shell/modules/island/MeetingPanel.qml": "second",
    "shell/services/OllamaService.qml": "second",
    "shell/modules/notifications/TodayRow.qml": "minute",
    "shell/modules/island/CalendarPanel.qml": "minute",
    "shell/services/Agents.qml": "minute",
    "shell/services/Outputs.qml": "minute",
    "shell/services/WallFx.qml": "minute",
    "shell/services/PowerMode.qml": "fiveSeconds",
    "shell/services/NetExtras.qml": "fiveSeconds",
    "shell/services/Activity.qml": "fiveSeconds",
    "shell/modules/island/GpuView.qml": "fiveSeconds",
    "shell/modules/island/NetworkView.qml": "fiveSeconds",
    "shell/modules/island/SecurityView.qml": "fiveSeconds",
    "shell/modules/island/SystemPanel.qml": "fiveSeconds",
    "shell/modules/assistant/ai/ChatMessage.qml": "second",
    "shell/services/Ports.qml": "second",
    "shell/services/Activities.qml": "fiveSeconds",
    "shell/services/Kittymux.qml": "fiveSeconds",
    "shell/services/Battery.qml": "minute",
    "shell/services/Limits.qml": "minute",
    "shell/modules/island/AgentsPanel.qml": "minute",
};

const AWAKE_ONLY = [
    ["shell/services/Alarms.qml", "running: root.armed.length > 0"],
    ["shell/services/Alarms.qml", "running: root.ringing !== null"],
    ["shell/modules/lock/Lock.qml", "root.lockedUntil > root.now"],
    ["shell/components/ClockFace.qml", "running: face.running"],
    ["shell/services/Display.qml", "id: screenRollbackTick"],
    ["shell/services/T3Code.qml", "running: root.away && root.running > 0"],
    ["shell/services/Clipboard.qml", "running: root.expiring.length > 0"],
    ["shell/services/Idle.qml", "running: Settings.idleOwner === \"hypridle\""],
    ["shell/services/Meeting.qml", "running: follow.running && !root.active"],
    ["shell/modules/overview/Overview.qml", "running: root.holding"],
    ["shell/services/Switcher.qml", "running: root.shown"],
];

describe("the passive clocks share it", () => {
    test("each of them listens on its cadence and keeps no repeating timer of that cadence", () => {
        expect(Object.keys(MIGRATED).length).toBeGreaterThanOrEqual(22);
        const passive = /interval:\s*(1000|5000|60000|Theme\.panelPollMs|60000 - \(Date\.now\(\) % 60000\) \+ 50)\s*[;\n]/;
        for (const [file, every] of Object.entries(MIGRATED)) {
            const src = read(file);
            expect(src, file).toContain(`every: "${every}"`);
            expect(src, file).toMatch(/\bTickListener\s*\{/);
            for (const block of timerBlocks(src)) expect(passive.test(block) && /repeat: true|restart\(\)/.test(block), `${file}: ${block.slice(0, 80)}`).toBe(false);
        }
    });
});

describe("what must run while the session is away keeps its own timer", () => {
    test("alarms, the lock's clocks, a display rollback, secret expiry, idle ownership, a finished meeting's helper and capture holds never sleep with the tick", () => {
        for (const [file, marker] of AWAKE_ONLY)
            expect(timerBlocks(read(file)).some(b => b.includes(marker)), `${file}: ${marker}`).toBe(true);
    });

    test("the clipboard's recording checks listen on the tick; only its secret expiry keeps a timer", () => {
        const clip = read("shell/services/Clipboard.qml") + "\n" + read("shell/services/ClipboardRecorder.qml");
        expect(clip.match(/\bTickListener \{ every: "fiveSeconds"|\bTickListener \{\n\s*every: "fiveSeconds"/g)).toHaveLength(3);
        const passive = timerBlocks(clip).filter(b => /interval:\s*(5000|Theme\.panelPollMs)\s*[;\n]/.test(b) && /repeat: true/.test(b));
        expect(passive).toHaveLength(1);
        expect(passive[0]).toContain("running: root.expiring.length > 0");
    });
});

describe("the big surfaces stay split", () => {
    const parents = Object.keys(SURFACES);
    test("the twelve former mega files are each under 900 lines, and so is every part split from them", () => {
        expect(parents.sort()).toEqual([
            "shell/modules/clipboard/ClipboardPanel.qml",
            "shell/modules/island/IslandBar.qml",
            "shell/modules/island/IslandHover.qml",
            "shell/modules/island/IslandRest.qml",
            "shell/modules/island/IslandSplit.qml",
            "shell/modules/island/LauncherPanel.qml",
            "shell/modules/island/MediaPanel.qml",
            "shell/modules/island/SettingsPanel.qml",
            "shell/modules/island/ThemePanel.qml",
            "shell/services/Clipboard.qml",
            "shell/services/Notifs.qml",
            "shell/services/Updates.qml",
        ]);
        for (const file of parents.concat(...Object.values(SURFACES))) {
            const lines = read(file).split("\n").length;
            expect(lines, file).toBeLessThan(900);
        }
    });
});
