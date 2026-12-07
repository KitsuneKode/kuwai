import { describe, expect, test } from "bun:test";
import { parseReaperStateV1, isReaperRecordingLive } from "../../shell/services/reaperContract.mjs";

const RECORDING_V1 = JSON.stringify({
    v: 1,
    recording: {
        id: "vid_01abc",
        pid: 12345,
        startTicks: 98765432,
        bootId: "11111111-2222-3333-4444-555555555555",
        startedAt: 1796678900.123456,
        pausedTotalMs: 0,
        pausedAt: null,
        mode: "display",
        target: "DP-3",
        screens: ["DP-3"],
        phase: "recording",
        keystrokes: true,
    },
    lastSaved: null,
});

const PAUSED_V1 = JSON.stringify({
    v: 1,
    recording: {
        id: "vid_01abc",
        pid: 12345,
        startTicks: 98765432,
        bootId: "11111111-2222-3333-4444-555555555555",
        startedAt: 1796678900.123456,
        pausedTotalMs: 4200,
        pausedAt: 1796678920.5,
        mode: "region",
        target: "an area",
        screens: ["eDP-1", "DP-3"],
        phase: "paused",
        keystrokes: true,
    },
    lastSaved: null,
});

const STOPPING_V1 = JSON.stringify({
    v: 1,
    recording: {
        id: "vid_01abc",
        pid: 12345,
        startTicks: 98765432,
        bootId: "11111111-2222-3333-4444-555555555555",
        startedAt: 1796678900.123456,
        pausedTotalMs: 0,
        pausedAt: null,
        mode: "follow",
        target: "DP-3",
        screens: ["DP-3"],
        phase: "stopping",
        keystrokes: false,
    },
    lastSaved: null,
});

const IDLE_V1 = JSON.stringify({
    v: 1,
    recording: null,
    lastSaved: {
        id: "vid_01abc",
        path: "/home/user/Videos/reaper/vid_01abc.mp4",
        title: "Demo take",
        durationMs: 14250,
        at: 1796678950,
    },
});

const FUTURE_V2 = JSON.stringify({
    v: 2,
    recording: null,
    lastSaved: null,
    futureField: true,
});

describe("reaperContract v1", () => {
    test("parses recording, paused, stopping, and idle states", () => {
        const rec = parseReaperStateV1(RECORDING_V1);
        expect(rec?.recording?.phase).toBe("recording");
        expect(rec?.recording?.screens).toEqual(["DP-3"]);

        const paused = parseReaperStateV1(PAUSED_V1);
        expect(paused?.recording?.phase).toBe("paused");
        expect(paused?.recording?.pausedTotalMs).toBe(4200);
        expect(paused?.recording?.screens).toEqual(["eDP-1", "DP-3"]);

        const stopping = parseReaperStateV1(STOPPING_V1);
        expect(stopping?.recording?.phase).toBe("stopping");
        expect(stopping?.recording?.keystrokes).toBe(false);

        const idle = parseReaperStateV1(IDLE_V1);
        expect(idle?.recording).toBeNull();
        expect(idle?.lastSaved?.id).toBe("vid_01abc");
    });

    test("rejects unsupported contract versions and malformed JSON", () => {
        expect(parseReaperStateV1(FUTURE_V2)).toBeNull();
        expect(parseReaperStateV1("{broken")).toBeNull();
        expect(parseReaperStateV1("")).toBeNull();
    });

    test("validates recording liveness via bootId and pid startTicks", () => {
        const rec = parseReaperStateV1(RECORDING_V1);
        expect(
            isReaperRecordingLive(rec, {
                bootId: "11111111-2222-3333-4444-555555555555",
                startTicksForPid: pid => (pid === 12345 ? 98765432 : null),
            })
        ).toBe(true);
        expect(
            isReaperRecordingLive(rec, {
                bootId: "99999999-2222-3333-4444-555555555555",
                startTicksForPid: () => 98765432,
            })
        ).toBe(false);
        expect(
            isReaperRecordingLive(rec, {
                bootId: "11111111-2222-3333-4444-555555555555",
                startTicksForPid: () => 11111111,
            })
        ).toBe(false);
        expect(
            isReaperRecordingLive(rec, {
                bootId: "11111111-2222-3333-4444-555555555555",
                startTicksForPid: () => null,
            })
        ).toBe(false);
    });
});
