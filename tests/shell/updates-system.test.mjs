import { expect, test } from "bun:test";
import { functions } from "../helpers/qml.mjs";

function ctl() {
  let polls = 0;
  const s = functions("shell/services/UpdatesSystem.qml", ["takeStatus"], {
    systemDrift: { drifted: ["auth"] }, systemSyncing: true, systemFailed: false,
    get systemHasDrift() { return this.systemDrift.drifted.length > 0; },
    systemRecheck: { restart() { polls++; } },
  });
  return { s, polls: () => polls, take: x => s.takeStatus(typeof x === "string" ? x : JSON.stringify(x)) };
}

test("a sync shows until it has ended", () => {
  const c = ctl();
  c.take({ drifted: ["auth"], syncing: true });
  c.take({ drifted: ["auth"], syncing: true });
  expect([c.s.systemSyncing, c.s.systemFailed, c.polls()]).toEqual([true, false, 2]);
  c.take({ drifted: [], syncing: false });
  expect([c.s.systemSyncing, c.s.systemFailed, c.polls()]).toEqual([false, false, 2]);
});

test("one that ends with files still behind didn't finish, and stays so until it works", () => {
  const c = ctl();
  c.take({ drifted: ["auth"], syncing: false });
  expect([c.s.systemSyncing, c.s.systemFailed]).toEqual([false, true]);
  c.take({ drifted: ["auth"], syncing: false });
  expect(c.s.systemFailed).toBe(true);
  c.take({ drifted: [], syncing: false });
  expect(c.s.systemFailed).toBe(false);
});

test("an answer nobody can read claims nothing", () => {
  const c = ctl();
  c.take("");
  expect([c.s.systemSyncing, c.s.systemFailed]).toEqual([false, false]);
  c.take({ error: "no stable copy" });
  expect(c.s.systemDrift).toEqual({ drifted: ["auth"] });
});

test("a failed package check cannot hide the signed system update", async () => {
  for (const view of ["UpdatesPanel", "UpdatesRun"]) {
    const qml = await Bun.file(new URL(`../../shell/modules/island/${view}.qml`, import.meta.url)).text();
    const expression = qml.match(/visible: (Updates\.systemHasDrift[^\n]+)/)[1];
    const visible = new Function("Updates", "up", "panel", "return " + expression);
    const failed = { phase: "error" };
    for (const running of [true, false]) {
      expect(visible({ systemHasDrift: true, running }, failed, failed)).toBe(!running);
    }
  }
});
