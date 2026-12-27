import { describe, expect, test } from "bun:test";
import { readFileSync } from "node:fs";
import { functions } from "../helpers/qml.mjs";
import { surface } from "../helpers/surfaces.mjs";
import {
  duration, elide, gather, LABEL_MAX, momentFor, parseFinish, shortCommand, showFor, SHOW_MS, FAILED_MS,
  spokenDuration, target, words, worthShowing
} from "../../shell/services/commandDone.mjs";
import { allowedMoment, cutsIn, isAmbient, waitsBehind } from "../../shell/services/moments.mjs";

const NOW = 1_800_000_000_000;
const ev = (o = {}) => ({ window: 3, pid: 4242, socket: "unix:/sbx/kitty-4242", status: 0, seconds: 72, command: "bun test", at: NOW, ...o });
const json = o => JSON.stringify({ window: 3, pid: 4242, socket: "unix:/sbx/kitty-4242", status: 0, seconds: 12.4, command: "sleep 12; true", ...o });

describe("parseFinish", () => {
  test("a pane's finish comes through whole", () => {
    expect(parseFinish(json(), NOW)).toEqual({ window: 3, pid: 4242, socket: "unix:/sbx/kitty-4242", status: 0, seconds: 12.4, command: "sleep 12; true", at: NOW });
  });
  test("numbers sent as text are read; no socket is allowed", () => {
    const f = parseFinish(json({ window: "7", pid: "99", status: "2", socket: "" }), NOW);
    expect(f && [f.window, f.pid, f.status, f.socket]).toEqual([7, 99, 2, ""]);
  });
  test("anything that isn't one is refused", () => {
    for (const bad of ["", "{", "[]", "null", "42", json({ window: 0 }), json({ window: -1 }), json({ pid: 1 }), json({ pid: "1x" }),
      json({ status: "x" }), json({ seconds: -1 }), json({ seconds: "nan" }), json({ seconds: 1e9 }), json({ window: 1.5 }),
      json({ socket: "tcp:localhost:1" }), json({ socket: "unix:/a b" }), json({ socket: "unix:" })]) {
      expect(parseFinish(bad, NOW)).toBeNull();
    }
  });
  test("control characters and bidi overrides in the command become spaces, and it is capped", () => {
    const f = parseFinish(json({ command: "echo \u001b[31mred‮\u0007 done\n" + "x".repeat(5000) }), NOW);
    expect(f.command.startsWith("echo [31mred done x")).toBe(true);
    expect(f.command.length).toBe(2000);
    expect(/[\u0000-\u001f‮]/.test(f.command)).toBe(false);
  });
});

describe("shortCommand", () => {
  const cases = [
    ["bun test", "bun test"],
    ["bun test ./tests --watch", "bun test"],
    ["sleep 12; true", "sleep 12"],
    ["FOO=1 BAR=2 sudo -E make -j8 all", "make"],
    ["python -m pytest -q -p no:cacheprovider tests", "pytest"],
    ["python3 -m http.server", "http.server"],
    ["cargo build --release", "cargo build"],
    ["npm run build", "npm run"],
    ["git push origin main", "git push"],
    ["./scripts/build.sh --prod", "build.sh"],
    ["bin/kuwai-rehearse --changed --gate", "kuwai-rehearse"],
    ["/usr/bin/time -v nice -n 10 ninja -C build", "ninja"],
    ["'my tool' --flag", "my tool"],
    ["(cd x && make)", "cd"],
    ["kitten @ ls", "kitten"],
    ["", ""],
  ];
  for (const [line, want] of cases) test(JSON.stringify(line) + " → " + JSON.stringify(want), () => expect(shortCommand(line)).toBe(want));
  test("a long name is shortened with an ellipsis to the label's room", () => {
    const s = shortCommand("a-very-long-build-script-name-that-goes-on-and-on --flag");
    expect(Array.from(s).length).toBe(LABEL_MAX);
    expect(s.endsWith("…")).toBe(true);
  });
  test("non-Latin and emoji names are cut on characters, not code units", () => {
    const s = shortCommand("🚀".repeat(40));
    expect(Array.from(s).length).toBe(LABEL_MAX);
    expect(s.endsWith("…")).toBe(true);
    expect(shortCommand("テスト 実行")).toBe("テスト");
  });
  test("words keeps quoted spaces and splits on separators", () => {
    expect(words(`a "b c" d;e|f`)).toEqual(["a", "b c", "d", ";", "e", "|", "f"]);
    expect(elide("abcdef", 4)).toBe("abc…");
  });
});

