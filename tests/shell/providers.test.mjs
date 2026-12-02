import { describe, expect, test } from "bun:test";
import { parse, index, trouble, off, unchecked, label, why, detail, action, line, modelName, vendorOf, monogram, roomFor, distinct } from "../../shell/services/providers.mjs";

const claude = { id: "claudeAgent_2", driver: "claudeAgent", name: "Claude-2", accent: "#eb2575", enabled: true, status: "ready",
  reason: "", auth: "authenticated", plan: "Claude Pro Subscription", models: [["claude-opus-5-5", "Claude Opus 5.5"]] };
const codexOut = { id: "codex_9", driver: "codex", name: "codex-2", accent: "", enabled: true, status: "warning", reason: "Sign in with ChatGPT to use Codex.",
  auth: "unauthenticated", plan: "", models: [] };
const acp = { id: "devin_local", driver: "acpRegistry", name: "Local ACP", accent: "", enabled: true, status: "warning",
  reason: "The ACP agent could not create a test session.", auth: "unknown", plan: "", models: [] };
const ocPending = { id: "oc", driver: "opencode", name: "2", accent: "", enabled: true, status: "warning",
  reason: "OpenCode provider status has not been checked in this session yet.", auth: "unknown", plan: "", models: [] };
const piOff = { id: "pi", driver: "pi", name: "Pi", accent: "", enabled: false, status: "disabled", reason: "Pi is disabled in T3 Code settings.",
  auth: "unknown", plan: "", models: [] };
const notInstalled = { id: "kiro", driver: "kiro", name: "Kiro", accent: "", enabled: true, status: "disabled", reason: "",
  auth: "unknown", plan: "", models: [] };
const codexReady = { id: "codex", driver: "codex", name: "Codex", accent: "", enabled: true, status: "ready", reason: "", auth: "authenticated",
  plan: "", models: [["gpt-6.2-sol", "GPT-6.2-Sol"]] };

const doc = (providers, state = "ok") => JSON.stringify({ state, providers });

describe("the reader's line", () => {
  test("read as given", () => {
    expect(parse(doc([claude, piOff]))).toEqual({ state: "ok", list: [claude, piOff] });
  });
  test("anything else is unavailable, never a guess", () => {
    expect(parse("")).toEqual({ state: "unavailable", list: [] });
    expect(parse("{nope")).toEqual({ state: "unavailable", list: [] });
    expect(parse(JSON.stringify({ state: "great", providers: [] }))).toEqual({ state: "unavailable", list: [] });
    expect(parse(JSON.stringify({ state: "ok" }))).toEqual({ state: "unavailable", list: [] });
    const odd = parse(doc([{ id: "x", status: "sleeping", name: "X" }, { status: "ready" }, null, { id: "y", status: "unavailable", name: "Y" }]));
    expect(odd.list).toEqual([{ id: "x", status: "unavailable" }, { id: "y", status: "unavailable" }]);
  });
  test("a colour that isn't #rrggbb is dropped", () => {
    expect(parse(doc([Object.assign({}, claude, { accent: "red" })])).list[0].accent).toBe("");
  });
  test("indexed by instance", () => {
    expect(index([claude, piOff]).pi).toBe(piOff);
  });
});

describe("health", () => {
  const all = [claude, ocPending, piOff, acp, notInstalled, codexOut, codexReady];
  test("what needs you: signing in first, then other warnings, then one T3 turned off itself", () => {
    expect(trouble(all).map(p => p.id)).toEqual(["codex_9", "devin_local", "kiro"]);
  });
  test("one you turned off is yours, not a problem", () => {
    expect(off(all).map(p => p.id)).toEqual(["pi"]);
    expect(trouble([piOff])).toEqual([]);
  });
  test("not checked yet is not wrong", () => {
    expect(unchecked(all).map(p => p.id)).toEqual(["oc"]);
    expect(trouble([ocPending])).toEqual([]);
  });
  test("the Agents door: who, in words, never the provider's sentence", () => {
    const brand = () => "Codex";
    expect(line([], brand)).toBe("");
    expect(line([codexOut], brand)).toBe("codex-2 is signed out");
    expect(line([notInstalled], brand)).toBe("Kiro is turned off");
    expect(line([acp], brand)).toBe("Local ACP needs you");
    expect(line(trouble(all), brand)).toBe("3 providers need you");
  });
  test("a reason in words, whatever T3 says", () => {
    expect(why(notInstalled)).toBe("Turned off");
    expect(why(codexOut)).toBe("Signed out");
    expect(why(Object.assign({}, codexOut, { reason: "" }))).toBe("Signed out");
    expect(why(Object.assign({}, acp, { reason: "" }))).toBe("Needs attention");
    expect(why(acp)).toBe("Needs attention");
    const grok = { id: "grok", driver: "grok", name: "Grok", status: "warning", reason: "Grok CLI is installed but not logged in. Run `grok login`.", auth: "unknown" };
    expect(why(grok)).toBe("Signed out");
    expect(why(Object.assign({}, grok, { reason: "The grok CLI is not installed." }))).toBe("Not installed");
  });
  test("the setup text stays in the tip, without code marks", () => {
    expect(detail({ id: "g", status: "warning", reason: "Not logged in. Run `grok login`." })).toBe("Not logged in. Run grok login.");
  });
  test("what a row offers", () => {
    expect(action(codexOut)).toBe("Sign in");
    expect(action(acp)).toBe("Open T3 Code");
  });
});

