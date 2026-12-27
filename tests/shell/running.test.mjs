// @ts-check
import { describe, expect, test } from "bun:test";
import { functions } from "../helpers/qml.mjs";
import * as R from "../../shell/services/running.mjs";

/** @param {string} key @param {Record<string, any>} [more] */
function unit(key, more = {}) {
    return { key, kind: "job", section: "server", label: key, cpu: 0, mem: 10e6, main: "node", pid: 100, start: 7, ...more };
}
/** @param {any[]} units */
function rowsOf(...units) { return /** @type {any} */ (R.parseFrame(JSON.stringify({ cpus: 10, ram: 10e9, units }))).rows; }
/** @param {Record<string, any>} more */
function how(more = {}) {
    return { mode: "apps", query: "", sort: { by: "", dir: "" }, cpus: 10, ram: 10e9, system: false, before: /** @type {string[]} */ ([]), held: false, ...more };
}
const port = (/** @type {number} */ n, reach = "here", host = "127.0.0.1") => ({ port: n, host, reach });
const row = (/** @type {Record<string, any>} */ more = {}) => rowsOf(unit("k", more)).k;

describe("reading", () => {
    test("a broken line or one without rows changes nothing", () => {
        for (const bad of ["", "nonsense", "null", "{}", '{"units":3}']) expect(R.parseFrame(bad)).toBeNull();
    });
    test("a row that lacks everything is still a row, and what is unknown is not nought", () => {
        const r = rowsOf({ key: "x" }).x;
        expect([r.label, r.section, r.cpu, r.mem, r.ports, r.children]).toEqual(["Something unnamed", "app", -1, -1, [], []]);
        expect([R.cpuText(r.cpu, 10), R.memText(R.footprint(r))]).toEqual(["–", "–"]);
    });
    test("an unknown reach is never read as more open, nor an unknown guard as a wall", () => {
        const r = row({ ports: [port(80, "odd")], guard: "odd" });
        expect([r.ports[0].reach, r.guard]).toEqual(["here", ""]);
    });
    test("memory counts what was swapped out, and the details say both", () => {
        const r = row({ mem: 2e6, swap: 300e6 });
        expect(R.footprint(r)).toBe(302e6);
        expect(R.facts(r, "apps").join()).toContain("2 MB in memory, 300 MB swapped out");
    });
    test("processor use is a share of the whole machine", () => {
        expect([R.cpuText(100, 10), R.cpuText(1000, 10), R.cpuText(5000, 10)]).toEqual(["10%", "100%", "100%"]);
        expect([R.tone(600, 10), R.tone(750, 10), R.tone(950, 10)]).toEqual(["", "orange", "red"]);
    });
});

