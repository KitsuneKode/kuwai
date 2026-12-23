import { describe, expect, test } from "bun:test";
import { headline, headlineOf, sessions, withResets, limitedItems, failedOf, stackList, target, merge, until, t3Agent, stateGlyph, stackMarks, providerId, warm, backAt, doneSince } from "../../shell/services/agents.mjs";

const now = Date.parse("2026-11-22T12:00:00Z");
const pane = (o) => Object.assign({ key: "p", agent: "claude", state: "working", working: true, since: 0 }, o);
const thread = (o) => Object.assign({ thread: "t", provider: "codex", status: "running", at: "2026-11-22T11:00:00Z" }, o);
const desktop = (o) => Object.assign({ id: "cur-1", agent: "cursor", state: "working", title: "Refactor", window_class: "^(cursor|Cursor)$", since: now / 1000 - 30 }, o);

describe("one capsule says the one thing that matters most", () => {
  test("nothing going on: nothing to say", () => {
    expect(headline([], [], 0, 0, now)).toMatchObject({ word: "", tone: "", working: 0, done: 0, limited: 0 });
  });
  test("only working: no word, counts all three surfaces", () => {
    const h = headline([pane({})], [thread({})], 0, 0, now, [desktop({})], 0);
    expect(h).toMatchObject({ word: "", tone: "working", working: 3, bySource: { t3: 1, tui: 1, desktop: 1 } });
  });
  test("an approval in T3 outranks kitty agents working and carries shield glyph", () => {
    const h = headline([pane({}), pane({ key: "q" })], [thread({ status: "waiting", ask: "approval" })], 0, 0, now);
    expect(h).toMatchObject({ word: "Approval", glyph: stateGlyph("approval"), tone: "attention", count: 1, working: 2 });
  });
  test("two approvals, one from each, say Approval 2", () => {
    const h = headline([pane({ state: "waiting", needs: true, working: false, ask: true })], [thread({ status: "waiting", ask: "approval" })], 0, 0, now);
    expect(h.word).toBe("Approval 2");
    expect(h.glyph).toBe(stateGlyph("approval"));
  });
  test("different asks say Needs you with the count", () => {
    const h = headline([pane({ state: "waiting", needs: true, working: false })], [thread({ status: "waiting", ask: "question" })], 0, 0, now);
    expect(h.word).toBe("Needs you 2");
    expect(h.glyph).toBe(stateGlyph("waiting"));
  });
  test("desktop approval surfaces cleanly with question/approval glyph", () => {
    const h = headline([], [], 0, 0, now, [desktop({ state: "waiting", ask: "approval" })], 0);
    expect(h).toMatchObject({ word: "Approval", glyph: stateGlyph("approval"), tone: "attention", count: 1, bySource: { desktop: 1 } });
  });
  test("a failure outranks working and limits", () => {
    const h = headline([pane({ state: "limited", working: false, limitReset: now / 1000 + 2460 })], [thread({ status: "failed" })], 0, 0, now);
    expect(h).toMatchObject({ word: "Failed", glyph: stateGlyph("failed"), tone: "error", limited: 1 });
  });
  test("limits never hijack active agents on the left and flow to limitedItems", () => {
    const panes = [
      pane({ key: "work", state: "working", working: true }),
      pane({ key: "lim", state: "limited", working: false, limitReset: now / 1000 + 2460 })
    ];
    const h = headline(panes, [thread({ status: "failed", limited: true })], 0, 0, now);
    expect(h).toMatchObject({ word: "", tone: "working", working: 1, limited: 2 });
    const lims = limitedItems(panes, [thread({ status: "failed", limited: true })]);
    expect(lims.length).toBe(2);
    expect(lims[0].reset).toBe((now / 1000 + 2460) * 1000);
  });
  test("agents that are only limited say so, never a finished tick", () => {
    const h = headline([], [thread({ status: "failed", limited: true })], 2, 0, now);
    expect(h).toMatchObject({ word: "Limited", tone: "limited", stateKey: "limited", working: 0, limited: 1, glyph: stateGlyph("limited") });
  });
  test("a T3 thread stopped at a limit says when it is back, from T3's own reset time", () => {
    const h = headline([], [thread({ status: "failed", limited: true, resetAt: new Date(now + 600000).toISOString() })], 0, 0, now);
    expect(h).toMatchObject({ word: "Limited", tone: "limited", reset: now + 600000 });
    expect("Limited · back in " + until(h.reset, now)).toBe("Limited · back in 10m");
    const lims = limitedItems([], [thread({ status: "failed", limited: true, resetAt: new Date(now + 600000).toISOString() })]);
    expect(lims[0].reset).toBe(now + 600000);
  });
  test("a T3 limit without a time takes its provider's soonest reset; none known stays plain", () => {
    const w = (driver, level, resetsAt) => ({ provider: { driver }, level, window: { resetsAt } });
    const list = sessions([], [thread({ status: "failed", limited: true, resetAt: "" })]);
    expect(headlineOf(list, 0, 0).reset).toBe(0);
    const windows = [w("codex", "exhausted", now + 1500000), w("codex", "exhausted", now + 900000), w("claude", "exhausted", now + 60000)];
    const h = headlineOf(withResets(list, windows, now), 0, 0);
    expect(h.reset).toBe(now + 900000);
    expect(until(h.reset, now)).toBe("15m");
    expect(headlineOf(withResets(list, [w("claude", "exhausted", now + 60000)], now), 0, 0).reset).toBe(0);
  });
  test("a reset T3 gave wins over the provider's; a passed one is replaced; others are untouched", () => {
    const w = (driver, resetsAt) => ({ provider: { driver }, level: "exhausted", window: { resetsAt } });
    const told = sessions([], [thread({ status: "failed", limited: true, resetAt: new Date(now + 600000).toISOString() })]);
    expect(withResets(told, [w("codex", now + 900000)], now)[0].reset).toBe(now + 600000);
    const stale = sessions([], [thread({ status: "failed", limited: true, resetAt: new Date(now - 60000).toISOString() })]);
    expect(withResets(stale, [w("codex", now + 900000)], now)[0].reset).toBe(now + 900000);
    const working = sessions([], [thread({})]);
    expect(withResets(working, [w("codex", now + 900000)], now)[0]).toBe(working[0]);
    expect(withResets(told, [], now)).toBe(told);
  });
  test("a thread that merely failed carries no reset", () => {
    expect(sessions([], [thread({ status: "failed", resetAt: new Date(now + 600000).toISOString() })])[0].reset).toBe(0);
  });
  test("working still leads over a limit", () => {
    const h = headline([], [thread({ status: "failed", limited: true }), thread({ thread: "b", status: "running" })], 0, 0, now);
    expect(h.tone).toBe("working");
  });
  test("finished and unseen counts all surfaces", () => {
    expect(headline([], [], 2, 3, now, [], 1)).toMatchObject({ tone: "done", done: 6, glyph: stateGlyph("done") });
  });
});

