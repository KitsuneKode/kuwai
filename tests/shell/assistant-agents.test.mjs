import { expect, test } from "bun:test";
import * as A from "../../shell/services/ai/agents.mjs";

const free = { id: "opencode/hy-free", name: "Hy", via: "OpenCode Zen", free: true, images: true };
const paid = { id: "openrouter/big", name: "Big", via: "OpenRouter", free: false, images: true };
const offers = { opencode: { models: [free, paid], model: free.id } };
const both = [{ id: "codex", state: "ready" }, { id: "opencode", state: "ready" }];
const when = () => "Saturday 09:00";

test("only known agents in a known state are believed", () => {
  expect(A.readSurvey('{"agents":[{"id":"codex","state":"ready"},{"id":"codex","state":"??"},{"id":"evil","state":"ready"},{"id":"constructor","state":"ready"},null]}'))
    .toEqual([{ id: "codex", state: "ready" }]);
  for (const bad of ["", "{", "[]", "null", '{"agents":3}']) expect(A.readSurvey(bad)).toEqual([]);
});

test("an offer keeps what the agent said and drops what isn't a model", () => {
  expect(A.readOffer({ models: [{ id: "a" }, { id: "" }, null, { name: "x" }], model: "a" }))
    .toEqual({ models: [{ id: "a", name: "a", via: "", free: false, images: true }], model: "a" });
  expect(A.readOffer(null)).toEqual({ models: [], model: "" });
});

test("it says who answers and where the words go", () => {
  expect(A.whoLine("", null)).toBe("On this computer");
  expect(A.whoLine("codex", null)).toBe("ChatGPT, with your account");
  expect(A.whoLine("opencode", paid)).toBe("OpenRouter, through OpenCode");
  expect(A.whoLine("opencode", free)).toBe("OpenCode");
  expect(A.goesLine("", null)).toContain("leaves this computer");
  expect(A.goesLine("codex", null)).toContain("OpenAI");
  expect(A.goesLine("opencode", paid)).toContain("OpenRouter");
  expect(A.goesLine("opencode", free)).toContain("may learn");
});

test("every failure has words and one thing to do", () => {
  const all = ["signed-out", "limit", "offline", "busy", "missing", "old", "off", "gone", "too-long", "picture", "stopped", "failed", "something new"];
  for (const agent of ["codex", "opencode"]) for (const reason of all) {
    const t = A.trouble(agent, reason, "", 0, when);
    expect(t.title).toMatch(/^[A-Z].*[^.]$/);
    expect(t.detail).toMatch(/^$|^[A-Z].*\.$/);
    expect(["sign-in", "pick", "retry"]).toContain(t.action);
    expect(t.title + t.detail).not.toMatch(/exit|kuwai-|undefined/);
  }
  expect(A.trouble("codex", "limit", "", 5, when).detail).toContain("starts again Saturday 09:00.");
  expect(A.trouble("opencode", "limit", "Free usage limit reached.", 0, when).title).toBe("OpenCode's free answers are used up");
  expect(A.trouble("codex", "failed", " odd \n thing ", 0, when).detail).toBe("odd thing");
  expect(A.trouble("codex", "failed", "x".repeat(900), 0, when).detail.length).toBe(200);
});

test("the limit line follows the fullest window and goes when it has reset", () => {
  expect(A.limitLine([{ used: 12, resetsAt: 9000 }, { used: 88, resetsAt: 9000 }], 1000, when)).toBe("12% of your plan left");
  expect(A.limitLine([{ used: 100, resetsAt: 9000 }], 1000, when)).toBe("Used up until Saturday 09:00");
  expect(A.limitLine([{ used: 100, resetsAt: 9000 }], 9001, when)).toBe("");
  expect(A.limitLine(null, 0, when)).toBe("");
});

test("the picker is calm until you search", () => {
  const rows = A.pickerRows(both, offers, { agent: "", model: "" }, "");
  expect(rows.map(r => [r.kind, r.agent, r.name])).toEqual([["agent", "codex", "ChatGPT"], ["model", "opencode", "Hy"], ["more", "opencode", "1 more model"]]);
  expect(A.pickerRows(both, offers, { agent: "opencode", model: paid.id }, "").map(r => r.id)).toContain(paid.id);
  expect(A.pickerRows(both, offers, { agent: "", model: "" }, "openrouter").map(r => r.name)).toEqual(["Big"]);
  expect(A.pickerRows([{ id: "codex", state: "signed-out" }], {}, { agent: "", model: "" }, "")[0].kind).toBe("sign-in");
  for (const state of ["missing", "old"]) expect(A.pickerRows([{ id: "codex", state }], {}, { agent: "", model: "" }, "")).toEqual([]);
});

test("a chat with words in it asks before they go somewhere new", () => {
  expect(A.movesWords([{}], "", "codex")).toBe(true);
  expect(A.movesWords([{}], "codex", "opencode")).toBe(true);
  expect(A.movesWords([], "", "codex")).toBe(false);
  expect(A.movesWords([{}], "codex", "codex")).toBe(false);
  expect(A.movesWords([{}], "codex", "")).toBe(false);
});
