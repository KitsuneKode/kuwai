import { describe, expect, test } from "bun:test";
import { readFileSync } from "node:fs";
import * as ReaperContract from "../../shell/services/reaperContract.mjs";
import * as ClipState from "../../shell/services/clipstate.mjs";
import * as RecordSeat from "../../shell/services/recordSeat.mjs";

const source = readFileSync(new URL("../../shell/services/ClipboardRecorder.qml", import.meta.url), "utf8");
const BOOT = "11111111-2222-3333-4444-555555555555";
const NOW = 1796679000;

function block(from) {
  const open = source.indexOf("{", from);
  let depth = 1, end = open;
  while (depth && ++end < source.length) {
    if (source[end] === "{") depth++;
    if (source[end] === "}") depth--;
  }
  return { open, end };
}

function fn(name) {
  const at = source.indexOf("    function " + name + "(");
  if (at < 0) throw new Error("missing function " + name);
  return source.slice(at, block(at).end + 1);
}

function handler(anchor, name) {
  const at = source.indexOf(name + ":", source.indexOf(anchor));
  const line = source.slice(at + name.length + 1, source.indexOf("\n", at)).trim();
  if (!line.startsWith("{")) return line;
  const { open, end } = block(at);
  return source.slice(open + 1, end);
}

function binding(name, stop) {
  const at = source.indexOf(" " + name + ": ") + name.length + 3;
  return source.slice(at, source.indexOf(stop, at)).trim();
}

const NAMES = ["syncRecState", "clearReaperRec", "forgetLegacyReaperPending", "clearReaperContract", "showReaperContract",
  "readReaperContract", "checkReaperContractAlive", "ambiguousRecording", "manualPause", "togglePause",
  "pauseRecording", "resumeRecording", "recLockStep", "setPaused", "stopRecording"];
const FUNCS = NAMES.map(fn).join("\n");
const REAPER_RECORDING = binding("reaperRecording", "\n");
const RECINFO = binding("recInfo", "\n    readonly property bool recPaused");
const KEYS = binding("recKeystrokes", "\n");

function shell() {
  const calls = { legacyReload: 0, aliveReload: 0 };
  const later = [];
  const root = {
    kuwaiRecSince: 0, kuwaiMeta: null, kuwaiRecPid: "42", kuwaiRecTarget: "", recSince: 0, recTarget: "", recStopping: false,
    reaperRecSince: 0, reaperRecTarget: "", reaperPendingSince: 0, reaperPendingTarget: "", reaperRecPid: "",
    reaperPendingInfo: null, reaperRecInfo: null,
    reaperBootId: BOOT, reaperContractChecked: false, reaperContractOk: false, reaperContractState: null,
    reaperContractPid: "", reaperContractKey: "", reaperContractPending: null, reaperContractLive: false,
    reaperSavedPrimed: false, reaperSavedKey: "", reaperLastSaved: null,
    reaperRecView: { reload() { calls.legacyReload++; } },
    reaperContractAlive: { reload() { calls.aliveReload++; } },
    ReaperContract, ClipState, RecordSeat, Saver: { locked: false }, recLockPaused: false,
    recBin: "native", reaperBin: "reaper", commands: [], errors: [],
    pauseCommand: { createObject(owner, { command }) { owner.commands.push(command); return {}; } },
    recordError(message) { root.errors.push(message); },
    Qt: { callLater(f) { later.push(f); } },
    Date: { now: () => NOW * 1000 },
  };
  root.root = root;
  const isReaper = new Function("root", "with (root) { return (" + REAPER_RECORDING + "); }");
  Object.defineProperty(root, "reaperRecording", { get: () => isReaper(root) });
  for (const key of ["kuwaiMetaReady", "recInfo", "recCanPause", "recPaused", "nativeNeedsPause", "reaperNeedsPause"]) {
    const value = new Function("root", "with (root) { return (" + (key === "recInfo" ? RECINFO : binding(key, "\n")) + "); }");
    Object.defineProperty(root, key, { get: () => value(root) });
  }
  const api = new Function("root", "with (root) {\n" + FUNCS + "\nreturn { " + NAMES.join(", ") + " };\n}")(root);
  Object.assign(root, api);
  const derive = new Function("root", "with (root) { const recInfo = (" + RECINFO + "); return { recInfo, recKeystrokes: (" + KEYS + ") }; }");
  const run = (anchor, name, text) => new Function("root", "text", "with (root) {\n" + handler(anchor, name) + "\n}")(root, () => text);
  return {
    root, calls,
    flush() { while (later.length) later.shift()(); },
    state(raw) { api.readReaperContract(raw); },
    stat(text) { api.checkReaperContractAlive(text); },
    legacy(text) { run("id: reaperRecView", "onLoaded", text); },
    legacyGone() { run("id: reaperRecView", "onLoadFailed", ""); },
    legacySaved() { run('"/reaper/recording.saved"', "onFileChanged", ""); },
    view() { return derive(root); },
    lock() {
      root.Saver.locked = true;
      for (const name of ["onNativeNeedsPauseChanged", "onReaperNeedsPauseChanged"]) {
        const at = source.indexOf(name + ":");
        new Function("root", "with (root) {" + source.slice(at + name.length + 1, block(at).end + 1) + "}")(root);
      }
    },
  };
}