describe("go to what needs me", () => {
  test("the one that has waited longest", () => {
    const t = target([pane({ key: "late", state: "waiting", needs: true, working: false, since: now / 1000 - 60 })],
      [thread({ thread: "early", status: "waiting", ask: "approval", at: "2026-11-22T11:00:00Z" })]);
    expect(t).toMatchObject({ src: "t3", thread: "early" });
  });
  test("desktop agent needing approval is jumpable", () => {
    const t = target([], [], [desktop({ id: "dev-1", agent: "devin", state: "waiting", ask: "approval", window_class: "^(devin|Devin)$" })]);
    expect(t).toMatchObject({ src: "desktop", agent: "devin", windowClass: "^(devin|Devin)$", desktopId: "dev-1" });
  });
  test("a kitty pane carries its event and action", () => {
    const t = target([pane({ state: "waiting", needs: true, working: false, event: "e1", action: { w: 3 } })], []);
    expect(t).toMatchObject({ src: "kitty", event: "e1", action: { w: 3 } });
  });
  test("working and limited agents are never the jump target", () => {
    expect(target([pane({}), pane({ key: "l", state: "limited", working: false })], [thread({})])).toBeNull();
  });
  test("a failure is, when nothing asks", () => {
    expect(target([pane({ state: "error", working: false })], [])).toMatchObject({ src: "kitty", word: "Failed" });
  });
  test("idle and done ones are left out of the merged list", () => {
    expect(merge([pane({ state: "idle", working: false })], [thread({ status: "completed" })], [desktop({ state: "done" })])).toEqual([]);
  });
});

