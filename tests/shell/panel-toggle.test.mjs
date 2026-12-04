import { expect, test } from "bun:test";
import { closes, heldFrom } from "../../shell/services/panelToggle.mjs";

const launcherOn = (screen, keyless = false) => ({ panel: "launcher", screen, keyless });

test("the shortcut closes its panel on the screen it is open on", () => {
    expect(closes(launcherOn("DP-3"), "launcher", "DP-3")).toBe(true);
});

test("the shortcut closes a panel that holds the keyboard on another screen", () => {
    expect(closes(launcherOn("DP-3"), "launcher", "eDP-1")).toBe(true);
});

test("a pointer preview elsewhere is claimed, not closed", () => {
    expect(closes(launcherOn("DP-3", true), "launcher", "eDP-1")).toBe(false);
    expect(closes(launcherOn("DP-3", true), "launcher", "DP-3")).toBe(true);
});

test("another panel's shortcut never closes this one", () => {
    expect(closes(launcherOn("DP-3"), "settings", "DP-3")).toBe(false);
    expect(closes({ panel: "", screen: "", keyless: false }, "launcher", "DP-3")).toBe(false);
});

test("a shown panel is held from any screen while it has the keyboard", () => {
    expect(heldFrom({ panel: "notifications", screen: "DP-3", keyless: false }, "eDP-1")).toBe(true);
    expect(heldFrom({ panel: "", screen: "DP-3", keyless: false }, "DP-3")).toBe(false);
});
