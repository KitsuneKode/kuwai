import { expect, test } from "bun:test";
import { readFileSync } from "node:fs";

const src = readFileSync(new URL("../../shell/services/T3Code.qml", import.meta.url), "utf8");
const body = src.slice(src.indexOf("function answer("), src.indexOf("// qs ipc -p <shell> call t3"));

test("each answer starts its own process, which carries its own request", () => {
  expect(body).toMatch(/answerProc\.createObject\(root, \{ asked: \{ id: id, decision: decision \}/);
  expect(body).not.toMatch(/t3AnswerProc|\.pending\s*=/);
  expect(body).toMatch(/const p = one\.asked;/);
});

test("the process outlives its output, then goes", () => {
  expect(body).toMatch(/onExited: destroy\(\d+\)/);
});

test("failed and malformed snapshots preserve the good read time without presenting old rows as live", async () => {
  const {functions} = await import("../helpers/qml.mjs");
  let now = 1;
  const store = functions("shell/services/T3Code.qml", ["snapshot"], {
    lastText:"", lastChanged:false, lastGoodAt:0, alive:false, readFailed:false, rawItems:[], unseen:{running:0},
    byProvider:{}, running:0, waiting:0, allRunning:0, rawFinished:0, env:"", Date:{now:()=>now++}
  });
  const sample = JSON.stringify({alive:true,running:1,items:[{thread:"task"}]});
  store.snapshot(sample);
  store.snapshot(sample);
  expect(store.lastChanged).toBe(false);
  expect(store.lastGoodAt).toBe(2);
  for (const bad of ["{", "", '{"alive":true,"error":"query"}']) {
    store.snapshot(bad);
    expect(store.alive && !store.readFailed).toBe(false);
    expect(store.lastGoodAt).toBe(2);
    expect(store.rawItems).toHaveLength(1);
  }
  store.snapshot(sample);
  expect(store.alive && !store.readFailed).toBe(true);
  expect(store.lastGoodAt).toBe(3);
});

test("a delegated request opens only the verified ancestor or focuses T3 when orphaned", async () => {
  const {functions} = await import("../helpers/qml.mjs");
  const links = [];
  let focused = 0;
  const store = functions("shell/services/T3Code.qml", ["openThread"], {
    env:"local", liveItems:[{thread:"inner",openOnly:true,openThread:"parent"}, {thread:"orphan",openOnly:true}],
    Apps:{open:link=>links.push(link)}, focus:()=>focused++
  });
  store.openThread("inner");
  store.openThread("orphan");
  expect(links).toEqual(["t3code://threads/local/parent"]);
  expect(focused).toBe(2);
});