describe("small readings", () => {
  test("until", () => {
    expect(until(now + 125 * 60000, now)).toBe("2h 5m");
    expect(until(now + 60 * 60000, now)).toBe("1h");
    expect(until(now - 1, now)).toBe("");
  });
  test("T3 providers as kittymux's marks", () => {
    expect(t3Agent("claudeAgent")).toBe("claude");
    expect(t3Agent("codex_2")).toBe("codex");
    expect(t3Agent("devin")).toBe("devin");
    expect(t3Agent("newthing")).toBe("newthing");
    expect(t3Agent("codex_2nd")).toBe("codex");
    expect(t3Agent("codex_20219caf-90a9-4531-a5b1-4fc5b519dae7")).toBe("codex");
    expect(t3Agent("devin_local")).toBe("devin");
    expect(t3Agent("kiro")).toBe("kiro");
  });
});

describe("the capsule's marks", () => {
  test("each provider once, counted, the one that needs you first", () => {
    const r = stackMarks([
      { agent: "claude" }, { agent: "codex" }, { agent: "claude" },
      { agent: "antigravity", needs: true }, { agent: "claude" }
    ], 3);
    expect(r.marks).toEqual([
      { agent: "antigravity", count: 1, needs: true },
      { agent: "claude", count: 3, needs: false },
      { agent: "codex", count: 1, needs: false }
    ]);
    expect(r.more).toBe(0);
  });

  test("past the cap, a count of the rest", () => {
    const r = stackMarks(["a", "b", "c", "d", "e"].map(agent => ({ agent })), 3);
    expect(r.marks.map(m => m.agent)).toEqual(["a", "b", "c"]);
    expect(r.more).toBe(2);
    expect(stackMarks([], 3)).toEqual({ marks: [], more: 0 });
  });

  test("failed agents keep their provider and T3 badge; one provider is one mark", () => {
    const list = sessions(
      [pane({ key: "w1.1", agent: "kiro", title: "Build UI", state: "working", working: true })],
      [thread({ thread: "th-ag", provider: "provider-instance:antigravity_2", title: "Design pass", status: "failed" })],
      []
    );
    const work = stackList(list, "work");
    const err = stackList(list, "error");
    expect(work.map(x => [x.agent, x.src])).toEqual([["kiro", "kitty"]]);
    expect(err.map(x => [x.agent, x.src, x.failed, x.where])).toEqual([["antigravity", "t3", true, "T3"]]);
    expect(failedOf(list).map(x => [x.agent, x.src])).toEqual([["antigravity", "t3"]]);
    expect(stackMarks(err, 3).marks).toEqual([
      { agent: "antigravity", count: 1, needs: false, t3: true, failed: true }
    ]);
    expect(stackMarks([{ agent: "antigravity", src: "kitty" }, { agent: "antigravity", src: "t3" }], 3).marks).toEqual([
      { agent: "antigravity", count: 2, needs: false }
    ]);
    expect(stackMarks([{ agent: "antigravity", src: "t3" }, { agent: "antigravity", src: "t3" }], 3).marks).toEqual([
      { agent: "antigravity", count: 2, needs: false, t3: true }
    ]);
  });

  test("failed hook sharing a working kitty pane keeps the failing agent identity", () => {
    const list = sessions(
      [pane({ key: "w100.7", agent: "kiro", title: "shell", state: "working", working: true })],
      [],
      [{ id: "h1", agent: "codex", state: "failed", title: "Build failed", pane: "w100.7", since: 50 }]
    );
    const err = stackList(list, "error");
    expect(err.length).toBe(1);
    expect(err[0].agent).toBe("codex");
    expect(err[0].title).toBe("Build failed");
    expect(failedOf(list).map(x => x.key)).toEqual(err.map(x => x.key));
  });
});

