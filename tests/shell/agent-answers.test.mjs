import { expect, test } from "bun:test";
import * as L from "../../shell/services/agentAnswers.mjs";
import * as Ap from "../../shell/services/approvals.mjs";
import { sessions } from "../../shell/services/agents.mjs";

const id = n => String(n).repeat(32).slice(0, 32);
const ask = (n, more) => Object.assign({ id: id(n), sid: "claude-s" + n, agent: "claude", tool: "Bash", kind: "command", what: "make test", cwd: "/p", project: "p", title: "",
    pane: "", hold: false, cut: false, waits: true, ancestors: [30, 20, 10], since: 1000 + n, until: 1045 + n }, more);
const say = (...asks) => JSON.stringify({ event: "asks", asks });
const done = (n, ok, choice, why = "") => JSON.stringify({ event: "done", id: id(n), ok, choice, why });
const open = { away: false, on: ["claude"], off: false, elsewhere: false, seen: "behind" };
const held = (...asks) => L.settle(L.heard(L.NONE, say(...asks)), () => open).state;

test("a question is held only when every reason to leave it to the agent is absent", () => {
    expect(L.verdict(ask(1), open)).toBe("hold");
    for (const no of [{ away: true }, { on: [] }, { on: ["codex"] }, { off: true }, { elsewhere: true }, { seen: "front" }, { seen: "unknown" }])
        expect(L.verdict(ask(1), { ...open, ...no })).toBe("pass");
    const beside = ask(1, { waits: false });
    expect(L.verdict(beside, { ...open, seen: "unknown" })).toBe("hold");
    expect(L.verdict(beside, { ...open, seen: "front" })).toBe("pass");
});

test("its own window is known by its process, and any window of a shared terminal counts", () => {
    const windows = [{ pid: 20, address: "0xa" }, { pid: 20, address: "b" }, { pid: 99, address: "c" }];
    expect(L.seenIn(windows, [30, 20, 10], "a")).toBe("front");
    expect(L.seenIn(windows, [30, 20, 10], "0xb")).toBe("front");
    expect(L.seenIn(windows, [30, 20, 10], "c")).toBe("behind");
    expect(L.seenIn(windows, [30, 20, 10], "")).toBe("behind");
    expect(L.seenIn(windows, [30, 31], "a")).toBe("unknown");
    expect(L.seenIn([], [], "a")).toBe("unknown");
});

test("each question is told to the helper once, and let go when you go to its window", () => {
    const s = L.heard(L.NONE, say(ask(1), ask(2)));
    const first = L.settle(s, () => open);
    expect(first.say).toEqual([{ do: "hold", id: id(1) }, { do: "hold", id: id(2) }]);
    const again = L.settle(L.heard(first.state, say(ask(1), ask(2))), () => open);
    expect(again.say).toEqual([]);
    const gone = L.settle(again.state, a => ({ ...open, seen: a.id === id(1) ? "front" : "behind" }));
    expect(gone.say).toEqual([{ do: "pass", id: id(1) }]);
    expect(gone.state.asks.map(a => a.id)).toEqual([id(2)]);
    expect(L.answered(gone.state, id(1), "allow", "make test").say).toBe(null);
});

test("an answer goes out once, for a held question, with the words that were shown", () => {
    const s = held(ask(1), ask(2));
    expect(L.answered(L.heard(L.NONE, say(ask(1))), id(1), "allow", "make test").say).toBe(null);
    expect(L.answered(s, id(3), "allow", "make test").say).toBe(null);
    for (const c of ["always", "", "ALLOW", undefined]) expect(L.answered(s, id(1), c, "make test").say).toBe(null);
    const changed = L.answered(s, id(1), "allow", "make tests");
    expect([changed.say, changed.state.answers[id(1)].why]).toEqual([null, "changed"]);
    const one = L.answered(s, id(1), "allow", "make test");
    expect(one.say).toEqual({ do: "answer", id: id(1), choice: "allow", what: "make test" });
    expect(L.answered(one.state, id(1), "deny", "make test").say).toBe(null);
    expect(L.answered(one.state, id(2), "deny", "make test").say.id).toBe(id(2));
});

test("a question too long to show can be refused, never allowed", () => {
    const s = held(ask(1, { cut: true }));
    expect(L.answered(s, id(1), "allow", "make test").say).toBe(null);
    expect(L.answered(s, id(1), "deny", "make test").say.choice).toBe("deny");
});

