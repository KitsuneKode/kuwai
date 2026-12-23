import { expect, test } from "bun:test";
import { readFileSync } from "node:fs";
import { request, locate, TARGET_OUTSET, TARGET_RADIUS } from "../../shell/modules/voxtype/kuuPoint.mjs";

const desk = JSON.parse(readFileSync(new URL("../../contracts/fixtures/hypr-raw.dual.json", import.meta.url), "utf8"));
const p = { at_ms: 100, address: "0x5010", pid: 4001, monitor: "eDP-1", workspace: 1 };
const sub = {
    at_ms: 100,
    address: "0x5020",
    pid: 4002,
    monitor: "DP-3",
    workspace: 12,
    rect: [150, 80, 120, 24],
    frame: [1930, 40, 800, 600],
};

test("only fresh point requests with a concrete window are eligible", () => {
    expect(request(JSON.stringify(p), 101).remaining).toBe(3999);
    for (const raw of ["bad", "null", "[]", "{}", JSON.stringify({ ...p, pid: 0 }), JSON.stringify({ ...p, monitor: "" }), JSON.stringify({ ...p, address: "active" })])
        expect(request(raw, 101)).toBeNull();
    for (const now of [99, 4100, NaN]) expect(request(JSON.stringify(p), now)).toBeNull();
});

test("sub-window point requests validate rect/frame bounds and strip text fields", () => {
    const parsed = request(JSON.stringify({ ...sub, text: "Secret password", label: "Submit" }), 250);
    expect(parsed).toEqual({ ...sub, remaining: 3850 });
    expect("text" in parsed).toBe(false);
    expect("label" in parsed).toBe(false);

    const bad = [
        { ...p, rect: sub.rect },
        { ...p, frame: sub.frame },
        { ...sub, rect: null },
        { ...sub, frame: null },
        { ...sub, rect: [10, 20, 30] },
        { ...sub, frame: [10, 20, 800, 600, 1] },
        { ...sub, rect: ["10", 20, 30, 12] },
        { ...sub, rect: [10, 20, 0, 12] },
        { ...sub, rect: [10, 20, 30, -4] },
        { ...sub, frame: [1930, 40, 0, 600] },
        { ...sub, frame: [1930, 40, 800, -10] },
        { ...sub, rect: [-1, 20, 30, 12] },
        { ...sub, rect: [10, -0.5, 30, 12] },
        { ...sub, rect: [700, 20, 101, 12] },
        { ...sub, rect: [10, 590, 30, 11] },
    ];
    for (const item of bad)
        expect(request(JSON.stringify(item), 101)).toBeNull();
    expect(request('{"at_ms":100,"address":"0x5020","pid":4002,"monitor":"DP-3","workspace":12,"rect":[10,20,30,null],"frame":[1930,40,800,600]}', 101)).toBeNull();
});

test("the marker stays on the right monitor and disappears on window reuse or workspace change", () => {
    const box = locate(p, desk.clients, desk.monitors, 8);
    expect(box.mode).toBe("window");
    expect(box.win).toEqual({ x: 10, y: 40, w: 800, h: 600 });
    for (const edit of [{ pid: 999 }, { monitor: "DP-3" }, { workspace: 12 }, { address: "0xdead" }])
        expect(locate({ ...p, ...edit }, desk.clients, desk.monitors, 8)).toBeNull();
    for (const edit of [{ mapped: false }, { hidden: true }, { at: null }, { workspace: { name: "2", id: 1 } }])
        expect(locate(p, [{ ...desk.clients[0], ...edit }], desk.monitors, 8)).toBeNull();
});

test("sub-window targets place a click-through breathing-room highlight around the control without covering it", () => {
    const box = locate(sub, desk.clients, desk.monitors, 8);
    expect(box.mode).toBe("target");
    expect(box.monitor).toBe("DP-3");
    expect(box.target).toEqual({ x: 160, y: 120, w: 120, h: 24 });
    expect(box.x).toBe(160 - TARGET_OUTSET);
    expect(box.y).toBe(120 - TARGET_OUTSET);
    expect(box.w).toBe(120 + TARGET_OUTSET * 2);
    expect(box.h).toBe(24 + TARGET_OUTSET * 2);
    expect(box.radius).toBe(TARGET_RADIUS);
    expect(box.tight).toBe(false);
    expect(box.x + 7).toBeLessThan(box.target.x);
    expect(box.y + 7).toBeLessThan(box.target.y);
    expect(box.x + box.w - 7).toBeGreaterThan(box.target.x + box.target.w);
    expect(box.y + box.h - 7).toBeGreaterThan(box.target.y + box.target.h);
});

