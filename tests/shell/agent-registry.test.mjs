import { expect, test } from "bun:test";
import { existsSync, mkdirSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { spawnSync } from "node:child_process";
import { tmpdir } from "node:os";
import { join } from "node:path";
import * as R from "../../shell/config/agentRegistry.mjs";
import * as Triage from "../../shell/services/notifTriage.mjs";
import { forgetTold } from "../../shell/services/limits.mjs";
import { rowsOn } from "../../lib/t3usage.mjs";
import { offAgents } from "../../lib/agents_off.mjs";
import { functions } from "../helpers/qml.mjs";

const root = new URL("../../", import.meta.url).pathname;
const read = path => readFileSync(join(root, path), "utf8");
const NAMES = ["claudeAgent", "claudeAgent_2", "Claude Code", "claude_personal", "codex_2nd", "codex-3", "cursor-agent", "agy",
  "provider-instance:grok", "acpRegistry_devin-personal", "acpRegistry-kiro_work", "kiro-cli", "Grok Build", "Muse Code", "droid",
  "Factory", "Windsurf", "newthing", "New Thing", "", "precursor", "pip"];

test("no two agents claim one name, and every icon is a file", () => {
  const seen = new Map();
  for (const a of R.AGENTS) {
    for (const k of new Set([a.id, ...a.aliases, ...a.drivers].map(x => x.toLowerCase()))) {
      expect([k, seen.get(k)]).toEqual([k, undefined]);
      seen.set(k, a.id);
    }
    for (const mark of [a.icon, ...Object.values(a.marks || {})].filter(Boolean))
      expect([mark, existsSync(join(root, `shell/assets/brands/${mark}.svg`))]).toEqual([mark, true]);
    expect(a.color === "" || /^#[0-9a-f]{6}$/.test(a.color)).toBe(true);
  }
});

test("Python and the shell read one list and name an agent alike", () => {
  const py = spawnSync("python3", ["-c", "import json,sys;sys.path.insert(0,sys.argv[1]);import kuwai_agent_registry as r;print(json.dumps([r.AGENTS,[r.agent_id(n) for n in json.loads(sys.argv[2])]]))",
    join(root, "lib"), JSON.stringify(NAMES)], { encoding: "utf8" });
  const [agents, ids] = JSON.parse(py.stdout);
  expect(agents).toEqual(JSON.parse(JSON.stringify(R.AGENTS)));
  expect(ids).toEqual(NAMES.map(R.agentId));
});

test("T3 instances, terminal commands and names find their agent", () => {
  for (const [name, id] of [["claudeAgent_2", "claude"], ["agy", "antigravity"], ["acpRegistry_devin-personal", "devin"], ["kiro-cli", "kiro"],
    ["Grok Build", "grok"], ["Factory", "droid"], ["cursor-agent", "cursor"]]) expect(R.agentId(name)).toBe(id);
  expect(R.agentFor("precursor")).toBe(null);
  expect(R.agentName("newthing")).toBe("Newthing");
});

test("an off agent goes quiet unless it's waiting for you", () => {
  const off = ["devin"];
  for (const stateKey of ["working", "done", "failed", "limited", "woke", "idle"])
    expect(R.sessionOff(off, { stateKey, agent: "devin" })).toBe(true);
  for (const stateKey of ["approval", "question", "request", "waiting"])
    expect(R.sessionOff(off, { stateKey, agent: "devin" })).toBe(false);
  expect(R.threadOff(off, { status: "running", provider: "acpRegistry_devin" })).toBe(true);
  expect(R.threadOff(off, { status: "waiting", provider: "acpRegistry_devin" })).toBe(false);
  expect(R.paneOff(off, { agent: "devin", state: "working" })).toBe(true);
  expect(R.paneOff(off, { agent: "devin", state: "waiting" })).toBe(false);
  expect(R.eventOff(off, { agent: "devin", severity: "info" })).toBe(true);
  expect(R.eventOff(off, { agent: "devin", severity: "needs-you" })).toBe(false);
  expect(R.sessionOff(off, { stateKey: "working", agent: "claude" })).toBe(false);
});

test("one account off leaves the agent's others", () => {
  const off = ["instance:claudeAgent_2"];
  expect(R.sessionOff(off, { stateKey: "working", agent: "claude", t3: { provider: "claudeAgent_2" } })).toBe(true);
  expect(R.sessionOff(off, { stateKey: "working", agent: "claude", t3: { provider: "claudeAgent" } })).toBe(false);
  expect(R.sessionOff(off, { stateKey: "working", agent: "claude" })).toBe(false);
  const providers = [{ driver: "claude", accounts: [{ key: "a", refs: ["instance:claudeAgent"] }, { key: "b", refs: ["instance:claudeAgent_2"] }] },
    { driver: "codex", accounts: [{ key: "c", refs: ["instance:codex", "instance:claudeAgent_2"] }, { key: "d", refs: [] }] }];
  expect(R.providersOn(providers, off).map(p => p.accounts.map(a => a.key))).toEqual([["a"], ["c", "d"]]);
  expect(R.providersOn(providers, [])).toBe(providers);
  expect(R.providersOn(providers, ["claude"]).map(p => p.driver)).toEqual(["codex"]);
  expect(R.providersOn(providers, ["instance:claudeAgent", "instance:claudeAgent_2"]).map(p => p.driver)).toEqual(["codex"]);
});

test("an instance under another name follows its own agent", () => {
  expect(R.instanceOff(["claude"], "work-account", "claudeAgent")).toBe(true);
  expect(R.instanceOff(["devin"], "acpRegistry_devin-personal", "acpRegistry")).toBe(true);
  expect(R.instanceOff(["claude"], "codex", "codex")).toBe(false);
});

test("counts leave out only what is hidden", () => {
  const by = { claudeAgent: { running: 2, finished: 1 }, codex: { running: 3 }, "": { running: 1 } };
  expect(R.hiddenCounts(by, ["claude"])).toEqual({ running: 2, finished: 1 });
  expect(R.hiddenCounts(by, [])).toEqual({ running: 0, finished: 0 });
  expect(R.hiddenCounts(null, ["claude"])).toEqual({ running: 0, finished: 0 });
});

test("spend rows of an off agent or account are left out", () => {
  const rows = [{ inst: "claudeAgent", driver: "claudeAgent" }, { inst: "claudeAgent_2", driver: "claudeAgent" }, { inst: "codex", driver: "codex" }];
  expect(rowsOn(rows, ["claude"]).map(r => r.inst)).toEqual(["codex"]);
  expect(rowsOn(rows, ["instance:claudeAgent_2"]).map(r => r.inst)).toEqual(["claudeAgent", "codex"]);
});

test("a switch adds and takes away one name, and junk in the setting is ignored", () => {
  expect(R.withRef(["pi"], "devin", false)).toEqual(["pi", "devin"]);
  expect(R.withRef(["pi", "devin"], "devin", true)).toEqual(["pi"]);
  expect(R.withRef(["pi"], "pi", false)).toEqual(["pi"]);
  expect(R.cleanOff(["pi", "pi", "", null, "a b", "x,y", "$(id)", "instance:codex_2"])).toEqual(["pi", "instance:codex_2"]);
  expect(R.cleanOff("pi")).toEqual([]);
});

test("Settings lists what is here, what T3 Code has and what is off, one switch each", () => {
  const instances = [{ id: "claudeAgent", driver: "claudeAgent", name: "Work" }, { id: "claudeAgent_2", driver: "claudeAgent", name: "Work" }, { id: "codex", driver: "codex" }];
  const providers = [{ driver: "devin", accounts: [{ name: "Devin", refs: ["devin:1"], direct: true }] }];
  const rows = R.settingsRows(["codex", "fx"], instances, providers, ["fx", "instance:claudeAgent_2", "devin:2", "goose"]);
  expect(rows.map(r => [r.id, r.on])).toEqual([["codex", true], ["claude", true], ["devin", true], ["fx", false], ["goose", false]]);
  expect(rows[1].accounts).toEqual([{ ref: "instance:claudeAgent", name: "Work", on: true, direct: false }, { ref: "instance:claudeAgent_2", name: "Work 2", on: false, direct: false }]);
  expect(rows[2].accounts.map(a => [a.ref, a.on])).toEqual([["devin:1", true], ["devin:2", false]]);
  expect(rows[0].accounts).toEqual([]);
  expect(R.settingsRows([], [], [], [])).toEqual([]);
});

test("turning an agent off never announces that its limit reset", () => {
  const told = { "devin:a:weekly": { exhausted: true }, "lapse:devin:a:weekly": 1, "codex:b:5h": { exhausted: true } };
  expect(forgetTold(told, ["devin:a:weekly"])).toEqual({ "codex:b:5h": { exhausted: true } });
});

test("a notification is muted only when its agent is off and it asks nothing", () => {
  const T3Code = { everyItem: [{ title: "Port it", provider: "codex" }, { title: "Same", provider: "codex" }, { title: "Same", provider: "claudeAgent" }] };
  const kinds = { done: "agent-done", ask: "agent-needs", fail: "agent-error" };
  const mutes = (off, n, a) => functions("shell/services/AgentPrefs.qml", ["mutes"],
    { off, R, T3Code, Triage: { kindOf: x => kinds[x.k] || "other" } }).mutes(n, a);
  expect(mutes(["codex"], {}, { k: "done", app: "Codex", title: "" })).toBe(true);
  expect(mutes(["codex"], {}, { k: "ask", app: "Codex", title: "" })).toBe(false);
  expect(mutes(["codex"], {}, { k: "other", app: "Codex", title: "" })).toBe(false);
  expect(mutes(["codex"], {}, { k: "done", app: "T3 Code", title: "Port it" })).toBe(true);
  expect(mutes(["codex"], {}, { k: "done", app: "T3 Code", title: "Same" })).toBe(false);
  expect(mutes(["codex"], {}, { k: "done", app: "T3 Code", title: "Unknown" })).toBe(false);
  expect(mutes(["codex"], { hints: { "x-kuwai-agent-limit": 1, "x-kuwai-driver": "codex" } }, { app: "kuwai", title: "" })).toBe(true);
  expect(mutes([], { hints: { "x-kuwai-driver": "codex" } }, { k: "done", app: "Codex", title: "" })).toBe(false);
  expect(typeof Triage.kindOf).toBe("function");
});

test("helpers take the list from the shell, else from the settings file", () => {
  const home = mkdtempSync(join(tmpdir(), "off-"));
  try {
    expect(offAgents([], { HOME: home })).toEqual([]);
    mkdirSync(join(home, ".config/kuwai"), { recursive: true });
    writeFileSync(join(home, ".config/kuwai/settings.json"), JSON.stringify({ agentsHidden: ["pi", "bad name"] }));
    expect(offAgents([], { HOME: home })).toEqual(["pi"]);
    expect(offAgents(["--off="], { HOME: home })).toEqual([]);
    expect(offAgents(["7d", "--off=devin,instance:codex_2"], { HOME: home })).toEqual(["devin", "instance:codex_2"]);
  } finally { rmSync(home, { recursive: true }); }
});

test("each surface reads through the one filter, and work by an off agent still keeps the machine awake", () => {
  const wired = [["Agents.qml", "AgentPrefs.sessions(everySession)"], ["T3Code.qml", "AgentPrefs.threads(everyItem)"], ["Kittymux.qml", "AgentPrefs.panes(everyPane)"],
    ["Kittymux.qml", "AgentPrefs.events("], ["Providers.qml", "AgentPrefs.instances(every)"], ["Limits.qml", "AgentPrefs.providers("],
    ["Limits.qml", "AgentPrefs.offArg"], ["Spend.qml", "AgentPrefs.offArg"], ["Notifs.qml", "AgentPrefs.mutes(n, a)"],
    ["Caffeine.qml", "Agents.everySession"], ["Caffeine.qml", "T3Code.atWork"]];
  for (const [file, use] of wired) expect([file, use, read("shell/services/" + file).includes(use)]).toEqual([file, use, true]);
  expect(read("shell/modules/island/SpendView.qml")).toContain("AgentPrefs.offArg");
});

test("the filter waits on no service that itself waits on the filter", () => {
  const bound = read("shell/services/AgentPrefs.qml").split("\n").filter(l => /readonly property/.test(l)).join("\n");
  expect(bound).not.toMatch(/\b(Limits|Providers|T3Code|Kittymux|Agents|Notifs)\./);
});