for (const backend of ["native", "reaper"]) {
  test(backend + " lock pauses once, never resumes while locked, and manual resume uses the same backend", () => {
    const s = shell(), r = s.root;
    const info = { since: NOW, paused: false, canPause: true };
    if (backend === "native") {
      r.kuwaiRecSince = NOW;
      r.kuwaiMeta = Object.assign(info, { takePid: "42" });
      r.syncRecState();
    } else {
      r.reaperContractOk = true;
      r.showReaperContract(info);
    }
    const pause = backend === "native" ? [backend, "pause", "on", "42"] : [backend, "pause"];
    s.lock();
    expect(r.recLockPaused).toBe(true);
    info.paused = true;
    s.lock();
    r.togglePause();
    expect(r.commands).toEqual([pause]);
    r.Saver.locked = false;
    r.togglePause();
    expect(r.commands).toEqual([pause, backend === "native" ? [backend, "pause", "off", "42"] : [backend, "resume"]]);
    expect(r.recLockPaused).toBe(false);
  });
}

test("an unsupported native recorder never gets a pause signal", () => {
  const s = shell(), r = s.root;
  r.kuwaiRecSince = NOW;
  r.kuwaiMeta = { takePid: "42", since: NOW, paused: false, canPause: false };
  r.syncRecState();
  r.togglePause();
  s.lock();
  expect(r.commands).toEqual([]);
  expect(r.errors).toHaveLength(2);
});

test("concurrent takes never guess a manual control target, but lock covers both", () => {
  const s = shell(), r = s.root;
  r.kuwaiRecSince = NOW;
  r.kuwaiMeta = { takePid: "42", since: NOW, paused: false, canPause: true };
  r.reaperContractOk = true;
  r.showReaperContract({ since: NOW, paused: false });
  r.togglePause();
  r.stopRecording();
  expect(r.errors).toHaveLength(2);
  expect(r.commands).toEqual([]);
  s.lock();
  expect(r.commands).toEqual([["native", "pause", "on", "42"], ["reaper", "pause"]]);
});

function rec(over = {}) {
  return {
    id: "vid_01abc", pid: 4242, startTicks: 777, bootId: BOOT, startedAt: NOW - 83, pausedTotalMs: 0, pausedAt: null,
    mode: "display", target: "DP-3", screens: ["DP-3"], phase: "recording", keystrokes: true, ...over,
  };
}

function stateJson(recording, lastSaved = null) {
  return JSON.stringify({ v: 1, recording, lastSaved });
}

function statLine(pid, comm, ticks) {
  const after = ["S", "1", pid, pid, "0", "-1", "4194560", "100", "0", "0", "0", "5", "3", "0", "0", "20", "0", "4", "0", String(ticks), "123456"];
  return pid + " (" + comm + ") " + after.join(" ") + "\n";
}

const SAVED = { id: "vid_01abc", path: "/home/user/Videos/reaper/vid 01abc.mp4", title: "Demo take", durationMs: 14250, at: NOW - 1 };

describe("statStartTicks", () => {
  test("reads field 22 after the last parenthesis, whatever the comm holds", () => {
    expect(ReaperContract.statStartTicks(statLine(4242, "reaper", 777))).toBe(777);
    expect(ReaperContract.statStartTicks(statLine(4242, "rea per) (x", 98765432))).toBe(98765432);
    expect(ReaperContract.statStartTicks(statLine(4242, ") 1 2 3 (", 31337))).toBe(31337);
  });

  test("a truncated or malformed stat yields nothing", () => {
    expect(ReaperContract.statStartTicks("")).toBeNull();
    expect(ReaperContract.statStartTicks("4242 reaper S 1 2")).toBeNull();
    expect(ReaperContract.statStartTicks("4242 (reaper) S 1 2 3")).toBeNull();
    expect(ReaperContract.statStartTicks(statLine(4242, "reaper", "12x"))).toBeNull();
  });

  test("bootIdOf trims the kernel file and rejects junk", () => {
    expect(ReaperContract.bootIdOf(BOOT.toUpperCase() + "\n")).toBe(BOOT);
    expect(ReaperContract.bootIdOf("not a boot id")).toBe("");
  });
});

