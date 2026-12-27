import { test, expect } from "bun:test";
import { recordedScreens, recordShow, switchedScreens } from "../../shell/services/recordSeat.mjs";

const both = ["eDP-1", "DP-3"];

test("the recorded monitor comes from the marker, then the target, else every screen", () => {
  expect(recordedScreens(both, ["DP-3"], "the screen")).toEqual(["DP-3"]);
  expect(recordedScreens(both, ["HDMI-A-1"], "eDP-1")).toEqual(["eDP-1"]);
  expect(recordedScreens(both, [], "DP-3")).toEqual(["DP-3"]);
  expect(recordedScreens(both, [], "an area")).toEqual(both);
  expect(recordedScreens(both, ["DP-3", "eDP-1"], "")).toEqual(["DP-3", "eDP-1"]);
  expect(recordedScreens([], ["DP-3"], "DP-3")).toEqual([]);
});

const base = { recording: true, here: false, anyFree: true, controls: "away", reach: false, bare: false, away: false };

test("away: the recorded monitor shows a dot, the others the satellite", () => {
  expect(recordShow({ ...base, here: true })).toBe("dot");
  expect(recordShow({ ...base, here: true, reach: true })).toBe("dot");
  expect(recordShow({ ...base, here: false })).toBe("satellite");
});

test("away while following the active screen: reaching for the island shows the controls where the pointer is", () => {
  expect(recordShow({ ...base, here: true, follow: true })).toBe("dot");
  expect(recordShow({ ...base, here: true, follow: true, reach: true })).toBe("satellite");
  expect(recordShow({ ...base, here: false, follow: true })).toBe("satellite");
});

test("a take over two monitors is here on each of them", () => {
  const on = recordedScreens(["eDP-1", "DP-3", "HDMI-A-1"], ["eDP-1", "DP-3"], "");
  expect(on).toEqual(["eDP-1", "DP-3"]);
  expect(recordShow({ ...base, here: on.includes("DP-3") })).toBe("dot");
  expect(recordShow({ ...base, here: on.includes("HDMI-A-1") })).toBe("satellite");
});

test("away with one monitor: a dot until the pointer reaches for it", () => {
  expect(recordShow({ ...base, here: true, anyFree: false })).toBe("dot");
  expect(recordShow({ ...base, here: true, anyFree: false, reach: true })).toBe("satellite");
});

test("Reaper keeps the island out of recorded pixels, including follow source tracks", () => {
  for (const controls of ["away", "reach", "everywhere"]) {
    for (const reach of [true, false]) {
      const seat = { ...base, controls, reach, reaper: true };
      expect(recordShow({ ...seat, here: true })).toBe("none");
      expect(recordShow({ ...seat, here: true, anyFree: false })).toBe("none");
      expect(recordShow({ ...seat, follow: true })).toBe("none");
    }
  }
  expect(recordShow({ ...base, reaper: true })).toBe("satellite");
});

test("everywhere and reach", () => {
  expect(recordShow({ ...base, controls: "everywhere", here: true })).toBe("satellite");
  expect(recordShow({ ...base, controls: "reach", here: false })).toBe("dot");
  expect(recordShow({ ...base, controls: "reach", here: false, reach: true })).toBe("satellite");
  expect(recordShow({ ...base, controls: "typo", here: true })).toBe("dot");
});

test("nothing while not recording, locked, or with no island to hold a dot", () => {
  expect(recordShow({ ...base, recording: false })).toBe("none");
  expect(recordShow({ ...base, away: true })).toBe("none");
  expect(recordShow({ ...base, here: true, bare: true })).toBe("none");
  expect(recordShow({ ...base, here: false, bare: true })).toBe("satellite");
  expect(recordShow(null)).toBe("none");
});

test("a follow switch is a change between two known monitors", () => {
  expect(switchedScreens(["eDP-1"], ["DP-3"])).toBe(true);
  expect(switchedScreens(["DP-3", "eDP-1"], ["eDP-1", "DP-3"])).toBe(false);
  expect(switchedScreens([], ["DP-3"])).toBe(false);
  expect(switchedScreens(["DP-3"], [])).toBe(false);
});

