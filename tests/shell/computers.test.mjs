import { expect, test } from "bun:test";
import { actions, address, capsules, card, face, finished, fresh, mark, parseList, parseLive, step, tile, trouble, worthSaying } from "../../shell/services/computers.mjs";
import { markOf } from "../../shell/services/tileMarks.mjs";

const NOW = 1_800_000_000_000;
const studio = { name: "studio", host: "studio.example", user: "me", via: "", port: 22, hidden: false, up: true };
const ctx = { now: NOW, waiting: false, hide: false, probed: true };
/** @param {Record<string, any>} computers */
const live = computers => ({ computers, events: [] });

test("a list that can't be read is not an empty list", () => {
    expect(parseList("")).toBeNull();
    expect(parseList('{"a":1}')).toBeNull();
    expect(parseList("[]")).toEqual([]);
});

test("names from the outside lose their control characters, and an unknown answer stays unknown", () => {
    expect(parseList(JSON.stringify([{ name: "a\u202eb", host: "h\n", user: null, via: "", port: "x", up: "yes" }, { host: "nameless" }])))
        .toEqual([{ name: "a b", host: "h", user: "", via: "", port: 22, hidden: false, up: null }]);
});

test("a broken state file means nothing is live", () => {
    expect(parseLive("{")).toEqual({ computers: {}, events: [] });
    expect(parseLive('{"computers":[1],"events":[{"id":"1"}]}')).toEqual({ computers: {}, events: [] });
});

test("only events that weren't there before are news", () => {
    const e = (/** @type {string} */ id) => ({ id, name: "studio", at: NOW, kind: "done" });
    expect(fresh([e("1")], [e("1"), e("2")]).map(x => x.id)).toEqual(["2"]);
});

test("each state has its own words", () => {
    const say = (/** @type {any} */ row, more = {}, c = studio) => { const f = face(c, row, { ...ctx, ...more }); return [f.state, f.tone, f.sub, f.action]; };
    const window = [1, "x"];
    expect(say(undefined)).toEqual(["Ready", "good", "me@studio.example", "Open"]);
    expect(say(undefined, { probed: false })).toEqual(["", "quiet", "me@studio.example", "Open"]);
    expect(say(undefined, {}, { ...studio, up: false })).toEqual(["Not answering", "off", "me@studio.example", "Open"]);
    expect(say(undefined, {}, { ...studio, via: "gate", up: /** @type {any} */ (null), port: 2222 })).toEqual(["Through gate", "quiet", "me@studio.example, port 2222", "Open"]);
    expect(say({ window, link: "on" })).toEqual(["Connected", "good", "me@studio.example", "Show"]);
    expect(say({ window, link: "connecting" })[0]).toBe("Connecting");
    expect(say({ window, link: "lost", lasts: true }).slice(0, 3)).toEqual(["Reconnecting", "warn", "What was running there keeps running"]);
    expect(say({ window, link: "lost", lasts: false })[2]).toBe("What was running there has ended");
    expect(say({ window, link: "on", command: "bun test --watch", since: NOW - 200_000, more: 1 })[2]).toBe("bun test and 1 more · 3 min");
    expect(say({ window, link: "on", command: "make", since: NOW - 4_000 })[2]).toBe("make · just started");
    expect(say({ link: "on", command: "make", since: NOW - 60_000 })).toEqual(["Still working", "good", "make · 1 min", "Open"]);
    expect(say({ window, link: "on" }, { waiting: true }).slice(0, 2)).toEqual(["Needs you", "warn"]);
});

test("while the screen is shared, neither an address nor a command shows", () => {
    const f = face({ ...studio, via: "gate" }, { command: "make secret", since: NOW }, { ...ctx, hide: true });
    expect(f.sub).toBe("");
    const [c] = capsules(live({ studio: { command: "make secret", since: NOW - 600_000 } }), {}, { now: NOW, after: 10, hide: true });
    expect([c.text, c.detail]).toEqual(["Computer", ""]);
});