describe("duration", () => {
  const cases = [[0, "0 s"], [9.6, "10 s"], [59, "59 s"], [60, "1 min"], [72, "1 min 12 s"], [599, "9 min 59 s"], [600, "10 min"], [3599, "60 min"], [3600, "1 h"], [3720, "1 h 2 min"], [90000, "25 h"]];
  for (const [s, want] of cases) test(s + " → " + want, () => expect(duration(s)).toBe(want));
  test("spoken in words for screen readers", () => {
    expect(spokenDuration(72)).toBe("1 minute 12 seconds");
    expect(spokenDuration(7260)).toBe("2 hours 1 minute");
    expect(spokenDuration(1)).toBe("1 second");
  });
});

describe("worthShowing", () => {
  test("only past the threshold, and never when off or away", () => {
    expect(worthShowing(ev({ seconds: 12 }), 10)).toBe(true);
    expect(worthShowing(ev({ seconds: 10 }), 10)).toBe(true);
    expect(worthShowing(ev({ seconds: 9.9 }), 10)).toBe(false);
    expect(worthShowing(ev({ seconds: 3600 }), 0)).toBe(false);
    expect(worthShowing(ev({ seconds: 40 }), 60)).toBe(false);
    expect(worthShowing(ev({ seconds: 40 }), 10, { away: true })).toBe(false);
    expect(worthShowing(null, 10)).toBe(false);
  });
});

describe("coalescing", () => {
  test("a finish while none is showing starts over", () => {
    expect(gather([ev({ window: 1 }), ev({ window: 2 })], ev({ window: 3 }), false).map(r => r.window)).toEqual([3]);
  });
  test("finishes while one shows or waits are one moment, the same pane counted once", () => {
    let r = gather([], ev({ window: 1 }), false);
    r = gather(r, ev({ window: 2, status: 1 }), true);
    r = gather(r, ev({ window: 1, at: NOW + 5 }), true);
    expect(r.map(x => x.window)).toEqual([2, 1]);
    r = gather(r, ev({ window: 9 }), true);
    expect(momentFor(r)).toMatchObject({ kind: "command", label: "3 finished", value: "1 failed", glyph: "x-circle", tone: "error", valueTone: "error", count: 3, failed: true });
  });
  test("a tap goes to the newest that failed, else the newest", () => {
    expect(target([ev({ window: 1, status: 2 }), ev({ window: 2 }), ev({ window: 3 })]).window).toBe(1);
    expect(target([ev({ window: 1 }), ev({ window: 2 })]).window).toBe(2);
    expect(target([])).toBeNull();
  });
  test("many that all passed: a bare count with the ✓", () => {
    const m = momentFor([ev({ window: 1 }), ev({ window: 2 })]);
    expect(m).toMatchObject({ label: "2 finished", value: "", glyph: "check-circle", tone: "done", spoken: "2 commands finished" });
  });
  test("bounded however many arrive", () => {
    let r = [];
    for (let i = 1; i <= 500; i++) r = gather(r, ev({ window: i }), true);
    expect(r.length).toBe(99);
    expect(momentFor(r).label).toBe("99 finished");
  });
});

describe("momentFor one", () => {
  test("passed: ✓ in green, the command, the time it took", () => {
    expect(momentFor([ev()])).toEqual({ kind: "command", glyph: "check-circle", label: "bun test", value: "1 min 12 s", tone: "done", valueTone: "secondary",
                                        spoken: "bun test finished after 1 minute 12 seconds", failed: false, count: 1, at: NOW });
  });
  test("failed: ✗ in red, and it stays a little longer", () => {
    const m = momentFor([ev({ status: 1, seconds: 12 })]);
    expect(m).toMatchObject({ glyph: "x-circle", tone: "error", value: "12 s", spoken: "bun test failed after 12 seconds", failed: true });
    expect(showFor(m)).toBe(FAILED_MS);
    expect(showFor(momentFor([ev()]))).toBe(SHOW_MS);
    expect(FAILED_MS).toBeGreaterThan(SHOW_MS);
  });
  test("no command line (a shell without it): a word, not nothing", () => {
    expect(momentFor([ev({ command: "" })]).label).toBe("Command");
    expect(momentFor([])).toBeNull();
  });
});