describe("names", () => {
  test("as T3 names the instance; a bare number gets its agent's name", () => {
    expect(label(claude, "Claude")).toBe("Claude-2");
    expect(label(ocPending, "OpenCode")).toBe("OpenCode 2");
    expect(label(Object.assign({}, codexReady, { name: "2nd" }), "Codex")).toBe("Codex 2nd");
    expect(label(null, "Claude")).toBe("Claude");
    expect(label({ id: "x", status: "unavailable" }, "")).toBe("");
  });
  test("a model by the name the instance lists, without the vendor the mark already shows", () => {
    expect(modelName(claude, "claude-opus-5-5")).toBe("Opus 5.5");
    expect(modelName(codexReady, "gpt-6.2-sol")).toBe("GPT-6.2-Sol");
    expect(modelName(claude, "claude-haiku-9")).toBe("");
    expect(modelName(null, "claude-opus-5-5")).toBe("");
  });
});

describe("marks", () => {
  test("whose model it is, for the badge on a harness that runs others' models", () => {
    expect(vendorOf("claude-opus-5-5")).toBe("claude");
    expect(vendorOf("fusion-claude-opus-5-5-high-sidekick-swe-2-high")).toBe("claude");
    expect(vendorOf("gpt-6.2-astra")).toBe("openai");
    expect(vendorOf("fusion-gpt-6-2-sol-high-sidekick-swe-2-medium")).toBe("openai");
    expect(vendorOf("gemini-3.8-flash-high")).toBe("googlegemini");
    expect(vendorOf("grok-4.7")).toBe("grok");
    expect(vendorOf("openrouter/~anthropic/claude-opus-latest")).toBe("claude");
    expect(vendorOf("composer-2.5")).toBe("");
    expect(vendorOf("swe-2-flash-medium")).toBe("");
    expect(vendorOf("")).toBe("");
  });
  test("two letters where there is no mark", () => {
    expect(monogram("Muse Code")).toBe("MC");
    expect(monogram("Pi")).toBe("Pi");
    expect(monogram("fx")).toBe("fx");
    expect(monogram("GLM Agent")).toBe("GA");
    expect(monogram("opencode")).toBe("Op");
    expect(monogram("")).toBe("?");
  });
});

describe("room elsewhere", () => {
  const inst = (id, driver, name, status = "ready", enabled = true) => ({ id, driver, name, status, enabled, accent: "", reason: "", auth: "", plan: "", models: [] });
  const list = [inst("claudeAgent", "claudeAgent", "Claude"), inst("claudeAgent_2", "claudeAgent", "Claude-2"), inst("codex", "codex", "Codex"),
                inst("codex_2", "codex", "Codex-2"), inst("pi", "pi", "Pi", "disabled", false), inst("grok", "grok", "Grok")];
  const acct = (name, ...used) => ({ name, windows: used.map(u => ({ used: u })) });
  test("the same tool first, when it has room", () => {
    expect(roomFor(list, [acct("Claude", 100, 40), acct("Claude-2", 30, 60), acct("Codex", 5)], "claudeAgent").id).toBe("claudeAgent_2");
  });
  test("else the one with most room", () => {
    expect(roomFor(list, [acct("Claude", 100), acct("Claude-2", 100, 10), acct("Codex", 70), acct("Codex-2", 20)], "claudeAgent").id).toBe("codex_2");
  });
  test("one Limits doesn't report, or a disabled one, isn't offered", () => {
    expect(roomFor(list, [acct("Claude", 100)], "claudeAgent")).toBe(null);
    expect(roomFor(list, [acct("Pi", 0)], "claudeAgent")).toBe(null);
    expect(roomFor([], [], "x")).toBe(null);
  });
});

describe("what the owner's T3 really reports", () => {
  const raw = JSON.stringify({ state: "ok", providers: [
    { id: "kiro_2", driver: "kiro", name: "Kiro-2", status: "ready", enabled: true, auth: "authenticated" },
    { id: "kiro2", driver: "kiro", name: "Kiro 2", status: "error", enabled: true, auth: "unauthenticated" },
    { id: "codex_2", driver: "codex", name: "Codex-2", status: "ready", enabled: true, auth: "authenticated" },
    { id: "codex_20219caf", driver: "codex", name: "codex-2", status: "warning", enabled: true, auth: "unauthenticated" },
    { id: "acp-model-options-104ecb4e", driver: null, name: null, status: "unavailable" },
    { id: "codex-local-probe", status: "unavailable" },
    { id: "gone", driver: "codex", name: "Old", status: "unavailable" },
  ] });

  test("T3's own probes are not counted as providers whose status is unavailable", () => {
    const list = parse(raw).list;
    expect(list.map(p => p.id)).not.toContain("codex-local-probe");
    expect(list.map(p => p.id)).not.toContain("acp-model-options-104ecb4e");
    expect(list.filter(p => p.status === "unavailable").map(p => p.id)).toEqual(["gone"]);
  });

  test("look-alike names are told apart by id; a unique name stays as it is", () => {
    const list = parse(raw).list;
    const names = list.map(p => label(p, ""));
    expect(distinct("Kiro 2", "kiro2", names)).toBe("Kiro 2 (kiro2)");
    expect(distinct("Kiro-2", "kiro_2", names)).toBe("Kiro-2 (kiro_2)");
    expect(distinct("Old", "gone", names)).toBe("Old");
    expect(line([trouble(list)[0]], () => "", names)).toBe("codex-2 (codex_20219caf) is signed out");
    expect(line(trouble(list), () => "", names)).toBe("2 providers need you");
  });
});
