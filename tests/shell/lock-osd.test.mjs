import { expect, test } from "bun:test";
import { isInternalScreen, matchesScreen, matchesVolumeScreen, parseBrightnessEvent, parseDdcLine, shouldPollBacklight } from "../../shell/services/lockOsd.mjs";

test("recognizes internal laptop panels only", () => {
    expect(isInternalScreen("eDP-1")).toBe(true);
    expect(isInternalScreen("LVDS-1")).toBe(true);
    expect(isInternalScreen("DSI-1")).toBe(true);
    expect(isInternalScreen("DP-3")).toBe(false);
    expect(isInternalScreen("HDMI-A-1")).toBe(false);
    expect(isInternalScreen("")).toBe(false);
});

test("brightness OSD matches only the changed monitor", () => {
    expect(matchesScreen("DP-3", "DP-3")).toBe(true);
    expect(matchesScreen("DP-3", "eDP-1")).toBe(false);
    expect(matchesScreen("eDP-1", "DP-3")).toBe(false);
    expect(matchesScreen("eDP-1", "eDP-1")).toBe(true);
    expect(matchesScreen("", "DP-3")).toBe(true);
    expect(matchesScreen("DP-3", "")).toBe(true);
});

test("volume OSD shows only on focused monitor when multiple monitors exist", () => {
    expect(matchesVolumeScreen("DP-3", "DP-3", 2)).toBe(true);
    expect(matchesVolumeScreen("eDP-1", "DP-3", 2)).toBe(false);
    expect(matchesVolumeScreen("eDP-1", "DP-3", 1)).toBe(true);
    expect(matchesVolumeScreen("", "DP-3", 2)).toBe(true);
    expect(matchesVolumeScreen("DP-3", "", 2)).toBe(true);
});

test("parses greeter brightness file with monitor name and legacy plain percentage", () => {
    expect(parseDdcLine("DP-3 65\n")).toEqual({ output: "DP-3", value: 65 });
    expect(parseDdcLine("eDP-1 100")).toEqual({ output: "eDP-1", value: 100 });
    expect(parseDdcLine("eDP-1 0")).toEqual({ output: "eDP-1", value: 0 });
    expect(parseDdcLine("42\n")).toEqual({ output: "", value: 42 });
    expect(parseDdcLine("")).toBe(null);
    expect(parseDdcLine("DP-3 150")).toBe(null);
    expect(parseDdcLine("DP-3 nope")).toBe(null);
});

test("sysfs backlight polling runs only on internal screen without brightness feed", () => {
    expect(shouldPollBacklight(true, false, false, "eDP-1", true)).toBe(true);
    expect(shouldPollBacklight(true, false, false, "DP-3", true)).toBe(false);
    expect(shouldPollBacklight(true, true, false, "eDP-1", true)).toBe(false);
    expect(shouldPollBacklight(true, false, true, "eDP-1", true)).toBe(false);
    expect(shouldPollBacklight(false, false, false, "eDP-1", true)).toBe(false);
    expect(shouldPollBacklight(true, false, false, "", true)).toBe(true);
});

test("brightness socket parser propagates errors without forwarding stale values", () => {
    expect(parseBrightnessEvent({ kind: "brightness", output: "DP-3", value: 60, error: "" })).toEqual({ output: "DP-3", value: 0.6, error: "" });
    expect(parseBrightnessEvent({ kind: "brightness", output: "DP-3", value: 60, error: "DDC write failed" })).toEqual({ output: "DP-3", value: -1, error: "DDC write failed" });
    expect(parseBrightnessEvent({ kind: "brightness", output: "DP-3", value: null, error: "No DDC/CI bus" })).toEqual({ output: "DP-3", value: -1, error: "No DDC/CI bus" });
    expect(parseBrightnessEvent({ kind: "brightness", output: "DP-3", value: null, error: "" })).toEqual({ output: "DP-3", value: -1, error: "Brightness unavailable" });
    expect(parseBrightnessEvent({ kind: "other", value: 50 })).toBe(null);
});
