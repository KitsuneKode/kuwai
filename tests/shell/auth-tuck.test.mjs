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
  expect(authQml).toContain("mask: Region { item: win.here ? backdrop : win.offering ? offer : null }");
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

test("a swap briefly blocks submission, never reuses the old flow and ignores repeated starts", () => {
  const received = [];
  const later = { isResponseRequired:true, submit: value => received.push(value), actionId:"org.freedesktop.policykit.exec", message:"a".repeat(9000000) };
  const timer = () => ({running:false, restart(){this.running=true;}, stop(){this.running=false;}});
  const scope = {
    open:true, tucked:false, sessionLocked:false, succeeded:false, busy:false, wrong:false, used:true, openedAt:0,
    currentFlow:{}, agent:{flow:later}, generation:1, actionId:"", message:"", replaced:false,
    recent:timer(), pauseInput:timer(), changeNotice:timer(), hold:timer(), refreshKeys:timer(),
    fails:2, lockedPermanent:false, lockedUntil:0, lockLeft:0, where:{}, lost:false, Theme:{reloadColors(){}},
    syncPrompt(){}, selectMe(){}, refreshFailures(){}, syncPending(){}
  };
  const fns = functions("shell-auth/shell.qml", ["begin","guardReplacement","submit"], scope);
  expect(fns.submit("sample")).toBeFalse();
  fns.begin();
  fns.begin();
  expect(scope.generation).toBe(2);
  expect(scope.message.length).toBe(2049);
  expect(scope.changeNotice.running).toBeTrue();
  expect(fns.submit("sample")).toBeFalse();
  expect(received).toHaveLength(0);
  scope.pauseInput.stop();
  expect(fns.submit("sample")).toBeTrue();
  expect(received).toEqual(["sample"]);
});

test("a third failure keeps the card open even if the flow ends while checking the tally", () => {
  const scope = { now:0, fails:0, deny:3, failInterval:900, unlockTime:600,
    lockedUntil:0, lockedPermanent:false, wrong:true, open:true, faillock:{running:true},
    get lockLeft(){return Math.max(0, (this.lockedUntil-this.now)/1000);}, finish(){scope.open=false;} };
  const fns = functions("shell-auth/shell.qml", ["applyFailures","ended"],scope);
  const now = new Date("2026-12-27T12:03:00").getTime();
  const misses = [1,2,3].map(n => "2026-12-27 12:0"+n+":00 RHOST   V").join("\n");
  fns.ended();
  expect(scope.open).toBeTrue();
  scope.faillock.running = false;
  fns.applyFailures(misses, now);
  fns.ended();
  expect(scope.open).toBeTrue();
  expect(scope.lockLeft).toBe(600);
  fns.applyFailures(misses, now + 601000);
  expect(scope.fails).toBe(0);
  scope.unlockTime = 0;
  fns.applyFailures(misses, now + 1600000);
  expect(scope.lockedPermanent).toBeTrue();
  fns.ended();
  expect(scope.open).toBeTrue();
  scope.deny = 0;
  fns.applyFailures(misses, now);
  expect(scope.lockedPermanent).toBeFalse();
});

test("a lost prompt drops keys even while busy and only an explicit return may resume", () => {
  const a = functions("shell-auth/shell.qml", ["recover", "resume"], {
    open: true, screenName: "R", tucked: false, lost: false, busy: true, lastSummonTs: 0,
    sessionLocked: false, succeeded: false, usable: [], syncPending() {},
  });
  a.recover();
  expect([a.tucked, a.lost, a.screenName]).toEqual([true, true, ""]);
  a.usable = ["L"];
  a.recover();
  a.usable.unshift("R");
  a.recover();
  expect([a.screenName, a.tucked]).toEqual(["L", true]);
  a.resume("R");
  expect(a.tucked).toBeTrue();
  a.sessionLocked = true;
  a.resume("L");
  expect(a.tucked).toBeTrue();
  a.sessionLocked = a.busy = false;
  a.resume("L");
  expect(a.tucked).toBeFalse();
  expect(authQml).toMatch(/onHereChanged: \{\s*content.reset\(\)/);
  expect(authQml).toContain("onUsableChanged: recover()");
  expect(authQml).toContain('"timeout", "0.15"');
});
