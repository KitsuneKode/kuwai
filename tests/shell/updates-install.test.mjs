import { expect, test } from "bun:test";
import { functions } from "../helpers/qml.mjs";

function updates(over = {}) {
  const calls = [];
  const s = Object.assign({
    running: false, lowSpace: false, blocked: false, bin: "kuwai-update", plan: null, ownedRun: false, installPending: "", installAsk: "",
    reviews: { "localsend-bin": { head: "abc123" } }, approvedSha: {}, autoApproved: [], trusted: [], mutationError: "",
    mutationCurrent: null, starter: { command: [], running: false },
    total: 1, runnableCount: 1, repoLive: [], aurLive: [{ name: "localsend-bin" }], flatpak: [], aurReadOnly: false,
    Settings: { updatesPruneCache: false },
    resetRun() { calls.push("reset"); }, setExcluded() {}, selectable(n) { return !!this.approvedSha[n]; },
    enqueueMutation(job) { calls.push(job.args.join(" ")); this.mutationCurrent = job; },
    Island: { screen: "DP-3", open: (...a) => calls.push("open " + a.join(" ")) },
    excluded: {}, safetyCtl: { allReady: true }, pacLocked: false, helperStale: false, helperState: "", helperError: "", helperInfo: { state: "ok", trust: "release" },
    helperProc: { command: [], running: false }, steady: false, handedOff: false, pendingStart: null, lastStart: null, appCtl: { seen: null }
  }, over);
  s.calls = calls;
  return functions("shell/services/Updates.qml", ["requestInstall", "waitingDeps", "approveAndInstall", "installNew", "review", "approve", "unapprove", "setTrusted", "finishMutation", "runAll", "change", "begin", "needsHelper", "updateUpdater"], s);
}

test("a new AUR package is approved at the commit you read, then built and installed alone", () => {
  const u = updates();
  u.approveAndInstall("localsend-bin");
  expect(u.calls).toEqual(["approve localsend-bin abc123"]);
  expect(u.starter.running).toBe(false);
  u.finishMutation(0);
  expect(u.approvedSha["localsend-bin"]).toBe("abc123");
  expect(u.starter.command).toEqual(["kuwai-update", "start", "--aur", "localsend-bin"]);
  expect(u.plan).toEqual({ repo: false, aur: ["localsend-bin"], flatpak: [], add: [], remove: [] });
  expect(u.starter.running).toBe(true);
  expect(u.installPending).toBe("");
});

test("an approval that couldn't be saved installs nothing", () => {
  const u = updates();
  u.approveAndInstall("localsend-bin");
  u.finishMutation(1);
  expect(u.starter.running).toBe(false);
  expect(u.installPending).toBe("");
});

test("already approved or trusted: straight to the build; never while a run is on", () => {
  const u = updates({ approvedSha: { "localsend-bin": "abc123" } });
  u.approveAndInstall("localsend-bin");
  expect(u.starter.command).toEqual(["kuwai-update", "start", "--aur", "localsend-bin"]);
  const busy = updates({ running: true });
  busy.approveAndInstall("localsend-bin");
  expect(busy.calls).toEqual([]);
});

test("the launcher hands over only a package name", () => {
  const u = updates();
  u.requestInstall("localsend-bin; rm -rf ~");
  expect(u.installAsk).toBe("");
  u.requestInstall("localsend-bin");
  expect(u.installAsk).toBe("localsend-bin");
  expect(u.calls).toEqual(["open updates DP-3 pointer"]);
});

test("helperless AUR rows are listed read-only and never start an install", () => {
  const u = updates({ aurReadOnly: true });
  u.requestInstall("localsend-bin");
  expect(u.installAsk).toBe("");
  u.approveAndInstall("localsend-bin");
  expect(u.calls).toEqual([]);
  expect(u.installNew("localsend-bin")).toBe(false);
  expect(u.starter.running).toBe(false);
  u.review("localsend-bin");
  u.approve("localsend-bin");
  u.unapprove("localsend-bin");
  u.setTrusted("localsend-bin", true);
  expect(u.calls).toEqual([]);
});

test("update-everything leaves read-only AUR packages out", () => {
  const u = updates({ aurReadOnly: true, runnableCount: 0 });
  u.runAll();
  expect(u.starter.running).toBe(false);
  const helped = updates();
  helped.runAll();
  expect(helped.starter.command).toEqual(["kuwai-update", "start", "--aur", "localsend-bin", "--unreviewed"]);
});

test("a blocker (low space, low battery) starts nothing", () => {
  const u = updates({ blocked: true });
  u.runAll();
  expect(u.starter.running).toBe(false);
});

test("an Arch package from the launcher installs or goes through the update job, by name only", () => {
  const u = updates({ repoLive: [], aurLive: [] });
  expect(u.change("add", "ripgrep; rm -rf ~")).toBe(false);
  expect(u.starter.running).toBe(false);
  expect(u.change("add", "ripgrep")).toBe(true);
  expect(u.starter.command).toEqual(["kuwai-update", "start", "--add", "ripgrep"]);
  expect(u.plan).toEqual({ repo: false, aur: [], flatpak: [], add: ["ripgrep"], remove: [] });
  expect(u.calls).toEqual(["reset", "open updates DP-3 pointer"]);
  expect(updates({ running: true }).change("remove", "nano")).toBe(false);
  const r = updates();
  r.change("remove", "nano");
  expect(r.starter.command).toEqual(["kuwai-update", "start", "--remove", "nano"]);
  expect(updates({ lowSpace: true }).change("add", "ripgrep")).toBe(false);
  expect(updates({ lowSpace: true }).change("remove", "nano")).toBe(true);
});

