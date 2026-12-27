import { expect, test } from "bun:test";
import { functions } from "../helpers/qml.mjs";
import * as Agents from "../../shell/services/agents.mjs";
import * as Windows from "../../shell/services/switcher.mjs";
import * as Modes from "../../shell/modules/island/launcherModes.mjs";

const panel = "shell/modules/island/LauncherPanel.qml";

test("exact actions beat partial application names without letting a window title take priority", () => {
    const { topHit } = Modes;
    const qt = { kind: "app", name: "Qt5 Settings", rank: 370 };
    const settings = { kind: "action", name: "Settings", rank: 320 };
    const window = { kind: "window", name: "Settings", rank: 330 };
    expect(topHit("settings", [qt, window, settings])).toBe(settings);
    expect(topHit("settings", [settings, window, qt])).toBe(settings);
    expect(topHit("set", [qt, settings])).toBe(qt);
    expect(topHit("nothing", [])).toBeNull();
});

test("the selected catalog variant reaches a new session without the query or a fallback model", () => {
    const model = { model_uid: "example-high", label: "Example High", max_context_tokens: 128000 };
    const rows = Modes.agentModels(JSON.stringify({ families: [null, { variants: [
        null, model, model, { model_uid: "--print" }, { model_uid: "bad id" }
    ] }] }));
    expect(rows.map(r => r.id)).toEqual(["example-high"]);
    expect(Modes.agentModels("offline")).toEqual([]);
    const calls = [];
    const scope = functions(panel, ["run", "agentHere"], {
        Paths: { bin: "/bin" }, Apps: { run: args => calls.push(args) },
        Hyprland: { activeToplevel: { lastIpcObject: { pid: 15 } } },
        hands: { note() {} }, Island: { close() { scope.Hyprland.activeToplevel = null; } }
    });
    scope.run(rows[0]);
    expect(calls).toEqual([["/bin/kuwai-agent", "devin", "15", "example-high"]]);
});

test("restart from updates selects the ordinary power confirmation without initiating a hold", () => {
    const requests = [];
    const Island = functions("shell/services/Island.qml", ["requestRestart", "requestPower"], {
        panel: "updates", screen: "studio", powerChoice: "", authShowing: false,
        Saver: { locked: true }, Goodbye: { kind: "" }, openOn: (...args) => requests.push(args)
    });
    const updates = functions("shell/services/Updates.qml", ["restart"], { Island });
    updates.restart();
    expect(requests).toEqual([]);
    Island.Saver.locked = false;
    updates.restart();
    expect(requests).toEqual([["power", "studio", "key"]]);
    const power = functions("shell/modules/island/PowerPanel.qml", ["reopened"], {
        Island, actions: [{id:"lock"}, {id:"firmware"}, {id:"reboot"}], current: 0,
        letGo() {}, forceActiveFocus() {}
    });
    power.reopened();
    expect(power.current).toBe(2);
    power.reopened();
    expect(power.current).toBe(0);
    power.actions = [{id:"lock"}, {id:"logout"}, {id:"reboot"}];
    Island.requestPower("logout");
    expect(requests.at(-1)).toEqual(["power", "studio", "key"]);
    power.reopened();
    expect(power.current).toBe(1);
});

test("result navigation skips headings, wraps, and keeps the caret in search", () => {
    const results = ["header", "task", "header", "mode", "tips"].map(kind => ({ kind }));
    const visible = [];
    const scope = functions(panel, ["move", "isRow", "enterMode", "identity", "remember"], {
        query: "obs", chosenQuery: "", chosen: "",
        results, current: 1, selectable: 2, ListView: { Contain: 1 },
        list: { positionViewAtIndex: i => visible.push(i), positionViewAtBeginning() {} },
        field: { forceActiveFocus() { this.focused = true; } }
    });
    scope.move(1);
    expect(scope.chosenQuery).toBe("obs");
    expect(scope.chosen).toStartWith("mode:");
    scope.move(1);
    scope.move(-1);
    expect(visible).toEqual([3, 1, 3]);
    scope.enterMode(">");
    expect(scope.field).toMatchObject({ text: ">", cursorPosition: 1, focused: true });
});

test("resume uses the unified attention order and searchable project, not prompt text", () => {
    const sessions = Agents.sessions(
        [{ key: "w80.1", state: "error", title: "Build", where: "/home/me/web" }],
        [{ thread: "a", status: "running", title: "Compile", project: "api" }],
        [{ id: "b", state: "waiting", ask: "approval", project: "rice", title: "Test", question: "private" }]
    );
    const { taskRows } = functions("shell/modules/island/launcher/LauncherProjects.qml", ["taskRows"], {});
    const rows = taskRows(Agents.ranked(sessions), Agents.targetOf(sessions), 2);
    expect(rows.filter(r => r.priority).map(r => r.name)).toEqual(["Test"]);
    expect(rows[0].sub).toContain("Approval · rice");
    expect(JSON.stringify(rows)).not.toMatch(/private|home\/me/);
    expect(rows.find(r => r.name === "Build").sub).toContain("web");
    expect(rows.find(r => r.name === "Compile").sub).toContain("api");
    expect(Modes.commandMatch("RICE approval", rows[0].name, rows[0].sub)).toBe(true);
    expect(Modes.commandMatch("api approval", rows[0].name, rows[0].sub)).toBe(false);
    expect(taskRows([], null, 1)[0].sub).toBe("1 task finished since you checked Agents");
    expect(taskRows([], null, 0)).toEqual([]);
});

