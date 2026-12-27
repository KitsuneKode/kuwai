import { test, expect } from "bun:test";
import { arrange, unread, change, restore, runKey, lastWords, plain, evidence, paneResults, requests } from "../../shell/services/finished.mjs";
import { sessions } from "../../shell/services/agents.mjs";

const run = (id, at = "2099-01-01") => sessions([], [{ thread: "work", status: "completed", at, run: id }])[0];

test("reading the list is inert, Done survives restart, Undo changes only this run", () => {
    const a = run("one"), b = run("two");
    const done = restore(JSON.stringify(change([], runKey(a), true)));
    expect(unread([a, b], done)).toEqual([b]);
    expect(unread([a, b], done)).toEqual([b]);
    expect(unread([run("one", "2001-01-01")], done)).toEqual([]);
    expect(unread([run("two", "1999-12-31")], done)).toHaveLength(1);
    expect(unread([], done)).toEqual([]);
    expect(unread([a], change(done, runKey(a), false))).toEqual([a]);
    expect(restore("broken")).toEqual([]);
    expect(restore(JSON.stringify(Array.from({ length: 600 }, (_, i) => String(i))))).toHaveLength(512);
});

test("all finished runs stay reachable, working folds and regrouping keeps the order", () => {
    const rows = Array.from({ length: 40 }, (_, i) => ({ ...run(i+1), project: i % 2 ? "Office" : "Lab" }));
    const work = [1,2,3].map(id => ({ key: id, state: "working", project: "Lab" }));
    const ask = { state: "needs", project: "Office" };
    const all = [...work, ...rows, ask, { state: "idle" }];
    const sorted = arrange(all, false, []);
    expect(sorted[0].section).toBe("Needs you");
    expect(sorted.filter(i => i.section === "Finished")).toHaveLength(40);
    expect(sorted.at(-1).fold).toBe(true);
    expect(arrange(all, true, ["Lab"]).slice(-3).map(i => i.key)).toEqual([1,2,3]);
    expect(arrange(all, true, [])[21].project).toBe("Lab");
    expect(arrange(work.slice(0,2), false, [])).toHaveLength(2);
});

test("requests stay distinct after session reconciliation", () => {
    const asks = [1,2,3].map(id => ({ thread: "a", askId: id, status: "waiting", ask: "question", question: "Prompt " + id }));
    const rows = requests(sessions([], asks), asks);
    expect(new Set(rows.map(r => r.key)).size).toBe(3);
    expect(rows.map(r => r.question)).toEqual(asks.map(a => a.question));
});

test("a kitty event uses exact pane identity and leaves on native read", () => {
    const pane = { key: "w5.1", pid: 5, w: "1", state: "done" };
    const event = { kind: "done", pid: 5, w: 1, status: "unread", id: "x" };
    expect(paneResults([pane], [{...event,w:2}, event])[0].event).toBe("x");
    expect(paneResults([pane], [{...event,status:"read"}])).toEqual([]);
});

test("plain bounded content, bidirectional titles, no test inference from prose", () => {
    expect(plain("שלום \u202e" + "a".repeat(20000), 180)).toStartWith("שלום ");
    expect(plain("a".repeat(20000), 180)).toHaveLength(180);
    expect(lastWords("Early. This changed. <b>All done!</b>")).toBe("This changed. <b>All done!</b>");
    expect(lastWords("x".repeat(10000))).toHaveLength(240);
    expect(evidence({reply:"All tests passed."})).toBe("");
    expect(evidence({files:{count:2,additions:6,deletions:3},testExit:1})).toBe("2 files  +6 −3 · Test command failed");
    expect(evidence({testExit:0})).toBe("Test command passed");
});