test("T3's provider instances read as their agent", () => {
  expect(t3Agent("claudeAgent_2")).toBe("claude");
  expect(t3Agent("devin_personal")).toBe("devin");
  expect(t3Agent("acpRegistry_devin")).toBe("devin");
  expect(t3Agent("codex_2")).toBe("codex");
});

describe('one provider id whichever source names it', () => {
    test('kittymux and T3 names meet', () => {
        expect(providerId('agy')).toBe('antigravity');
        expect(providerId('antigravity')).toBe('antigravity');
        expect(providerId('cursor-agent')).toBe('cursor');
        expect(providerId('claudeAgent')).toBe('claude');
        expect(providerId('acpRegistry_devin')).toBe('devin');
        expect(providerId('Codex')).toBe('codex');
    });
});

describe("rows say more, quietly", () => {
  const now = Date.parse("2026-11-26T12:00:00.000Z");
  test("an idle thread whose prompt cache still holds", () => {
    expect(warm("2026-11-26T12:03:10.000Z", now)).toBe("Cache warm 3 min");
    expect(warm("2026-11-26T12:00:20.000Z", now)).toBe("Cache warm 1 min");
    expect(warm("2026-11-26T11:59:00.000Z", now)).toBe("");
    expect(warm("", now)).toBe("");
    expect(warm(undefined, now)).toBe("");
  });
  test("a limited thread is back when its provider's soonest spent window resets", () => {
    const w = (driver, level, resetsAt) => ({ provider: { driver }, level, window: { resetsAt } });
    const windows = [w("claude", "exhausted", now + 7200000), w("claude", "exhausted", now + 3600000), w("claude", "ok", now + 60000),
                     w("codex", "exhausted", now + 600000), w("claude", "exhausted", now - 1000)];
    expect(backAt(windows, "claude", now)).toBe(now + 3600000);
    expect(backAt(windows, providerId("claudeAgent_2"), now)).toBe(now + 3600000);
    expect(backAt(windows, "grok", now)).toBe(0);
    expect(backAt(null, "claude", now)).toBe(0);
  });
});

describe("the ✓ counts until you've looked", () => {
  const looked = Date.parse("2026-11-26T12:00:00.000Z");
  test("only what finished after you last opened the Agents panel", () => {
    expect(doneSince([looked - 60000, looked + 60000, looked + 120000], looked)).toBe(2);
    expect(doneSince([looked / 1000 + 30, looked / 1000 - 30], looked)).toBe(1);
  });
  test("never looked: everything counts, an unknown time too", () => {
    expect(doneSince([0, looked], 0)).toBe(2);
  });
  test("an unknown time doesn't keep the ✓ once you've looked", () => {
    expect(doneSince([0, 0], looked)).toBe(0);
    expect(doneSince([], looked)).toBe(0);
  });
});

test("credit exhaustion and numbered accounts never borrow another account's reset", () => {
    const w = [{provider:{driver:"codex"},level:"exhausted",window:{resetsAt:now+100000}}];
    const timed = {status:"failed",limited:true,provider:"codex_6"};
    const credits = thread({status:"failed",limited:true,workspaceCredits:true,resetAt:new Date(now+60000).toISOString()});
    const rows = i => withResets(sessions([], [i]), w, now)[0];
    expect(rows(credits)).toMatchObject({word:"Out of credits", reset:0});
    expect(rows(thread(timed)).reset).toBe(0);
    expect(rows(thread({...timed,resetAt:new Date(now+60000).toISOString()})).reset).toBe(now+60000);
});