describe("contractStep", () => {
  test("maps recording, paused and stopping phases onto the island's recInfo", () => {
    const live = ReaperContract.contractStep(stateJson(rec()), { nowSec: NOW, bootId: BOOT });
    expect(live.authoritative).toBe(true);
    expect(live.info).toEqual({
      active: true, id: "vid_01abc", since: NOW - 83, target: "DP-3", pid: "4242", paused: false, pausedTotalMs: 0,
      pausedSince: 0, screens: ["DP-3"], mode: "display", stopping: false, keystrokes: true,
    });

    const paused = ReaperContract.contractStep(stateJson(rec({ phase: "paused", pausedAt: NOW - 20, pausedTotalMs: 4000, mode: "region" })), { nowSec: NOW, bootId: BOOT });
    expect(paused.info).toMatchObject({ paused: true, pausedSince: NOW - 20, pausedTotalMs: 4000, mode: "region", stopping: false });
    expect(ClipState.recordedSeconds(paused.info, NOW)).toBe(59);

    const pausedNoMark = ReaperContract.contractStep(stateJson(rec({ phase: "paused" })), { nowSec: NOW, bootId: BOOT });
    expect(pausedNoMark.info?.pausedSince).toBe(NOW);

    const stopping = ReaperContract.contractStep(stateJson(rec({ phase: "stopping", keystrokes: false })), { nowSec: NOW, bootId: BOOT });
    expect(stopping.info).toMatchObject({ stopping: true, paused: false, keystrokes: false });
  });

  test("a recording from another boot is stale, not shown", () => {
    const step = ReaperContract.contractStep(stateJson(rec({ bootId: "99999999-2222-3333-4444-555555555555" })), { nowSec: NOW, bootId: BOOT });
    expect(step).toMatchObject({ authoritative: true, stale: true, recording: null, info: null });
  });

  test("absent or unreadable state is not authoritative", () => {
    for (const raw of ["", "{broken", JSON.stringify({ v: 2, recording: null })]) {
      expect(ReaperContract.contractStep(raw, { nowSec: NOW, seenSaved: "k" })).toMatchObject({ authoritative: false, savedKey: "k", saved: null });
    }
  });

  test("lastSaved fires once per take and never on the first read", () => {
    const raw = stateJson(null, SAVED);
    const first = ReaperContract.contractStep(raw, { nowSec: NOW, primed: false });
    expect(first.saved).toBeNull();
    const again = ReaperContract.contractStep(stateJson(null, { ...SAVED, id: "vid_02" }), { nowSec: NOW, seenSaved: first.savedKey, primed: true });
    expect(again.saved?.id).toBe("vid_02");
    const repeat = ReaperContract.contractStep(stateJson(null, { ...SAVED, id: "vid_02" }), { nowSec: NOW, seenSaved: again.savedKey, primed: true });
    expect(repeat.saved).toBeNull();
    expect(ReaperContract.contractStep(stateJson(null, null), { nowSec: NOW, seenSaved: again.savedKey, primed: true }).savedKey).toBe(again.savedKey);
  });
});

