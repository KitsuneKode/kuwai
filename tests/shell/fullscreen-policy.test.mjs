import { describe, expect, test } from "bun:test";
import { cardRank, fullscreenAllows, levelRank } from "../../shell/services/notifTriage.mjs";

describe("what may grow the notch over a fullscreen window", () => {
  test("an update note or a device coming and going waits", () => {
    expect(fullscreenAllows("important", levelRank("info"), false)).toBe(false);
    expect(fullscreenAllows("important", cardRank({ kind: "device" }), false)).toBe(false);
    expect(fullscreenAllows("important", cardRank({ kind: "" }), false)).toBe(false);
  });
  test("a warning and what you set yourself show when important ones may", () => {
    expect(fullscreenAllows("important", levelRank("warn"), false)).toBe(true);
    expect(fullscreenAllows("important", cardRank({ kind: "alarm" }), false)).toBe(true);
    expect(fullscreenAllows("important", cardRank({ kind: "meeting" }), false)).toBe(true);
    expect(fullscreenAllows("critical", levelRank("warn"), false)).toBe(false);
    expect(fullscreenAllows("important", levelRank("warn"), true)).toBe(false);
  });
  test("critical always, unless fullscreen notifications are off", () => {
    expect(fullscreenAllows("critical", levelRank("crit"), true)).toBe(true);
    expect(fullscreenAllows(undefined, levelRank("crit"), false)).toBe(true);
    expect(fullscreenAllows("off", levelRank("crit"), false)).toBe(false);
  });
});