test("a stale return never silently jumps to another task", () => {
    const log = [];
    const scope = functions("shell/modules/island/launcher/LauncherProjects.qml", ["returnToTask"], {
        Island: { close: () => log.push("close"), open: name => log.push(name) },
        Agents: { items: [{ key: "other" }, { key: "chosen" }], go: it => log.push(it.key) }
    });
    scope.returnToTask("chosen");
    scope.returnToTask("gone");
    scope.returnToTask();
    expect(log).toEqual(["close", "chosen", "agents", "agents"]);
});

test("window labels disambiguate the same workspace on two monitors", () => {
    const { workspaceContext } = functions(panel, ["workspaceContext"], { Windows });
    expect(workspaceContext({ id: 11, monitor: { name: "DP-3" } })).toBe("workspace 1 · DP-3");
    expect(workspaceContext({ id: 1 })).toBe("workspace 1");
    expect(workspaceContext({ id: -1 })).toBe("");
});

test("click opens the clicked row, but a protected action only selects for holding", () => {
    const runs = [];
    const row = functions("shell/modules/island/LauncherRow.qml", ["activate"], {
        Modes, launcher: { current: 1, run: r => runs.push(r.name) }, index: 3, modelData: { kind: "app", name: "Editor" }
    });
    row.activate();
    expect(row.launcher.current).toBe(1);
    row.modelData = { kind: "pkg", pkg: { installed: true } };
    row.activate();
    expect(row.launcher.current).toBe(3);
    expect(runs).toEqual(["Editor"]);
});

test("switcher click commits its own card, not the keyboard preview", () => {
    const commits = [];
    const Switcher = { index: 1, commit: () => commits.push(Switcher.index) };
    functions("shell/modules/island/SwitcherPanel.qml", ["activate"], { Switcher, card: { index: 4 } }).activate();
    expect(commits).toEqual([4]);
});

test("worktrees match the deepest checkout and focus the waiting session without disclosing its prompt", () => {
    const path = "/home/me/repo";
    const trees = [path, path + "/dev", path + "/other"].map((p, i) => ({project: "App", path:p, branch:["main","work","other"][i], appId:"id"+i}));
    const sessions = [{key:"a", agent:"Codex", state:"needs", t3:{worktree:path+"/dev"}, question:"private"},
                      {key:"b", agent:"Claude", state:"working", hook:{cwd:path+"/dev/src"}}];
    const tabs = [{tabs:[{cwd:"~/repo/dev/src", action:{tab:1}}, {cwd:path+"-other", needsYou:true}]}];
    const calls = [];
    const scope = functions("shell/modules/island/launcher/LauncherProjects.qml", ["folder","treeRows","activate","openTree"], {
        live:true, trees, Agents:{sessions, go(it){calls.push(it.key);return true;}},
        Island:{close(){}}, Paths:{bin:"/bin"}, Apps:{run(args){calls.push(args);}}
    });
    const rows = scope.rows = scope.treeRows("worktree ", trees, sessions, tabs, [{cls:"id0",toplevel:{}}], false, "/home/me");
    expect(rows[1]).toMatchObject({name:"App · work",sub:"Needs you · Codex · Terminal",focusable:true});
    expect(JSON.stringify(rows)).not.toContain("private");
    expect(rows[2].sub).toBe("Terminal");
    expect(rows[3].focusable).toBe(false);
    expect(Modes.verbOf(rows[1])).toBe("Focus");
    expect(Modes.verbOf(rows[3])).toBe("Open");
    scope.activate(rows[1]);
    scope.activate(rows[3]);
    scope.live = false;
    scope.activate(rows[1]);
    expect(calls).toEqual(["a", ["/bin/kuwai-dev", "-C", path + "/other", "open"]]);
});

test("project approval stays with the reviewed checkout and installed agent", () => {
    const path = "/work/$(bad); echo", name = "<img> · branch", calls = [];
    const plan = { digest:"one", editor:"VS Code", ready:true, agents:["codex"], tools:["Node 22"] };
    const scope = functions("shell/modules/island/launcher/LauncherProjects.qml", ["reviewRows","choose","prepare","returnWindow"], {
        review:{ path, name, plan }, live:true, trees:[{path}], Paths:{bin:"/bin"}, Saver:{sessionAway:false},
        Apps:{run: args => calls.push(args)}, Island:{close(){}, giveFocus(addr){calls.push(addr);}}, owner:{hands:{windowAddress:r => r.toplevel.address}}
    });
    const rows = scope.rows = scope.reviewRows(scope.review);
    expect(rows[0]).toMatchObject({kind:"header", name});
    expect(rows.some(r => r.name.includes("VS Code"))).toBe(true);
    expect(rows.find(r => r.kind !== "header").agent).toBe("");
    const row = rows.find(r => r.agent === "codex");
    scope.choose({...row, agent:"$(evil)"});
    scope.choose({...row, digest:"stale"});
    scope.Saver.sessionAway = true;
    scope.choose(row);
    scope.Saver.sessionAway = false;
    scope.choose(row);
    expect(calls).toEqual([["/bin/kuwai-dev","-C",path,"start","--notify","--approved","one","--agent","codex"]]);
    scope.review = null;
    scope.prepare({path, projectWindow:{address:"face"}});
    expect(calls.at(-1)).toBe("face");
});