describe("Clipboard.qml wiring", () => {
  test("a live contract recording shows only after its pid's start ticks match", () => {
    const s = shell();
    s.state(stateJson(rec()));
    expect(s.root.reaperContractOk).toBe(true);
    expect(s.root.reaperContractPid).toBe("4242");
    expect(s.root.recSince).toBe(0);
    s.flush();
    expect(s.calls.aliveReload).toBe(1);
    s.stat(statLine(4242, "reaper (main)", 777));
    expect(s.root.reaperContractLive).toBe(true);
    expect(s.root.recSince).toBe(NOW - 83);
    expect(s.root.reaperRecPid).toBe("");
    expect(s.view().recInfo).toMatchObject({ pid: "4242", target: "DP-3", screens: ["DP-3"], keystrokes: true });
    expect(s.view().recKeystrokes).toBe(true);

    s.state(stateJson(rec({ phase: "paused", pausedAt: NOW - 5, keystrokes: false })));
    expect(s.view().recInfo).toMatchObject({ paused: true, pausedSince: NOW - 5 });
    expect(s.view().recKeystrokes).toBe(false);

    s.state(stateJson(rec({ phase: "stopping" })));
    expect(s.root.recStopping).toBe(true);
  });

  test("a crashed recorder whose pid was reused is rejected", () => {
    const s = shell();
    s.state(stateJson(rec()));
    s.stat(statLine(4242, "bash", 999));
    expect(s.root.reaperContractLive).toBe(false);
    expect(s.root.recSince).toBe(0);
    expect(s.root.reaperRecInfo).toBeNull();
  });

  test("a recording left from before a reboot never reaches the island", () => {
    const s = shell();
    s.state(stateJson(rec({ bootId: "99999999-2222-3333-4444-555555555555" })));
    expect(s.root.reaperContractPid).toBe("");
    s.flush();
    expect(s.calls.aliveReload).toBe(0);
    expect(s.root.recSince).toBe(0);
  });

  test("recording: null clears the take", () => {
    const s = shell();
    s.state(stateJson(rec()));
    s.stat(statLine(4242, "reaper", 777));
    s.state(stateJson(null, SAVED));
    expect(s.root).toMatchObject({ recSince: 0, reaperRecSince: 0, reaperRecInfo: null, reaperContractPid: "", reaperContractLive: false, recStopping: false });
    expect(s.view().recKeystrokes).toBe(false);
  });

  test("without state.json the legacy recording.active flow runs unchanged", () => {
    const s = shell();
    s.state("");
    expect(s.root.reaperContractChecked).toBe(true);
    expect(s.root.reaperContractOk).toBe(false);
    s.legacy("vid_9\t" + (NOW - 30) + "\tDP-3\t\t0\t0\tDP-3\tdisplay\n");
    expect(s.root.recSince).toBe(NOW - 30);
    expect(s.view().recInfo).toMatchObject({ target: "DP-3", screens: ["DP-3"] });
    expect(s.view().recKeystrokes).toBe(false);
    s.legacyGone();
    expect(s.root.recSince).toBe(0);
  });

  test("while the contract holds, recording.active is ignored", () => {
    const s = shell();
    s.state(stateJson(rec()));
    s.stat(statLine(4242, "reaper", 777));
    s.legacy("other\t" + (NOW - 5) + "\tHDMI-A-1\t\t0\t0\tHDMI-A-1\tdisplay\n");
    s.legacyGone();
    expect(s.root.recSince).toBe(NOW - 83);
    expect(s.root.recTarget).toBe("DP-3");
  });

  test("state.json going away hands back to recording.active", () => {
    const s = shell();
    s.state(stateJson(rec()));
    s.stat(statLine(4242, "reaper", 777));
    s.state("");
    expect(s.root.reaperContractOk).toBe(false);
    expect(s.root.recSince).toBe(0);
    expect(s.calls.legacyReload).toBe(1);
  });

  test("taking over from legacy drops its pending pid check", () => {
    const s = shell();
    s.state("");
    s.legacy("vid_9\t" + (NOW - 30) + "\tDP-3\t5151\t0\t0\tDP-3\tdisplay\n");
    expect(s.root.reaperRecPid).toBe("5151");
    s.state(stateJson(rec()));
    expect(s.root.reaperRecPid).toBe("");
    expect(s.root.reaperPendingInfo).toBeNull();
  });

  test("lastSaved and recording.saved never both end a stop", () => {
    const s = shell();
    s.state(stateJson(null, SAVED));
    expect(s.root.reaperLastSaved).toBeNull();
    s.root.recStopping = true;
    s.legacySaved();
    expect(s.root.recStopping).toBe(true);
    s.state(stateJson(null, { ...SAVED, id: "vid_02", path: "/v/2.mp4" }));
    expect(s.root.reaperLastSaved).toMatchObject({ id: "vid_02", path: "/v/2.mp4" });
    expect(s.root.recStopping).toBe(false);
    s.root.reaperLastSaved = null;
    s.state(stateJson(null, { ...SAVED, id: "vid_02", path: "/v/2.mp4" }));
    expect(s.root.reaperLastSaved).toBeNull();

    const legacy = shell();
    legacy.state("");
    legacy.root.recStopping = true;
    legacy.legacySaved();
    expect(legacy.root.recStopping).toBe(false);
  });
});