test("the card says Allowed only when the agent took the answer", () => {
    const busy = L.answered(held(ask(1)), id(1), "allow", "make test").state;
    expect(Ap.stateOf({ answer: busy.answers[id(1)] })).toBe("busy");
    expect(L.heard(busy, done(1, true, "allow")).answers[id(1)]).toEqual({ busy: false, done: "allow", why: "" });
    expect(L.heard(busy, done(1, false, "allow", "gone")).answers[id(1)]).toEqual({ busy: false, done: "", why: "hook" });
    expect(L.heard(busy, done(1, true, "always")).answers[id(1)].done).toBe("");
    expect(L.heard(busy, done(2, true, "allow"))).toBe(busy);
    const quiet = held(ask(1));
    expect(L.heard(quiet, done(1, true, "allow"))).toBe(quiet);
});

test("a helper that ends takes every question with it and nothing counts as answered", () => {
    const busy = L.answered(held(ask(1), ask(2)), id(1), "allow", "make test").state;
    const s = L.lost(busy);
    expect(s.asks).toEqual([]);
    expect(s.answers[id(1)]).toEqual({ busy: false, done: "", why: "hook" });
    expect(L.tidied(s).answers).toEqual({});
    expect(L.tidied(busy).answers[id(1)].busy).toBe(true);
});

test("a line that isn't whole changes nothing, a question that isn't whole is not shown", () => {
    const s = held(ask(1));
    for (const line of ["", "{", "null", "[]", "3", '{"event":"asks"}', '{"event":"done"}', '{"event":"other"}']) expect(L.heard(s, line)).toBe(s);
    const bad = [{ id: "x" }, { sid: "" }, { what: " " }, { what: 3 }, { kind: "ask" }, { hold: 1 }, { cut: undefined }, { waits: "no" }, { ancestors: ["1"] }, { ancestors: null }, { until: 0 }];
    for (const b of bad) expect(L.heard(L.NONE, say(ask(1, b), null)).asks).toEqual([]);
});

test("a yes for one question is never carried over to the next one", () => {
    const s = L.answered(held(ask(1)), id(1), "allow", "make test").state;
    const next = L.settle(L.heard(s, say(ask(2, { sid: "claude-s1" }))), () => open).state;
    expect(next.answers[id(2)]).toBe(undefined);
    expect(L.askFor(next, "claude-s1").id).toBe(id(2));
});

test("only the file kuwai writes says which agents may be answered", () => {
    expect(L.allowedAgents('{"agents":["claude","codex"]}')).toEqual(["claude", "codex"]);
    for (const t of ["", "[]", "null", '{"agents":"claude"}', '{"agents":[1,"../x","A b"]}']) expect(L.allowedAgents(t)).toEqual([]);
});

test("one session is one card, also in a kitty pane that looks busy", () => {
    const feed = [{ id: "claude-s1", agent: "claude", state: "working", title: "Fix it", pane: "w7.2", updated_at: 900, since: 900 }, { id: "other", agent: "codex", state: "done", updated_at: 1 }];
    const rows = L.overlay(feed, held(ask(1, { pane: "w7.2" }), ask(3, { sid: "claude-s1", what: "later" }), ask(2)));
    expect(rows.map(r => [r.id, r.state, r.question])).toEqual([["claude-s1", "waiting", "make test"], ["other", "done", undefined], ["claude-s2", "waiting", "make test"]]);
    expect(rows[0].title).toBe("Fix it");
    const list = sessions([{ key: "w7.2", agent: "claude", state: "working", working: true, since: 5e9 }], [], rows, {});
    expect(list.filter(s => s.state === "needs").length).toBe(2);
    expect(list.find(s => s.key === "pane:w7.2").state).toBe("needs");
    expect(L.overlay(feed, L.NONE)).toBe(feed);
});

test("the exact words of a request are never read as a label", () => {
    const run = what => Ap.parse({ what, kind: "command", exact: true });
    expect(run("Open: ; rm -rf ~")).toMatchObject({ kind: "run", target: "Open: ; rm -rf ~", risky: true });
    expect(run("allow Run: ls?").target).toBe("allow Run: ls?");
    expect(run("ls\nrm -rf ~")).toMatchObject({ target: "ls ⏎ rm -rf ~", risky: true });
    expect(run("ls \u200brm").risky).toBe(true);
    expect(run("ls\u3164").target).toBe("ls\ufffd");
    expect(run("make test").risky).toBe(false);
    const edit = what => Ap.parse({ what, kind: "write", exact: true });
    expect(edit("~/p/a.js")).toMatchObject({ kind: "edit", risky: false });
    for (const f of ["~/.bashrc", "new /etc/x", "delete ~/.ssh/id", "~/a.js\nmove to ~/.config/systemd/user/x", "~/.qwen/settings.json", "~/.kiro/hooks/x.json", "~/.config/opencode/plugins/a.js"])
        expect(edit(f).risky).toBe(true);
    expect(Ap.parse({ what: "x", kind: "odd", exact: true })).toMatchObject({ kind: "ask", risky: true });
    expect(Ap.parse({ prompt: "Read: x; rm -rf ~", kind: "command" })).toMatchObject({ kind: "run", risky: true });
});
