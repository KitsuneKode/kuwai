import { expect, test } from "bun:test";
import { readFileSync } from "node:fs";
import { resolve } from "node:path";
import { functions } from "../helpers/qml.mjs";

const root = resolve(import.meta.dir, "../..");
const authQml = readFileSync(resolve(root, "shell-auth/shell.qml"), "utf8");
const authTheme = readFileSync(resolve(root, "shell-auth/config/Theme.qml"), "utf8");
const authNotch = readFileSync(resolve(root, "shell-auth/components/NotchShape.qml"), "utf8");
const islandQml = readFileSync(resolve(root, "shell/services/Island.qml"), "utf8");

test("tucking the password prompt hides it without cancelling polkit or burning a try", () => {
  let written = "";
  let cancelled = false;
  const scope = {
    open: true,
    tucked: false,
    succeeded: false,
    busy: false,
    actionId: "org.kuwai.update.upgrade",
    screenName: "DP-3",
    myPid: "1234",
    agent: { flow: { isCompleted: false, cancelAuthenticationRequest: () => { cancelled = true; } } },
    describe: () => "Install updates",
    authCtl: { running: true, write: t => { written = t; } },
  };
  const fns = functions("shell-auth/shell.qml", ["syncPending", "tuck"], scope);
  fns.tuck();
  expect(scope.tucked).toBe(true);
  expect(cancelled).toBe(false);
  expect(JSON.parse(written.trim())).toEqual({
    pending: "Install updates",
    screen: "DP-3",
    pid: "1234",
    state: "tucked",
  });
});

test("the password prompt can be pulled back on the same screen and refreshes live theme colors", () => {
  expect(authQml).toContain("Theme.reloadColors()");
  expect(authQml).toContain("(root.tucked || n !== root.screenName)");
  expect(authQml).toContain("root.tucked = false;");
  expect(authQml).toContain("id: tuckGrabber");
  expect(readFileSync(resolve(root, "shell-auth/components/AuthCard.qml"), "utf8")).toContain("id: tuckBtn");
  expect(authQml).toContain("mask: Region { item: win.here ? backdrop : null }");
  expect(readFileSync(resolve(root, "shell-auth/components/PromptControl.qml"), "utf8")).toContain("activeFocusOnTab: visible");
  expect(authQml).toContain('ev.event === "summon"');
  expect(authTheme).toContain("function reloadColors()");
  expect(authTheme).toContain("kuwai/look/state.json");
  expect(authTheme).toContain("property bool trackpadNatural: true");
  expect(authNotch).toContain("notchGlassMid");
  expect(authNotch).toContain("PathCubic");
  expect(islandQml).toContain('root.authTucked = String(d.state || "").trim() === "tucked"');
  expect(islandQml).toContain('Paths.bin + "/kuwai-auth-ctl", "summon"');
});

test("a listener that never answers hands over to the built-in agent before giving up", () => {
  let restarts = 0;
  const scope = { registered: false, fallback: false, agent: null, listener: { running: true }, settle: { restart: () => { restarts++; } } };
  const fns = functions("shell-auth/shell.qml", ["claim"], scope);
  fns.claim();
  expect(scope.fallback).toBe(true);
  expect(scope.listener.running).toBe(false);
  expect(restarts).toBe(1);
  scope.agent = { isRegistered: true };
  fns.claim();
  expect(restarts).toBe(1);
  Object.assign(scope, { registered: true, fallback: false, agent: null });
  fns.claim();
  expect(scope.fallback).toBe(false);
});
