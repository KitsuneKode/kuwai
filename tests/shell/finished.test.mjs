import { test, expect } from "bun:test";
import { familyLine, lastUpdate, visibleKeys, arrange, unread, change, changeAll, clearable, fresh, restore, runKey, lastWords, plain, evidence, paneResults, requests } from "../../shell/services/finished.mjs";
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
    const short = arrange(all, false, []);
    expect(short.filter(i => i.section === "Finished")).toHaveLength(5);
    expect(short.find(i => i.section === "Finished" && i.fold).title).toBe("Show 36 earlier");
    const sorted = arrange(all, false, ["Finished:"]).filter(i => !i.fold || i.section === "Working");
    expect(sorted[0].section).toBe("Needs you");
    expect(sorted.filter(i => i.section === "Finished")).toHaveLength(40);
    expect(sorted.at(-1).fold).toBe(true);
    expect(arrange(all, true, ["Working:Lab", "Finished:Lab"]).slice(-3).map(i => i.key)).toEqual([1,2,3]);
    expect(arrange(all, true, []).filter(i => i.project === "Lab" && !i.fold)).toHaveLength(4);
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

test("the count covers only what finished since the last look, and Clear all can be undone", () => {
    const old = run("old", "2026-01-01T00:00:00Z"), later = run("new", "2026-01-03T00:00:00Z");
    const looked = Date.parse("2026-01-02T00:00:00Z");
    expect(fresh([old, later], looked)).toEqual([later]);
    expect(fresh([old, later], 0)).toHaveLength(2);
    expect(fresh([{ ...later, state: "error" }, { ...later, state: "working" }], looked)).toEqual([]);
    const rows = [old, later].map((s, i) => ({ ...s, runKey: runKey(s), project: i ? "Lab" : "Office" }));
    expect(clearable(rows, false, "")).toHaveLength(2);
    expect(clearable(rows, true, "Lab")).toEqual([runKey(later)]);
    const cleared = changeAll([], clearable(rows, false, ""), true);
    expect(unread([old, later], cleared)).toEqual([]);
    expect(unread([old, later], changeAll(cleared, clearable(rows, false, ""), false))).toHaveLength(2);
});

test("a folded or clipped result stays new until seen or cleared", () => {
    const all = Array.from({length:38}, (_, i) => run(String(i)));
    const seen = all.slice(0,34).map(runKey);
    const freshKeys = new Set(fresh(all, 0, seen).map(runKey));
    expect(freshKeys.size).toBe(4);
    const rows = all.map(s => ({...s, runKey:runKey(s), fresh:freshKeys.has(runKey(s))}));
    expect(arrange(rows, false, []).at(-1).title).toBe("Show 34 more · 4 new");
    const cleared = changeAll([], clearable(rows, false, ""), true);
    expect(cleared).toHaveLength(38);
    expect(fresh(unread(all, cleared), 0, seen)).toHaveLength(0);
    expect(fresh(unread(all, changeAll(cleared, cleared, false)), 0, seen)).toHaveLength(4);
});

test("request identities include the environment and ignore repeated projections", () => {
    const a = {thread:"child", env:"here", askId:"a", status:"waiting", ask:"question"};
    const items = [a, {...a}, {...a, askId:"b", ask:"approval"}, {...a, env:"there"}];
    const rows = requests(sessions([], items), items);
    expect(new Set(rows.map(r => r.key)).size).toBe(3);
    expect(rows).toHaveLength(3);
    expect(rows.map(r=>r.word)).toEqual(["Question","Approval","Question"]);
});

test("only a confirmed terminal child failure lifts its parent, once", () => {
    const root = {thread:"one", status:"running", blocked:true, helpers:[{status:"failed"},{status:"failed"}]};
    expect(sessions([], [root])[0].state).toBe("idle");
    expect(sessions([], [{...root, helperFailed:true}]).map(x=>x.state)).toEqual(["error"]);
    expect(sessions([], [{...root, helperFailed:true, status:"waiting",ask:"question"}])[0].state).toBe("needs");
});

test("only a complete on-screen heading can consume a new result", () => {
    const fixtures = [0, 80, 160, 240].map(y => ({y, heading:48, modelData:{runKey:String(y),fresh:true}}));
    expect(visibleKeys(fixtures, 20, 200)).toEqual(["80"]);
    expect(visibleKeys(fixtures, 0, 240)).toEqual(["0","80","160"]);
    expect(visibleKeys(fixtures, 0, 0)).toEqual([]);
});

test("helpers expand one level at a time, inside their own section", () => {
    const tree = {awaited:"one", blocked:true, helpers:[{thread:"one",title:"Review",status:"running",helpers:[{thread:"sub",title:"Schema",status:"completed"}]},{thread:"two",status:"running"}]};
    const row = {key:"p",state:"working",project:"App",item:tree};
    expect(familyLine(tree)).toBe("Waiting for Review · 1 other working");
    expect(familyLine({...tree, awaited:""})).toBe("2 helpers working");
    expect(lastUpdate("2026-01-01T00:00Z", Date.parse("2026-01-01T00:08Z"))).toBe("Last update 8 min ago");
    expect(lastUpdate("", Date.now())).toBe("");
    expect(arrange([row],false,[])).toHaveLength(1);
    const first = arrange([row],false,["p"]);
    expect(first).toHaveLength(3);
    const deep = arrange([row],false,["p",first[1].key]);
    expect(deep.map(r=>r.section)).toEqual(Array(4).fill("Working"));
    expect(deep[2].title).toBe("Schema");
});

test("clearing a helper failure cannot hide the parent's eventual result", () => {
    const active = sessions([], [{thread:"work",status:"running",helperFailed:true,failureRun:"r"}])[0];
    expect(unread([run("r")], [runKey(active)])).toHaveLength(1);
});
