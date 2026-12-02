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
  let pending = "";
  let cancelled = false;
  const scope = {
    open: true,
    tucked: false,
    succeeded: false,
    busy: false,
    actionId: "org.freedesktop.policykit.exec",
    screenName: "DP-3",
    myPid: "1234",
    agent: { flow: { isCompleted: false, cancelAuthenticationRequest: () => { cancelled = true; } } },
    describe: () => "Install updates",
    pendingFile: { setText: t => { pending = t; } },
  };
  const fns = functions("shell-auth/shell.qml", ["syncPending", "tuck"], scope);
  fns.tuck();
  expect(scope.tucked).toBe(true);
  expect(cancelled).toBe(false);
  expect(pending).toBe("Install updates\nDP-3\n1234\ntucked\n");
});

test("the password prompt can be pulled back on the same screen and refreshes live theme colors", () => {
  expect(authQml).toContain("Theme.reloadColors()");
  expect(authQml).toContain("(root.tucked || n !== root.screenName)");
  expect(authQml).toContain("root.tucked = false;");
  expect(authQml).toContain("id: tuckGrabber");
  expect(authQml).toContain("id: tuckBtn");
  expect(authQml).toContain("mask: Region { item: win.here ? backdrop : null }");
  expect(authQml).toContain("activeFocusOnTab: visible");
  expect(authQml).toContain("root.summonQueued");
  expect(authTheme).toContain("function reloadColors()");
  expect(authTheme).toContain("kuwai/look/state.json");
  expect(authTheme).toContain("property bool trackpadNatural: true");
  expect(authNotch).toContain("notchGlassMid");
  expect(authNotch).toContain("PathCubic");
  expect(islandQml).toContain('root.authTucked = (l[3] || "").trim() === "tucked"');
  expect(islandQml).toContain('summonFile.setText(screenName + "\\n" + Date.now() + "\\n")');
});