test("Flatpak apps and orphans go through the same job, by id or name only", () => {
  const u = updates();
  expect(u.change("flatpak-add", "flathub:org.example.App")).toBe(true);
  expect(u.starter.command).toEqual(["kuwai-update", "start", "--flatpak-add", "flathub:org.example.App"]);
  expect(u.plan.flatpakAdd).toEqual(["flathub:org.example.App"]);
  expect(updates().change("flatpak-add", "flathub:org.example.App; rm -rf ~")).toBe(false);
  expect(updates().change("flatpak-remove", "ripgrep")).toBe(false);
  expect(updates().change("purge", "ripgrep")).toBe(false);
  const o = updates();
  expect(o.change("remove", ["old-dep", "older-dep"])).toBe(true);
  expect(o.starter.command).toEqual(["kuwai-update", "start", "--remove", "old-dep", "older-dep"]);
  expect(updates().change("remove", ["old-dep", "x;y"])).toBe(false);
  expect(updates().change("remove", [])).toBe(false);
});

test("the terminal runs kuwai's own update; a platform's own upgrade is handed off by kuwai-update itself", () => {
  const ran = [];
  const base = { Paths: { bin: "/k/bin" }, Apps: { run: a => ran.push(a) }, handedOff: false };
  functions("shell/services/Updates.qml", ["terminal"], base).terminal();
  functions("shell/services/Updates.qml", ["terminal"], Object.assign({}, base, { handedOff: true })).terminal();
  expect(ran[0].slice(-2)).toEqual(['"$1" upgrade; printf "\\nDone. Press Enter to close. "; read _', "/k/bin/kuwai-pkgs"]);
  expect(ran[1]).toEqual(ran[0]);
  expect(ran.some(a => a.join(" ").includes("paru -Syu"))).toBe(false);
});

test("a stale updater is updated first, then the same update starts", () => {
  const u = updates({ helperStale: true, approvedSha: { "localsend-bin": "abc123" }, helperInfo: { state: "stale", trust: "release" } });
  u.approveAndInstall("localsend-bin");
  expect(u.starter.running).toBe(false);
  expect(u.pendingStart.args).toEqual(["kuwai-update", "start", "--aur", "localsend-bin"]);
  u.updateUpdater();
  expect(u.helperProc.command).toEqual(["kuwai-update", "install-helper"]);
  expect(u.helperProc.running).toBe(true);
  u.helperStale = false;
  u.begin(u.pendingStart.args, u.pendingStart.plan);
  expect(u.starter.running).toBe(true);
  expect(u.pendingStart).toBe(null);
  expect(u.lastStart.args).toEqual(["kuwai-update", "start", "--aur", "localsend-bin"]);
});

test("an Arch-only update never waits on the updater", () => {
  const u = updates({ helperStale: true });
  expect(u.change("add", "ripgrep")).toBe(true);
  expect(u.starter.running).toBe(true);
  const steady = updates({ helperStale: true, steady: true });
  expect(steady.change("add", "ripgrep")).toBe(false);
  expect(steady.pendingStart.args).toEqual(["kuwai-update", "start", "--add", "ripgrep"]);
});

test("an app picked in the launcher installs in the notch; a refused start still opens Updates", () => {
  const seen = { id: "obs-studio", title: "OBS Studio" };
  const u = updates();
  u.Island.close = () => u.calls.push("close");
  expect(u.change("add", "obs-studio", seen)).toBe(true);
  expect(u.appCtl.seen).toBe(seen);
  expect(u.calls).toEqual(["reset", "close"]);
  const stale = updates({ helperStale: true, steady: true });
  stale.Island.close = () => stale.calls.push("close");
  expect(stale.change("add", "obs-studio", seen)).toBe(false);
  expect(stale.calls).toEqual(["open updates DP-3 pointer"]);
});

test("build-only updates name the build without repeating the version", () => {
  const u = functions("shell/services/Updates.qml", ["versionSplit"], {});
  expect(u.versionSplit("3.2.8", "3.2.8")).toEqual(["", "New build"]);
  expect(u.versionSplit("3.2.8-1", "3.2.8-2")).toEqual(["", "New build 2"]);
  expect(u.versionSplit("3.2.8", "3.2.9")).toEqual(["3.2.", "9"]);
  expect(u.versionSplit("", "")).toEqual(["", ""]);
});

test("no signed match never starts setup, including from the development checkout", () => {
  for (const trust of ["clone", "mismatch", "unknown"]) {
    const u = updates({helperStale:true, helperInfo:{state:"stale", trust}});
    u.updateUpdater();
    expect(u.helperProc.running).toBe(false);
    expect(u.helperProc.command).toEqual([]);
  }
});

test("the package lock guards every package start, never Flatpak", () => {
  for (const arg of ["--repo","--add","--remove","--aur","--undo=token","--repo-add"]) {
    const u = updates({pacLocked:true});
    expect(u.begin(["u","start",arg], {})).toBe(false);
    expect(u.starter.running).toBe(false);
  }
  expect(updates({pacLocked:true,helperStale:true}).begin(["u","start","--flatpak","app"],{})).toBe(true);
});

test("a changed recipe while saving releases the install button and installs nothing", () => {
  const u = updates({installPending:"localsend-bin",mutationCurrent:{op:"approve",name:"localsend-bin",sha:"old"}});
  u.finishMutation(0);
  expect(u.installPending).toBe("");
  expect(u.starter.running).toBe(false);
  expect(u.mutationError).toContain("changed");
});