test("only one eligible release per idle installation, across aliases", async () => {
  const { availableUpdates } = await import("../../shell/services/agents.mjs");
  const rows = [{ id: "grok", ids: ["grok", "cursor"], latest: "2.1.0", ready: true, busy: false }];
  expect(availableUpdates(rows, [], {})).toEqual(rows);
  expect(availableUpdates(rows, [], { grok: "2.1.0" })).toEqual([]);
  expect(availableUpdates(rows, sessions([], [thread({ provider: "cursor" })]), {})).toEqual([]);
  expect(availableUpdates([{...rows[0], busy: true}], [], {})).toEqual([]);
});

test("one transition across a terminal, hook, and repeated reports", async () => {
  const { transitions, terminalAddress } = await import("../../shell/services/agents.mjs");
  const items = sessions([pane({ key: "w1.1", state: "working" })], [], [desktop({ pane: "w1.1", state: "waiting" })]);
  const first = transitions({}, items, 0);
  expect(first.next.map(x => x.key)).toEqual(["pane:w1.1"]);
  expect(transitions(first.current, items, 0).next).toEqual([]);
  const windows = [{ pid: 42, address: "0x1", class: "term" }, { pid: 9, address: "0x2", class: "term" }];
  expect(terminalAddress(windows, [2,9], [])).toBe("0x2");
  expect(terminalAddress(windows, [], ["term"])).toBe("");
  expect(terminalAddress(windows, [11], ["term"])).toBe("");
});

test("fleet identity, exact remaining context and unambiguous quota", async () => {
  const { locationOf, fleetHint } = await import("../../shell/services/agents.mjs");
  const item = sessions([], [thread({ project: "app", branch: "next", worktree: "/home/user/tmp/blue" })])[0];
  const windows = [{ provider: {driver: "codex"}, account: {key: "bob"}, used: .7 }];
  const location = locationOf(item, windows, now);
  expect(location).toMatchObject({ place: "app · next · blue", quota: 30 });
  expect(fleetHint({location, win: 1200, ctx: 250})).toContain("950 context tokens left");
  expect(locationOf(item, [...windows, {...windows[0], account: {key: "ann"}}], now).quota).toBeNull();
});

test("one voice per event: kittymux for its panes, T3 for its threads, kuwai for the rest", async () => {
  const { oursToSay } = await import("../../shell/services/agents.mjs");
  const ask = desktop({ state: "waiting", ask: "approval" });
  const [alone] = sessions([], [], [ask]);
  const [inPane] = sessions([pane({ key: "w1.1", state: "working" })], [], [desktop({ pane: "w1.1", state: "waiting" })]);
  const [inThread] = sessions([], [thread({ thread: "t" })], []);
  expect([alone, inPane, inThread].map(x => oursToSay(x, false))).toEqual([true, false, false]);
  expect(oursToSay(alone, true)).toBe(false);
  for (const state of ["done", "limited", "failed"])
    expect(oursToSay(sessions([], [], [desktop({ state })])[0], true)).toBe(state === "failed");
});

test("an ask answered in the pane is over even when its hook hasn't said so", () => {
  const at = (state, since, hookSince) => sessions([pane({ key: "w1.1", state, working: state === "working", since })], [], [desktop({ pane: "w1.1", state: "waiting", since: hookSince })])[0].state;
  expect(at("working", 100, 200)).toBe("needs");
  expect(at("working", 300, 200)).toBe("working");
  expect(at("done", 300, 200)).toBe("done");
  expect(at("idle", 300, 200)).toBe("needs");
});
