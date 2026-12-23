import { test, expect } from "bun:test";
import { gameInterrupt, gameName, gameState, steamTwin } from "../../shell/services/gamePolicy.mjs";
import { ownsWindow } from "../../shell/services/trayClick.mjs";
import { hdrDetail } from "../../shell/services/displayPresets.mjs";

test("calls and selected apps can interrupt play, existing silence wins", () => {
  expect(gameInterrupt({ category: "call.incoming" }, [], false)).toBe(true);
  expect(gameInterrupt({ app: "Phone" }, ["phone"], false)).toBe(true);
  expect(gameInterrupt({ category: "call" }, [], true)).toBe(false);
  expect(gameInterrupt({ category: "im", severity: "critical" }, [], false)).toBe(false);
});

test("collapse matching Steam copies without losing actions or new messages", () => {
  const old = [{ app: "Steam", title: "Ada", body: "Online", time: 500, urgency: 1 }];
  const n = { appName: "com.valvesoftware.Steam", summary: "Ada", body: "Online", urgency: 1 };
  expect(steamTwin(old, n, 1000)).toBe(true);
  expect(steamTwin(old, { ...n, actions: ["reply"] }, 1000)).toBe(false);
  expect(steamTwin(old, { ...n, body: "Invite" }, 1000)).toBe(false);
  expect(steamTwin(old, n, 3000)).toBe(false);
});

test("EDID, user intent and HDR signal remain separate", () => {
  expect(hdrDetail("supported", null, true, false)).toContain("not confirmed");
  expect(hdrDetail("supported", { hdr: false }, true, false)).toContain("isn’t showing it yet");
  expect(hdrDetail("unsupported", null, false, false)).toContain("doesn’t support HDR");
  expect(hdrDetail("supported", { hdr: true, eotf: "HLG" }, false, false)).toBe("HDR is on");
  expect(hdrDetail("supported", { hdr: false }, false, true)).toContain("paused");
});


test("a running Steam game does not count as the Steam tray window", () => {
  const tray = { id: "steam", hasMenu: true };
  expect(ownsWindow(tray, ["steam_app_730", "steamwebhelper"])).toBe(false);
  expect(ownsWindow(tray, ["com.valvesoftware.Steam"])).toBe(true);
});

test("the bar names the game, never its id", () => {
  expect(gameName({ app: "steam_app_730", name: "Counter-Strike 2" })).toBe("Counter-Strike 2");
  expect(gameName({ app: "steam_app_730", name: "steam_app_730" })).toBe("Steam game");
  expect(gameName({ app: "cs2", name: "" })).toBe("Cs2");
  expect(gameName({ app: "gamescope", name: "" }, "Hades II")).toBe("Hades II");
  expect(gameState({ on: true, choice: "auto" })).toBe("Turned on by itself");
  expect(gameState({ on: false, choice: "off" })).toBe("Off for this game");
});
