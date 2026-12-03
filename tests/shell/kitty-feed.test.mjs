import { describe, expect, test } from "bun:test";
import { fresh, ingest, split } from "../../shell/services/kittyFeed.mjs";

const row = (i, at, state = "working") => ({ key: "k" + i, agent: "claude", state, title: "Task " + i, published_at: at });
const doc = (t, rows) => ({ version: 1, t, agents: rows, needs_you: 0 });

describe("agents.json heartbeats", () => {
  test("a heartbeat-only rewrite emits no change", () => {
    const first = ingest("", {}, doc(1000, [0, 1, 2, 3, 4, 5].map(i => row(i, 1000))), 1000e3, 30);
    expect(first.changed).toBe(true);
    const beat = ingest(first.sig, first.beats, doc(1001, [0, 1, 2, 3, 4, 5].map(i => row(i, 1001))), 1001e3, 30);
    expect(beat.changed).toBe(false);
    expect(beat.revived).toBe(false);
    expect(beat.beats.k3).toBe(1001);
  });

  test("a real change still emits", () => {
    const first = ingest("", {}, doc(1000, [row(0, 1000), row(1, 1000)]), 1000e3, 30);
    const next = ingest(first.sig, first.beats, doc(1001, [row(0, 1001, "waiting"), row(1, 1001)]), 1001e3, 30);
    expect(next.changed).toBe(true);
    expect(next.doc.agents[0].state).toBe("waiting");
  });

  test("the snapshot carries no heartbeat fields", () => {
    const s = split(doc(5, [row(0, 5)]));
    expect(s.doc.t).toBeUndefined();
    expect(s.doc.agents[0].published_at).toBeUndefined();
    expect(s.hasBeats).toBe(true);
  });

  test("freshness reads the kept heartbeat", () => {
    const s = split(doc(1000, [row(0, 1000)]));
    expect(fresh(s.doc.agents[0], s.beats, 1020e3, 30)).toBe(true);
    expect(fresh(s.doc.agents[0], s.beats, 1031e3, 30)).toBe(false);
    expect(fresh({ key: "old" }, s.beats, 9e12, 30)).toBe(true);
  });

  test("a stale row writing again is a change for the island", () => {
    const first = ingest("", {}, doc(1000, [row(0, 1000)]), 1000e3, 30);
    const back = ingest(first.sig, first.beats, doc(1040, [row(0, 1040)]), 1040e3, 30);
    expect(back.changed).toBe(false);
    expect(back.revived).toBe(true);
  });

  test("rows without a key keep their own heartbeat", () => {
    const s = split(doc(1, [{ agent: "x", published_at: 7 }]));
    expect(s.doc.agents[0].published_at).toBe(7);
  });
});