describe("the order", () => {
    const rows = rowsOf(
        unit("a", { section: "app", label: "Zen", cpu: 500 }), unit("b", { section: "app", label: "Files" }),
        unit("c", { label: "Next.js", mem: 3e9 }), unit("d", { label: "Vite" }), unit("e", { section: "service", label: "PM2" }),
        unit("f", { section: "system", label: "Printing", cpu: 900 }));
    test("what uses the most stands first and is not repeated; the system is folded and never first", () => {
        expect(R.arrange(rows, how())).toEqual(["#now", "a", "c", "#app", "b", "#server", "d", "#service", "e", "#system"]);
        expect(R.arrange(rows, how({ system: true })).slice(-2)).toEqual(["#system", "f"]);
    });
    test("nothing busy, or only a handful: no such heading", () => {
        expect(R.arrange(rowsOf(unit("a"), unit("b")), how())).toEqual(["#server", "a", "b"]);
    });
    test("held, no row moves whatever the numbers do; a newcomer goes to the end of its own", () => {
        const before = R.arrange(rows, how());
        const later = { ...rows, d: { ...rows.d, cpu: 1000 }, a: { ...rows.a, cpu: 0 }, ...rowsOf(unit("n", { label: "Astro", cpu: 1000 })) };
        const after = R.arrange(later, how({ before, held: true }));
        expect(after.filter(k => k !== "n")).toEqual(before);
        expect(after[after.indexOf("n") - 1]).toBe("d");
        expect(R.arrange(later, how({ before })).slice(0, 3).sort()).toEqual(["#now", "d", "n"]);
    });
    test("two rows trading a per cent don't trade places in the busiest few", () => {
        const four = (/** @type {number[]} */ cpu) => rowsOf(...cpu.map((c, i) => unit("r" + i, { cpu: c })));
        const before = R.arrange(four([400, 390, 380, 370, 0]), how());
        expect(before.slice(0, 4)).toEqual(["#now", "r0", "r1", "r2"]);
        expect(new Set(R.arrange(four([400, 390, 380, 420, 0]), how({ before })).slice(1, 4))).toEqual(new Set(["r0", "r1", "r2"]));
        expect(R.arrange(four([400, 390, 380, 900, 0]), how({ before })).slice(1, 4)).toContain("r3");
    });
    test("a column sorts one flat list, turns around, and lets go", () => {
        let sort = R.pickSort({ by: "", dir: "" }, "mem");
        expect(R.arrange(rows, how({ sort })).slice(0, 1)).toEqual(["c"]);
        expect(sort).toEqual({ by: "mem", dir: "desc" });
        sort = R.pickSort(sort, "mem");
        expect(sort.dir).toBe("asc");
        expect(R.pickSort(sort, "mem")).toEqual({ by: "", dir: "" });
        expect(R.arrange(rows, how({ sort: R.pickSort({ by: "", dir: "" }, "name") })).slice(0, 5)).toEqual(["b", "c", "e", "d", "a"]);
    });
    test("ports lists only what listens, the lowest first", () => {
        const some = rowsOf(unit("a", { ports: [port(5173)] }), unit("b"), unit("c", { ports: [port(3000)] }), unit("s", { section: "system", ports: [port(22, "all")] }));
        expect(R.arrange(some, how({ mode: "ports" }))).toEqual(["c", "a", "#system", "s"]);
    });
    test("the edits turn one list into the other", () => {
        const from = ["#now", "a", "b", "#app", "c", "d"], to = ["#now", "c", "#app", "e", "a", "d", "#system"], work = from.slice();
        for (const op of R.diff(from, to)) {
            if (op.op === "remove") work.splice(op.at, 1);
            else if (op.op === "move") work.splice(op.at, 0, ...work.splice(op.from, 1));
            else work.splice(op.at, 0, op.key);
        }
        expect(work).toEqual(to);
        expect(R.diff(to, to)).toEqual([]);
    });
});

describe("searching", () => {
    const r = row({ label: "Next.js", project: "shop", copy: "port 3000 fix", ports: [port(3000), port(24678)], pid: 4121, children: [{ pid: 5599, start: 1, comm: "next-server" }] });
    test("by name, project, program and any word order", () => {
        for (const q of ["next", "shop next", "next-server", "NODE"]) expect(R.found(r, q)).toBe(true);
        expect(R.found(r, "vite")).toBe(false);
    });
    test("a number is a port or a process, not a name that has it", () => {
        for (const q of ["3000", ":3000", "30", ":24678", "4121", "5599"]) expect(R.found(r, q)).toBe(true);
        for (const q of ["678", "412", ":4121", "3001"]) expect(R.found(r, q)).toBe(false);
        expect(R.found(row({ label: "3000 miles" }), "3000")).toBe(false);
    });
    test("a search shows what the system needs too, last", () => {
        const rows = rowsOf(unit("s", { section: "system", label: "Shop printer" }), unit("a", { label: "shop" }));
        expect(R.arrange(rows, how({ query: "shop" }))).toEqual(["a", "#system", "s"]);
    });
});

describe("ports", () => {
    test("says who can connect", () => {
        expect([port(1), port(1, "all", "0.0.0.0"), port(1, "one", "192.0.2.4")].map(p => R.reachText(/** @type {any} */ (p))))
            .toEqual(["This computer", "Whole network", "On 192.0.2.4"]);
    });
    test("gives an address another program can use", () => {
        const of = (/** @type {string} */ host, /** @type {string} */ reach) => R.address(/** @type {any} */ (port(3000, reach, host)));
        expect([of("0.0.0.0", "all"), of("127.0.0.1", "here"), of("127.0.0.53", "here"), of("::1", "here"), of("fe80::1", "one")])
            .toEqual(["localhost:3000", "localhost:3000", "127.0.0.53:3000", "localhost:3000", "[fe80::1]:3000"]);
    });
    test("random ports an app opened for itself are counted, not listed", () => {
        const seen = R.portsShown([port(3000), port(40001), port(40002), port(50000, "all")]);
        expect([seen.shown.map(p => p.port), seen.more]).toEqual([[3000, 50000], 2]);
        expect(R.mainPort([port(40001)])?.port).toBe(40001);
        expect(R.mainPort([])).toBeNull();
    });
});

