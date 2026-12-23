import { describe, expect, test } from "bun:test";
import { VOLUME_STEPS, applyLimit, clampVolume, stepVolume, volumeDb } from "../../shell/services/volumeCurve.mjs";

describe("perceptual volume curve", () => {
  test("steps rise smoothly without a harsh low-end jump and stop at 100%", () => {
    expect(VOLUME_STEPS[0]).toBe(0);
    expect(VOLUME_STEPS[1]).toBe(0.02);
    expect(VOLUME_STEPS[VOLUME_STEPS.length - 1]).toBe(1);
    for (let i = 1; i < VOLUME_STEPS.length; i++) {
      expect(VOLUME_STEPS[i]).toBeGreaterThan(VOLUME_STEPS[i - 1]);
    }
    const lowDeltaDb = volumeDb(VOLUME_STEPS[3]) - volumeDb(VOLUME_STEPS[2]);
    const oldLowDeltaDb = volumeDb(0.10) - volumeDb(0.05);
    expect(lowDeltaDb).toBeLessThan(oldLowDeltaDb);
  });

  test("stepVolume walks steps up and down, never overdrives past 100%, and enforces per-device limit", () => {
    let v = 0;
    const walked = [v];
    for (let i = 0; i < 25; i++) {
      const next = stepVolume(v, 1);
      v = next.volume;
      walked.push(v);
      if (v === 1) break;
    }
    expect(walked).toEqual([...VOLUME_STEPS]);
    expect(stepVolume(1.0, 1).volume).toBe(1.0);
    expect(stepVolume(1.5, 1).volume).toBe(1.0);

    expect(stepVolume(0.46, 1, { limit: 0.5 }).volume).toBe(0.5);
    expect(stepVolume(0.50, 1, { limit: 0.5 }).volume).toBe(0.5);
    expect(stepVolume(0.50, -1, { limit: 0.5 }).volume).toBe(0.46);
    expect(stepVolume(0.02, -1).volume).toBe(0);
    expect(stepVolume(0, -1).volume).toBe(0);
  });

  test("volume up from muted unmutes gently without jumping", () => {
    expect(stepVolume(0.34, 1, { muted: true })).toEqual({ volume: 0.34, unmute: true });
    expect(stepVolume(0, 1, { muted: true })).toEqual({ volume: 0.02, unmute: true });
    expect(stepVolume(0.80, 1, { muted: true, limit: 0.5 })).toEqual({ volume: 0.5, unmute: true });
  });

  test("fine steps move in smaller increments at low volume", () => {
    expect(stepVolume(0.05, 1, { fine: true }).volume).toBe(0.06);
    expect(stepVolume(0.25, 1, { fine: true }).volume).toBe(0.27);
    expect(stepVolume(0.70, 1, { fine: true }).volume).toBe(0.73);
    expect(clampVolume(-0.2)).toBe(0);
    expect(clampVolume(1.8)).toBe(1);
    expect(applyLimit(0.9, 0.7)).toBe(0.7);
    expect(applyLimit(0.4, 0.7)).toBe(0.4);
  });
});
