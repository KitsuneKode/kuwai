import { expect, test } from "bun:test";
import { mkdtempSync, writeFileSync, readFileSync, chmodSync, existsSync, rmSync } from "node:fs";
import { join } from "node:path";
import { tmpdir } from "node:os";
import { plan, argv, yields, after, known, SCRIPT } from "../../shell/services/ringing.mjs";

const SRC = readFileSync(new URL("../../shell/services/Sound.qml", import.meta.url), "utf8");
const ALARMS = readFileSync(new URL("../../shell/services/Alarms.qml", import.meta.url), "utf8");
const TIMERS = readFileSync(new URL("../../shell/services/Timers.qml", import.meta.url), "utf8");

test("alarms ring until answered; timers and pomodoro phases once or twice", () => {
    expect(plan("alarm", false)).toMatchObject({ times: -1, volume: 1 });
    expect(plan("timer", false).times).toBe(1);
    expect(plan("phase", false).times).toBe(2);
    expect(plan("alarm", false).path).toMatch(/alarm-clock-elapsed\.oga$/);
    expect(known("alarm") && !known("bogus")).toBe(true);
});

test("Do Not Disturb turns the sound down and never drops it", () => {
    for (const k of ["alarm", "timer", "phase"]) {
        const loud = plan(k, false), quiet = plan(k, true);
        expect(quiet.volume).toBeGreaterThan(0.2);
        expect(quiet.volume).toBeLessThan(loud.volume);
        expect(quiet.times).toBe(loud.times);
    }
    expect(SRC).toMatch(/Ringing\.plan\(kind, Notifs\.muted, soundDir\)/);
    const ring = SRC.slice(SRC.indexOf("function ring(kind)"), SRC.indexOf("function hush(kind)"));
    expect(ring).not.toMatch(/Saver\.away|muted\)\s*return/);
});

test("an alarm isn't cut off by a timer ending; it takes over from one", () => {
    expect(yields("alarm", "timer")).toBe(false);
    expect(yields("timer", "alarm")).toBe(true);
    expect(yields("", "phase")).toBe(true);
    expect(yields("phase", "phase")).toBe(true);
    expect(after(-1)).toEqual({ again: true, left: -1 });
    expect(after(2)).toEqual({ again: true, left: 1 });
    expect(after(1)).toEqual({ again: false, left: 0 });
});

test("the services ring through Sound and hush it when answered", () => {
    expect(ALARMS).toMatch(/Sound\.ring\("alarm"\)/);
    expect((ALARMS.match(/Sound\.hush\("alarm"\)/g) || []).length).toBe(2);
    expect(TIMERS).toMatch(/Sound\.ring\(r\.done\.some\(t => !t\.pomo\) \? "timer" : "phase"\)/);
    expect(ALARMS).not.toMatch(/pw-play/);
    expect(TIMERS).not.toMatch(/pw-play/);
});

function fakeBin(dir, name) {
    const log = join(dir, name + ".log");
    const p = join(dir, name);
    writeFileSync(p, `#!/bin/sh\nprintf '%s\\n' "$*" >> "${log}"\n`);
    chmodSync(p, 0o755);
    return log;
}

test("the sound goes to the default output through pw-play, with a fake player", () => {
    const dir = mkdtempSync(join(tmpdir(), "ring-"));
    try {
        const log = fakeBin(dir, "pw-play");
        writeFileSync(join(dir, "alarm-clock-elapsed.oga"), "x");
        const p = plan("alarm", true, dir + "/");
        const r = Bun.spawnSync(argv(p), { env: { PATH: dir + ":/usr/bin:/bin" } });
        expect(r.exitCode).toBe(0);
        expect(readFileSync(log, "utf8").trim()).toBe("--volume 0.45 " + join(dir, "alarm-clock-elapsed.oga"));
    } finally { rmSync(dir, { recursive: true, force: true }); }
});

test("without pw-play it falls back to paplay, and a missing sound is quiet", () => {
    const dir = mkdtempSync(join(tmpdir(), "ring-"));
    try {
        const log = fakeBin(dir, "paplay");
        writeFileSync(join(dir, "complete.oga"), "x");
        const env = { PATH: dir };
        let r = Bun.spawnSync(["/bin/sh", "-c", SCRIPT, "ring", join(dir, "complete.oga"), "0.75", "49152"], { env });
        expect(r.exitCode).toBe(0);
        expect(readFileSync(log, "utf8").trim()).toBe("--volume=49152 " + join(dir, "complete.oga"));
        r = Bun.spawnSync(["/bin/sh", "-c", SCRIPT, "ring", join(dir, "nope.oga"), "1", "65536"], { env });
        expect(r.exitCode).toBe(0);
        expect(readFileSync(log, "utf8").trim().split("\n").length).toBe(1);
    } finally { rmSync(dir, { recursive: true, force: true }); }
});

test("a sound path reaches the player as an argument, never as script", () => {
    const a = argv(plan("timer", false, "/nowhere/$(touch x);/"));
    expect(a[2]).toBe(SCRIPT);
    expect(a[2]).not.toContain("$(touch");
    expect(a[4]).toContain("$(touch x)");
    const r = Bun.spawnSync(a, { env: { PATH: "/usr/bin:/bin" } });
    expect(r.exitCode).toBe(0);
    expect(existsSync("x")).toBe(false);
});