import { lockStep, pausedLabel, pauseArgs } from "../../shell/services/recordSeat.mjs";
import { spawnSync } from "node:child_process";
import { mkdtempSync, writeFileSync, readFileSync, chmodSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";

const live = { lockPaused: false, paused: false, canPause: true, stopping: false };

test("a lock pauses a live take and says why", () => {
  expect(lockStep(live, "lock")).toEqual({ lockPaused: true, pause: true });
  expect(pausedLabel(true, true)).toBe("Paused while locked");
});

test("a take already paused before the lock is left alone and keeps its plain label", () => {
  expect(lockStep({ ...live, paused: true }, "lock")).toEqual({ lockPaused: false, pause: false });
  expect(pausedLabel(true, false)).toBe("Paused");
});

test("locking again keeps the lock reason of a take the lock paused", () => {
  expect(lockStep({ ...live, paused: true, lockPaused: true }, "lock")).toEqual({ lockPaused: true, pause: false });
});

test("a lock never pauses what can't pause, or a take being saved", () => {
  expect(lockStep({ ...live, canPause: false }, "lock").pause).toBe(false);
  expect(lockStep({ ...live, stopping: true }, "lock").pause).toBe(false);
});

test("resuming, a pause or resume by hand, or the end of the take drops the lock reason", () => {
  for (const e of /** @type {const} */ (["manual", "resumed", "ended"])) expect(lockStep({ ...live, paused: true, lockPaused: true }, e).lockPaused).toBe(false);
  expect(pausedLabel(false, true)).toBe("");
});

const NEW_REAPER = 'echo "$@" >> "$LOG"';
const OLD_REAPER = 'case "$1" in pause) echo "$@" >> "$LOG" ;; *) echo usage >&2; exit 2 ;; esac';

/** @param {string | null} state @param {boolean} want @param {string} body */
function called(state, want, body) {
  const dir = mkdtempSync(join(tmpdir(), "kwrec-"));
  const file = join(dir, "recording.active"), log = join(dir, "log"), bin = join(dir, "reaper");
  if (state !== null) writeFileSync(file, `take\t1700000000.5\tDP-3\t42\t${state}\t0\tDP-3\tdisplay\t0\n`);
  writeFileSync(log, "");
  writeFileSync(bin, `#!/bin/sh\n${body}\n`);
  chmodSync(bin, 0o755);
  const argv = pauseArgs(want, file, bin);
  spawnSync(argv[0], argv.slice(1), { env: { PATH: "/usr/bin:/bin", LOG: log } });
  return readFileSync(log, "utf8").trim();
}

test("pause and resume use Reaper's own verbs, only when the take isn't already there", () => {
  expect(called("0", true, NEW_REAPER)).toBe("pause");
  expect(called("1", false, NEW_REAPER)).toBe("resume");
  expect(called("1", true, NEW_REAPER)).toBe("");
  expect(called("0", false, NEW_REAPER)).toBe("");
  expect(called(null, true, NEW_REAPER)).toBe("");
});

test("a Reaper without resume gets its pause toggle, and only on a paused take", () => {
  expect(called("1", false, OLD_REAPER)).toBe("pause");
  expect(called("0", false, OLD_REAPER)).toBe("");
  expect(called("0", true, OLD_REAPER)).toBe("pause");
  expect(called("1", true, OLD_REAPER)).toBe("");
});

test("each hidden safety mark gets one fallback, never guesses or covers Reaper", async () => {
    const { privacyMarks } = await import("../../shell/services/recordSeat.mjs");
    const live = { awake: true, mic: true, cam: true, recording: true, sharing: true, known: true };
    for (const row of [false, true]) for (const recorded of [false, true]) {
        expect(privacyMarks({ ...live, row, recorded })).toEqual({ mic: !row, cam: !row, share: !row, rec: !recorded });
    }
    expect(privacyMarks({ ...live, known: false }).share).toBeFalse();
    expect(privacyMarks({ ...live, clean: true }).rec).toBeFalse();
    for (const s of [{ awake: true }, { ...live, awake: false }])
        expect(Object.values(privacyMarks(s)).some(Boolean)).toBeFalse();
});