test("sub-window targets reject stale geometry, focus changes, and malformed payloads", () => {
    expect(locate({ ...sub, frame: [1931, 40, 800, 600] }, desk.clients, desk.monitors, 8)).toBeNull();
    expect(locate({ ...sub, frame: [1930, 41, 800, 600] }, desk.clients, desk.monitors, 8)).toBeNull();
    expect(locate({ ...sub, frame: [1930, 40, 801, 600] }, desk.clients, desk.monitors, 8)).toBeNull();
    expect(locate({ ...sub, frame: [1930, 40, 800, 599] }, desk.clients, desk.monitors, 8)).toBeNull();

    const unfocusedClients = desk.clients.map(c => c.address === "0x5020" ? { ...c, focusHistoryID: 1 } : { ...c, focusHistoryID: 0 });
    expect(locate(sub, unfocusedClients, desk.monitors, 8)).toBeNull();
    expect(locate(sub, desk.clients.map(c => c.address === "0x5020" ? { ...c, focusHistoryID: undefined } : c), desk.monitors, 8)).toBeNull();
    expect(locate(sub, desk.clients, desk.monitors.map(m => m.name === "DP-3" ? { ...m, focused: false } : m), 8)).toBeNull();
    expect(locate(sub, desk.clients, desk.monitors, 8, { active: "0x5010" })).toBeNull();
    expect(locate(sub, desk.clients, desk.monitors, 8, { active: "0x5020" })?.mode).toBe("target");
    expect(locate(sub, desk.clients.map(c => ({ ...c, focusHistoryID: 0 })), desk.monitors, 8)).toBeNull();

    expect(locate({ ...sub, rect: [750, 80, 100, 24] }, desk.clients, desk.monitors, 8)).toBeNull();
    expect(locate({ ...p, rect: [10, 10, 40, 20] }, desk.clients, desk.monitors, 8)).toBeNull();
    expect(locate({ ...sub, rect: [10, 10, NaN, 20] }, desk.clients, desk.monitors, 8)).toBeNull();
});

test("sub-window targets reject offscreen regions and clamp bezel-edge highlights", () => {
    const shiftedClient = { ...desk.clients[1], at: [1920 + 2000, 40], size: [800, 600] };
    const shiftedSub = { ...sub, frame: [1920 + 2000, 40, 800, 600] };
    expect(locate({ ...shiftedSub, rect: [500, 80, 120, 24] }, [desk.clients[0], shiftedClient], desk.monitors, 8)).toBeNull();
    expect(locate({ ...shiftedSub, rect: [450, 80, 120, 24] }, [desk.clients[0], shiftedClient], desk.monitors, 8)).toBeNull();

    const leftOffClient = { ...desk.clients[1], at: [1920 - 100, 40], size: [800, 600] };
    const leftOffSub = { ...sub, frame: [1920 - 100, 40, 800, 600] };
    expect(locate({ ...leftOffSub, rect: [50, 80, 80, 24] }, [desk.clients[0], leftOffClient], desk.monitors, 8)).toBeNull();

    const disabledMonitors = desk.monitors.map(m => m.name === "DP-3" ? { ...m, disabled: true } : m);
    expect(locate(sub, desk.clients, disabledMonitors, 8)).toBeNull();

    const edgeClient = { ...desk.clients[1], at: [1920, 0], size: [800, 600] };
    const edgeSub = { ...sub, frame: [1920, 0, 800, 600], rect: [2, 2, 60, 20] };
    const edgeBox = locate(edgeSub, [desk.clients[0], edgeClient], desk.monitors, 8);
    expect(edgeBox.x).toBe(0);
    expect(edgeBox.y).toBe(0);
    expect(edgeBox.tight).toBe(true);
    expect(edgeBox.x + edgeBox.w).toBe(2 + 60 + TARGET_OUTSET);
    expect(edgeBox.y + edgeBox.h).toBe(2 + 20 + TARGET_OUTSET);
});