describe("the story of a stop", () => {
    const j = () => R.job("k", "Shop", "", false, 1000);
    const walk = (/** @type {any[]} */ ...steps) => steps.reduce((was, s) => R.advance(was, s, 2000), j());
    test("asked, slow, forced, gone", () => {
        expect(R.jobText(walk({ s: "waiting", left: 3 }))).toBe("Stopping… 3 parts left");
        const stuck = walk({ s: "stuck", left: 1 });
        expect([R.next(row(), stuck).act, R.jobWarns(stuck), stuck.until]).toEqual(["force", true, 0]);
        expect(R.next(row(), R.advance(stuck, { s: "forcing" }, 1)).act).toBe("");
        const gone = walk({ s: "stuck" }, { s: "forcing" }, { s: "gone", forced: true });
        expect([R.jobText(gone), gone.until, R.next(row(), gone).act]).toEqual(["Stopped by force", 2000 + R.SHOWN.gone, ""]);
    });
    test("still there by force: said, and nothing more offered", () => {
        const j = walk({ s: "stuck", forced: true });
        expect([R.jobText(j), R.next(row(), j).act]).toEqual(["Still there, even by force. Restarting the computer clears it", ""]);
    });
    test("it came back: says what starts it and offers to stop that", () => {
        const back = walk({ s: "back", key: "k2", by: "PM2", byKey: "pm" });
        expect([R.jobText(back), back.key]).toEqual(["It came back: PM2 starts it again", "k2"]);
        expect(R.next(row(), back, row({ guard: "ask" }))).toEqual({ act: "keeper", hold: false, text: "Stop PM2", said: "Stop PM2, which starts Shop again" });
        expect(R.next(row(), back, row())).toMatchObject({ act: "keeper", hold: true, text: "Hold to stop PM2" });
        expect(R.next(row(), back, row({ guard: "no" })).act).toBe("stop");
        expect(R.next(row(), walk({ s: "back", by: "service" })).act).toBe("stop");
    });
    test("stopping is always held or confirmed", () => {
        for (const guard of ["", "ask"])
            for (const j of [null, walk({ s: "stuck" }), walk({ s: "back" }), walk({ s: "refused" })]) {
                const n = R.next(row({ guard }), j);
                expect(n.act === "" || n.hold || (n.act === "stop" && guard === "ask")).toBe(true);
                expect(n.hold).toBe(n.text.startsWith("Hold to"));
            }
    });
    test("never claims what it doesn't know", () => {
        expect(R.jobText(walk({ s: "gone", already: true }))).toBe("It had already stopped");
        expect(R.jobText(walk({ s: "gone", kept: 1 }))).toBe("Stopped, except a part you don't own");
        expect(R.jobText(walk({ s: "broken" }))).toBe("Couldn't stop it");
        expect(R.jobText(walk({ s: "gone" }, { s: "broken" }))).toBe("Stopped");
        expect(R.jobText(walk({ s: "a step from a newer version" }))).toBe("Stopping…");
    });
    test("what can't be stopped offers nothing and says why without jargon", () => {
        for (const why of ["root", "user", "hidden", "session"]) {
            const r = row({ guard: "no", why });
            expect(R.next(r, null).act).toBe("");
            expect(R.lockText(r) + R.lockReason(r)).not.toMatch(/pid|root|sig|unit|systemd|cgroup|\//i);
        }
    });
    test("the question names what is lost", () => {
        const q = (/** @type {any} */ more) => R.question(row({ guard: "ask", ...more }), "").message;
        const app = row({ guard: "ask", section: "app", label: "T3 Code", children: [{ pid: 100, start: 7, comm: "t3code" }, { pid: 9, start: 3, comm: "claude" }] });
        expect(R.question(app, "100:7").title).toBe("Stop T3 Code?");
        expect(R.question(app, "9:3")).toEqual({ title: "Stop claude?", message: "It's a part of T3 Code, which may stop working. Anything unsaved in it is lost.", confirm: "Stop" });
        expect(q({ agents: 11, holds: 2, section: "app" })).toBe("11 agents are working in it and stop too. 2 servers started in it stop too. Anything unsaved in it is lost.");
        expect(q({ why: "current", windows: 1, section: "app" })).toStartWith("You were just working in it.");
        expect(q({ section: "service" })).toBe("It stays off until you start it or sign in again.");
    });
    test("the command carries values as arguments", () => {
        expect(R.stopCommand("/b", "app-a b;c.scope", { process: "4:5", confirmed: true, force: true }))
            .toEqual(["setpriv", "--pdeathsig", "TERM", "--", "/b/kuwai-procs", "--stop", "app-a b;c.scope", "--process", "4:5", "--confirmed", "--force"]);
        expect(R.stopCommand("/b", "k", {})).toEqual(["setpriv", "--pdeathsig", "TERM", "--", "/b/kuwai-procs", "--stop", "k"]);
    });
    test("silence is a failure only after two readings, three at the start", () => {
        const s = { ready: true, lastAt: 1000, waitFrom: 0, now: 2999, poll: 1000 };
        expect([R.overdue(s), R.overdue({ ...s, now: 3001 }), R.overdue({ ...s, ready: false, now: 3999 })]).toEqual([false, true, false]);
    });
});

describe("the service", () => {
    /** @param {any[]} units */
    function service(units) {
        /** @type {any[]} */ const ran = [], asked = [];
        const list = { keys: /** @type {string[]} */ ([]), remove(/** @type {number} */ i) { this.keys.splice(i, 1); }, insert(/** @type {number} */ i, /** @type {any} */ v) { this.keys.splice(i, 0, v.key); },
            move(/** @type {number} */ a, /** @type {number} */ b) { this.keys.splice(b, 0, ...this.keys.splice(a, 1)); } };
        const scope = functions("shell/services/Running.qml", ["show", "receive", "take", "named", "render", "jobOf", "keep", "ask", "stop", "force", "told", "expire", "setFilter"], {
            R, list, ran, asked, lastLine: "", parsing: "", pendingLine: "", worker: null, staged: false, ready: false, failed: false, hold: false, systemOpen: true, mode: "apps", filter: "", sort: { by: "", dir: "" },
            frame: null, rows: {}, jobs: {}, shown: [], beat: 0, crashes: 0, lastAt: 0, entries: {}, stoppers: [], Paths: { bin: "/b" },
            asks: (/** @type {string} */ key, /** @type {string} */ process) => asked.push([key, process]),
            stopper: { createObject: (/** @type {any} */ _, /** @type {any} */ p) => { ran.push(p.command); return p; } } });
        const frame = (/** @type {any[]} */ us) => scope.take(JSON.stringify({ cpus: 10, ram: 10e9, units: us }));
        frame(units);
        return { scope, ran, asked, frame, list };
    }
    test("identical frames count as heartbeats and a busy worker queues just the latest snapshot", () => {
        const { scope } = service([]);
        scope.listening = true;
        const line = JSON.stringify({ units: [unit("demo")] });
        scope.receive(line);
        const previous = scope.frame;
        scope.lastAt = 0;
        scope.receive(line);
        expect(scope.frame).toBe(previous);
        expect(scope.lastAt).toBeGreaterThan(0);
        const large = JSON.stringify({ units: [unit("huge")], pad: "x".repeat(40000) });
        let count = 0;
        scope.worker = { sendMessage() { count++; } };
        scope.receive(large);
        scope.receive("pending");
        scope.receive(line);
        expect([count, scope.parsing, scope.pendingLine]).toEqual([1, large, line]);
        scope.listening = false;
        scope.receive("ignored");
        expect(scope.pendingLine).toBe(line);
    });
    test("departed apps leave the lookup cache on the next frame", () => {
        const { scope, frame } = service([]);
        scope.DesktopEntries = { heuristicLookup: () => ({ name: "Test" }) };
        frame([unit("example", { section: "app", id: "test.desktop" })]);
        expect(scope.entries["test.desktop"]).toBe("Test");
        frame([]);
        expect(scope.entries).toEqual({});
    });
    test("a guarded row is asked about and never stopped by asking alone", () => {
        const { scope, ran, asked } = service([unit("a", { guard: "ask", why: "windows" }), unit("b", { guard: "no", why: "session" }), unit("c")]);
        scope.ask("a", ""); scope.ask("b", ""); scope.ask("gone", "");
        expect([ran, asked]).toEqual([[], [["a", ""]]]);
        scope.ask("a", "100:7"); scope.ask("a", "9:3");
        expect(asked.length).toBe(3);
        scope.ask("c", "");
        expect(ran).toEqual([["setpriv", "--pdeathsig", "TERM", "--", "/b/kuwai-procs", "--stop", "c"]]);
        scope.ask("c", ""); scope.stop("c", "", true, false);
        expect(ran.length).toBe(1);
    });
    test("a row that was stopped stays to say so, then leaves", () => {
        const { scope, frame, list } = service([unit("a"), unit("b")]);
        scope.stop("a", "", false, false);
        frame([unit("b")]);
        expect(list.keys).toContain("a");
        scope.told("a", { s: "gone" });
        expect(R.jobText(scope.jobs.a)).toBe("Stopped");
        frame([unit("b")]);
        expect(list.keys).toContain("a");
        scope.expire(Date.now() + 60000);
        frame([unit("b")]);
        expect(list.keys).toEqual(["#server", "b"]);
    });
    test("one that came back is told on its new row", () => {
        const { scope, frame } = service([unit("a")]);
        scope.stop("a", "", false, false);
        frame([unit("a2")]);
        expect(scope.told("a", { s: "back", key: "a2", by: "PM2", byKey: "pm" })).toBe("a2");
        expect(Object.keys(scope.jobs)).toEqual(["a2"]);
    });
    test("a refusal that needs a yes asks for it", () => {
        const { scope, asked } = service([unit("a")]);
        scope.stop("a", "", false, false);
        scope.told("a", { s: "refused", why: "ask" });
        expect([asked, scope.jobs]).toEqual([[["a", ""]], {}]);
    });
    test("force goes to the stop that is under way, or starts one that forces", () => {
        const { scope, ran } = service([unit("a")]), wrote = /** @type {string[]} */ ([]);
        scope.stoppers = [{ job: "a", running: true, write: (/** @type {string} */ s) => wrote.push(s) }];
        scope.force("a", "");
        expect([wrote, ran]).toEqual([["force\n"], []]);
        scope.stoppers = [];
        scope.force("a", "");
        expect(ran).toEqual([["setpriv", "--pdeathsig", "TERM", "--", "/b/kuwai-procs", "--stop", "a", "--confirmed", "--force"]]);
    });
    test("under a pointer or a selection the rows stay; between, they settle every fifth reading", () => {
        const at = (/** @type {number} */ a, /** @type {number} */ b) => [unit("a", { cpu: a }), unit("b", { cpu: b })];
        const { scope, frame, list } = service(at(10, 5));
        frame(at(10, 5));
        scope.hold = true;
        for (let i = 0; i < 11; i++) frame(at(5, 90));
        expect(list.keys).toEqual(["#server", "a", "b"]);
        scope.hold = false;
        for (let i = 0; i < 5; i++) frame(at(5, 90));
        expect(list.keys).toEqual(["#server", "b", "a"]);
    });
});

test("three hundred rows are arranged well inside a frame", () => {
    const rows = rowsOf(...Array.from({ length: 300 }, (_, i) => unit("k" + i, { cpu: (i * 37) % 100, label: "Row " + i })));
    const from = performance.now();
    let before = /** @type {string[]} */ ([]);
    for (let i = 0; i < 20; i++) { const next = R.arrange(rows, how({ before })); R.diff(before, next); before = next; }
    expect((performance.now() - from) / 20).toBeLessThan(16);
});