test("worktrees route the oldest ask, preserve tab attention and never retarget a stale choice", () => {
    const path = "/work/repo", trees = [{ path, project:"Site", branch:"topic/$(evil)", appId:"id" }];
    const older = {key:"a", agent:"Codex", state:"needs", rank:0, t:100, t3:{worktree:path, branch:"topic/$(evil)"}, question:"private"};
    const later = {key:"b", agent:"Claude", state:"needs", rank:0, t:200, hook:{cwd:path}};
    const calls = [], sessions = [older, later];
    const scope = functions("shell/modules/island/launcher/LauncherProjects.qml", ["folder","treeRows","activate","taskRows"], {
        live:true, trees, Agents:{sessions, go(it){calls.push(it.key);return true;}}, Island:{close(){}},
        Kittymux:{act: a => calls.push(a.tab)}, owner:{say: () => calls.push("gone")}
    });
    const rows = (items,tabs=[],term="") => scope.treeRows("worktree "+term, trees, items, [{tabs}], [], false, "/home/me");
    const selected = rows(sessions)[1];
    expect(selected.agentKey).toBe("a");
    expect(selected.sub).toContain("2 waiting");
    expect(rows(sessions.slice().reverse())[1].agentKey).toBe("a");
    expect(JSON.stringify(selected)).not.toContain("private");
    scope.rows = rows([later]);
    scope.activate(selected);
    expect(calls).toEqual(["gone"]);
    scope.rows = rows([{...older,state:"working",rank:2}], [{cwd:path,needsYou:true,action:{tab:3}}]);
    scope.activate(scope.rows[1]);
    expect(calls).toEqual(["gone",3]);
    const [task] = scope.taskRows(sessions, older, 0);
    expect(Modes.commandMatch("topic/$(evil)",task.name,task.sub,task.also)).toBe(true);
    expect(JSON.stringify(task)).not.toMatch(/private|\/work\//);
});

test("project shortcuts respect consent, menu review, changes and held Enter", () => {
    const path = "/repo", calls = [];
    const request = {serial:1, path, name:"Sample", branch:"main"};
    const plan = {digest:"one", ready:true, editor:"Zed", tools:[], agents:["codex"], branch:"main",
        known:true, remembered:true, agent:"codex"};
    const scope = functions("shell/modules/island/launcher/LauncherProjects.qml",
        ["reviewRows","finish","choose","blockEnter"], {
        live:true, trees:[{path}], Paths:{bin:"/bin"}, Saver:{sessionAway:false},
        Apps:{run: args => calls.push(args)}, Island:{close(){}}
    });
    Object.defineProperty(scope,"rows",{get:()=>scope.reviewRows(scope.review)});
    scope.review = request;
    scope.finish(request, {...plan, remembered:false, changes:["mise settings changed"]});
    expect(scope.rows.some(r=>r.name === "mise settings changed")).toBe(true);
    scope.owner = {current: 4, reveal(){ this.revealed = true; }};
    expect(scope.blockEnter(true, true)).toBe(true);
    expect(scope.blockEnter(true, false)).toBe(true);
    expect(scope.blockEnter(false, true)).toBe(true);
    const view = {contentY:0, height:300, itemAtIndex:()=>({y:320,height:50})};
    expect(scope.blockEnter(false, false, view)).toBe(true);
    expect(scope.owner.revealed).toBe(true);
    view.contentY = 100;
    expect(scope.blockEnter(false, false, view)).toBe(false);
    scope.review = request;
    scope.finish({...request, deliberate:true}, plan);
    expect(scope.rows.find(r=>r.kind==="projectStart").agent).toBe("codex");
    expect(scope.rows.at(-1).kind).toBe("projectForget");
    expect(calls).toEqual([]);
    scope.review = request;
    scope.finish(request, plan);
    expect(calls).toEqual([["/bin/kuwai-dev","-C",path,"start","--notify","--approved","one","--agent","codex","--remembered"]]);
});

test("the editor tag keeps a project reachable after its terminal closes", () => {
    const scope = functions("shell/modules/island/launcher/LauncherProjects.qml", ["treeRows"], {});
    const tree = {path:"/repo", appId:"sample", branch:"main", project:"Test"};
    const toplevel = {lastIpcObject:{initialClass:"Code", tags:["sample-project"]}};
    const row = scope.treeRows("worktree", [tree], [], [], [{toplevel}], false, "/home")[1];
    expect(row.projectWindow).toBe(toplevel);
    expect(row.focusable).toBe(true);
});