test("fractional scaling aligns sub-window highlight outward to physical pixels", () => {
    const clients = desk.clients.map(c => c.address === "0x5010" ? { ...c, focusHistoryID: 0 } : { ...c, focusHistoryID: 1 });
    const monitors = desk.monitors.map(m => m.name === "eDP-1" ? { ...m, focused: true } : { ...m, focused: false });
    const req = {
        ...p,
        rect: [100.2, 50.4, 80.3, 18.2],
        frame: [10, 400, 800, 600],
    };
    const box = locate(req, clients, monitors, 8, { outset: 12, targetRounding: 12 });
    const s = monitors[0].scale;
    expect(box.mode).toBe("target");
    expect(box.monitor).toBe("eDP-1");
    expect(box.scale).toBe(s);
    expect(box.target).toEqual({ x: 110.2, y: 90.4, w: 80.3, h: 18.2 });
    expect(Math.abs(box.x * s - Math.round(box.x * s))).toBeLessThan(1e-5);
    expect(Math.abs(box.y * s - Math.round(box.y * s))).toBeLessThan(1e-5);
    expect(Math.abs(box.w * s - Math.round(box.w * s))).toBeLessThan(1e-5);
    expect(Math.abs(box.h * s - Math.round(box.h * s))).toBeLessThan(1e-5);
    expect(box.x).toBeLessThanOrEqual(box.target.x - 12 + 1e-4);
    expect(box.y).toBeLessThanOrEqual(box.target.y - 12 + 1e-4);
    expect(box.x + box.w).toBeGreaterThanOrEqual(box.target.x + box.target.w + 12 - 1e-4);
    expect(box.y + box.h).toBeGreaterThanOrEqual(box.target.y + box.target.h + 12 - 1e-4);

    const mon15 = [{ ...monitors[0], width: 2560, height: 1440, scale: 1.5, x: 0, y: 0 }];
    const cli15 = [{ ...clients[0], at: [20, 30], size: [800, 600] }];
    const box15 = locate({ ...p, frame: [20, 30, 800, 600], rect: [10.5, 12.25, 64.5, 16.5] }, cli15, mon15, 8);
    expect(Math.abs(box15.x * 1.5 - Math.round(box15.x * 1.5))).toBeLessThan(1e-6);
    expect(Math.abs(box15.y * 1.5 - Math.round(box15.y * 1.5))).toBeLessThan(1e-6);
    expect(Math.abs(box15.w * 1.5 - Math.round(box15.w * 1.5))).toBeLessThan(1e-6);
    expect(Math.abs(box15.h * 1.5 - Math.round(box15.h * 1.5))).toBeLessThan(1e-6);
    expect(box15.x).toBeLessThanOrEqual(box15.target.x - TARGET_OUTSET);
    expect(box15.y).toBeLessThanOrEqual(box15.target.y - TARGET_OUTSET);
    expect(box15.x + box15.w).toBeGreaterThanOrEqual(box15.target.x + box15.target.w + TARGET_OUTSET);
    expect(box15.y + box15.h).toBeGreaterThanOrEqual(box15.target.y + box15.target.h + TARGET_OUTSET);

    const negRotatedMon = [{ ...monitors[0], width: 2560, height: 1440, scale: 1.25, transform: 1, x: -1152, y: 0 }];
    const negClient = [{ ...clients[0], at: [-1100, 40], size: [900, 1600] }];
    const negReq = { ...p, frame: [-1100, 40, 900, 1600], rect: [100, 1400, 200, 28] };
    const negBox = locate(negReq, negClient, negRotatedMon, 8);
    expect(negBox.target).toEqual({ x: 152, y: 1440, w: 200, h: 28 });
    expect(locate({ ...negReq, rect: [100, 1590, 200, 20] }, negClient, negRotatedMon, 8)).toBeNull();
});

test("Quickshell geometry can arrive as a QVariant sequence", () => {
    const sequence = a => ({0: a[0], 1: a[1], length: 2});
    const clients = desk.clients.map(c => ({...c, at: sequence(c.at), size: sequence(c.size)}));
    expect(locate(sub, clients, desk.monitors, 8)?.target).toEqual({x: 160, y: 120, w: 120, h: 24});
});