test("the island stays quiet until something needs saying", () => {
    const at = (/** @type {any} */ rows, waiting = {}, after = 10) => capsules(live(rows), waiting, { now: NOW, after, hide: false }).map(c => [c.text, c.badge, c.tone]);
    expect(at({ studio: { link: "on" } })).toEqual([]);
    expect(at({ studio: { link: "on", command: "make", since: NOW - 30_000 } })).toEqual([]);
    expect(at({ studio: { link: "on", command: "make", since: NOW - 61_000 } })).toEqual([["studio", "Working", ""]]);
    expect(at({ studio: { link: "on", command: "make", since: NOW - 61_000 } }, {}, 0)).toEqual([]);
    expect(at({ a: { link: "on", command: "make", since: NOW - 61_000 }, b: { link: "lost" }, c: { link: "on" } }, { c: true }))
        .toEqual([["c needs you", "", "orange"], ["b", "Reconnecting", "orange"], ["a", "Working", ""]]);
    expect(at({ ["x".repeat(60)]: { link: "lost" } })[0][0].length).toBe(20);
});

test("what's worth saying follows the Finished commands setting and never the window in front", () => {
    const done = { id: "1", name: "studio", at: NOW, kind: "done", command: "bun test", status: 0, seconds: 12 };
    expect(worthSaying(done, 10, false)).toBe(true);
    expect(worthSaying(done, 30, false)).toBe(false);
    expect(worthSaying(done, 10, true)).toBe(false);
    expect(worthSaying({ ...done, kind: "needs" }, 30, false)).toBe(true);
    expect(worthSaying({ ...done, kind: "needs" }, 0, false)).toBe(false);
});

test("a finished command says where, and only a real exit code makes it a success or a failure", () => {
    const e = { id: "1", name: "studio", at: NOW, kind: "done", command: "bun test --bail", status: 1, seconds: 72 };
    expect(finished(e)).toMatchObject({ kind: "command", glyph: "x-circle", label: "bun test", value: "studio · 1 min 12 s", failed: true, spoken: "bun test on studio failed after 1 minute 12 seconds" });
    expect(finished({ ...e, status: 0 })).toMatchObject({ glyph: "check-circle", failed: false, known: true });
    expect(finished({ ...e, status: null })).toMatchObject({ glyph: "terminal-window", failed: false, known: false, spoken: "bun test on studio ended after 1 minute 12 seconds" });
});

test("the card for a computer that needs you, and for one that was lost", () => {
    const e = { id: "1", name: "studio", at: NOW, kind: "needs", command: "claude" };
    expect(card(e, () => {})).toMatchObject({ title: "claude needs you", sub: "On studio", ok: false });
    expect(card({ ...e, kind: "lost" }, () => {})).toMatchObject({ title: "Lost the connection to studio", sub: "claude may still be running there", icon: "wifi-slash" });
});

test("marks come and go one computer at a time", () => {
    expect(mark({ a: true }, "b", true)).toEqual({ a: true, b: true });
    expect(mark({ a: true, b: true }, "a", false)).toEqual({ b: true });
});

test("the launcher opens the computer it names", () => {
    /** @type {string[]} */
    const opened = [];
    const list = actions([studio], n => opened.push(n), () => opened.push("page"));
    list.forEach(a => a.run());
    expect(list.map(a => a.name)).toEqual(["Open studio", "Computers"]);
    expect(opened).toEqual(["studio", "page"]);
    expect(markOf(list[0]).icon).toBe("desktop-tower");
});

test("one computer gives its name to the drop tile, more ask which", () => {
    expect(tile([studio])).toEqual({ title: "studio", sub: "Into Downloads there" });
    expect(tile([studio, studio])).toEqual({ title: "My computers", sub: "Choose one of 2" });
    expect(address(studio)).toBe("me@studio.example");
});

test("a step that can't be read ends the transfer as failed", () => {
    expect(step('{"state":"sending","count":5,"total":10}')).toEqual({ state: "sending", count: 5, total: 10, reason: "" });
    expect(step("")).toMatchObject({ state: "failed" });
    expect(step('{"state":"other"}')).toMatchObject({ state: "failed" });
    expect(trouble("identity").open).toBe(true);
    for (const r of ["reach", "space", "files", "many", "changed", "unknown", "?"]) expect(trouble(r).open).toBe(false);
});