describe("moments: priority", () => {
  test("an agent cuts in over a finished command; a command never cuts in", () => {
    expect(cutsIn({ kind: "command" }, { kind: "agent" })).toBe(true);
    expect(cutsIn({ kind: "agent" }, { kind: "command" })).toBe(false);
    expect(cutsIn({ kind: "command" }, { kind: "command" })).toBe(false);
    expect(cutsIn({ kind: "device" }, { kind: "copied" })).toBe(true);
    expect(cutsIn(null, { kind: "agent" })).toBe(false);
  });
  test("a command waits behind an agent waiting on you", () => {
    expect(waitsBehind({ kind: "agent", sticky: true }, { kind: "command" })).toBe(true);
    expect(waitsBehind({ kind: "agent" }, { kind: "command" })).toBe(false);
    expect(waitsBehind({ kind: "agent", sticky: true }, { kind: "note" })).toBe(false);
  });
  test("ambient: not under Focus / Do Not Disturb, not over a film", () => {
    expect(isAmbient("command")).toBe(true);
    expect(allowedMoment({ kind: "command" }, { muted: true, fullscreen: false })).toBe(false);
    expect(allowedMoment({ kind: "command" }, { muted: false, fullscreen: true })).toBe(false);
    expect(allowedMoment({ kind: "command" }, { muted: false, fullscreen: false })).toBe(true);
  });
});

describe("wiring", () => {
  const read = p => readFileSync(new URL("../../" + p, import.meta.url), "utf8");
  test("the shell listens on `command done` and draws the mark in the moment's slot", () => {
    expect(read("shell/services/CommandDone.qml")).toMatch(/target: "command"[\s\S]*function done\(json: string\)/);
    expect(surface("shell/modules/island/IslandRest.qml")).toMatch(/CommandMark \{ visible: momentLead\.m\.kind === "command"/);
    expect(read("shell/shell.qml")).toMatch(/: CommandDone\b/);
  });
  test("Super+Ctrl+Enter goes to the pane of a finished command", () => {
    expect(read("shell/modules/Shortcuts.qml")).toMatch(/m\.kind === "command" && m\.go\)[\s\S]*m\.go\(\)/);
  });
  test("the jump passes the pane as arguments, never through a shell", () => {
    const src = read("shell/services/CommandDone.qml");
    expect(src).toMatch(/\["kitten", "@", "--to", f\.socket, "focus-window", "--match", "id:" \+ Math\.floor\(Number\(f\.window\)\)\]/);
    expect(src).not.toMatch(/"sh", "-c"|bash -c/);
  });
  test("kitty's own notice for the same finish steps aside once the notch says it", () => {
    expect(read("shell/services/Notifs.qml")).toMatch(/CommandDone\.saysIt && Triage\.kittyCommandDone/);
  });
});

test("background progress is measured, private, transient and cannot replace an approval", () => {
  const Moments = { now:null, queue:[], covered:false, show(m) { this.now = m; }, dismissNow() { this.now = null; } };
  const scope = functions("shell/services/CommandDone.qml", ["updateProgress"], {
    Logic: { parseFinish, worthShowing, SHOW_MS }, Theme:{}, Moments, Settings:{commandDoneAfter:10}, Saver:{away:false}, Notifs:{sharing:false}
  });
  const progress = (percent, extra={}) => scope.updateProgress(json({percent, command:"<img> \u202e $(bad)", ...extra}));
  for (const n of [true, -1, 101, 12.5, "53", undefined]) progress(n);
  progress(31, {seconds:9});
  progress(31, {socket:"tcp:local"});
  scope.Notifs.sharing = true;
  progress(31);
  scope.Notifs.sharing = false;
  expect(Moments.now).toBeNull();
  const ask = { kind:"agent", sticky:true };
  Moments.now = ask;
  progress(31);
  expect(Moments.now).toBe(ask);
  Moments.now = null;
  progress(0);
  expect(Moments.now).toMatchObject({label:"Terminal",value:"0%"});
  progress(46);
  progress(null, {window:4});
  expect(Moments.now.value).toBe("46%");
  progress(null);
  expect(Moments.now).toBeNull();
  expect(Moments.queue).toEqual([]);
});
