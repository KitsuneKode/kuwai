import { describe, expect, test } from "bun:test";
import { readFileSync } from "node:fs";
import { policy, initial, step, progress, due, reset, drained } from "../../shell/services/commit.mjs";

/** @param {any} s @param {[string, number][]} events */
function run(s, events) {
  const effects = [];
  for (const [e, t] of events) { const r = step(s, /** @type {any} */ (e), t); s = r.state; effects.push(r.effect); }
  return { s, effects };
}

describe("policy", () => {
  test("defaults and unknown kinds", () => {
    expect(policy("hold")).toEqual({ kind: "hold", holdMs: 800, undoMs: 6000, armMs: 6000 });
    expect(policy("nope").kind).toBe("tap");
    expect(policy("arm", { armMs: 3000 }).armMs).toBe(3000);
    expect(policy("undo", { undoMs: -4 }).undoMs).toBe(6000);
    expect(policy("arm", { undoMs: 2000 }).armMs).toBe(2000);
  });
});

describe("tap", () => {
  test("press commits once", () => {
    const { s, effects } = run(initial(policy("tap")), [["press", 0], ["press", 10]]);
    expect(effects).toEqual(["commit", ""]);
    expect(s.phase).toBe("done");
  });
});

describe("hold", () => {
  const p = policy("hold", { holdMs: 800 });
  test("held the whole way commits", () => {
    const { s, effects } = run(initial(p), [["press", 0], ["timeout", 400], ["timeout", 800]]);
    expect(effects).toEqual(["", "", "commit"]);
    expect(s.phase).toBe("done");
  });
  test("progress fills with time", () => {
    const s = step(initial(p), "press", 1000).state;
    expect(progress(s, 1000)).toBe(0);
    expect(progress(s, 1400)).toBeCloseTo(0.5);
    expect(progress(s, 9000)).toBe(1);
    expect(due(s, 1200)).toBe(600);
  });
  test("let go early keeps what was held and commits nothing", () => {
    const { s, effects } = run(initial(p), [["press", 0], ["release", 200]]);
    expect(effects).toEqual(["", ""]);
    expect(s.phase).toBe("idle");
    expect(progress(s, 300)).toBeCloseTo(0.25);
    expect(due(s, 300)).toBe(-1);
  });
  test("a drained hold resumes from where the view left it", () => {
    let s = run(initial(p), [["press", 0], ["release", 400]]).s;
    s = drained(s, 0.25);
    s = step(s, "press", 1000).state;
    expect(progress(s, 1000)).toBeCloseTo(0.25);
    expect(due(s, 1000)).toBe(600);
  });
  test("losing focus cancels the hold", () => {
    const { s, effects } = run(initial(p), [["press", 0], ["blur", 500], ["timeout", 900]]);
    expect(effects).toEqual(["", "cancel", ""]);
    expect(s.phase).toBe("idle");
    expect(progress(s, 900)).toBe(0);
  });
  test("pressing again after it fired is a no-op", () => {
    let { s } = run(initial(p), [["press", 0], ["timeout", 800]]);
    const r = step(s, "press", 900);
    expect(r.effect).toBe("");
    expect(r.state).toBe(s);
    expect(reset(s).phase).toBe("idle");
  });
  test("a late release past the hold still commits", () => {
    expect(run(initial(p), [["press", 0], ["release", 900]]).effects).toEqual(["", "commit"]);
  });
  test("early timeouts do nothing", () => {
    expect(run(initial(p), [["press", 0], ["timeout", 100]]).s.phase).toBe("holding");
  });
});

describe("arm", () => {
  const p = policy("arm", { armMs: 3000 });
  test("press twice commits", () => {
    expect(run(initial(p), [["press", 0], ["press", 500]]).effects).toEqual(["arm", "commit"]);
  });
  test("disarms after armMs", () => {
    const { s, effects } = run(initial(p), [["press", 0], ["timeout", 1000], ["timeout", 3000]]);
    expect(effects).toEqual(["arm", "", "cancel"]);
    expect(s.phase).toBe("idle");
  });
  test("a late second press arms again", () => {
    const { s, effects } = run(initial(p), [["press", 0], ["press", 3500]]);
    expect(effects).toEqual(["arm", "arm"]);
    expect(s.phase).toBe("armed");
    expect(due(s, 3500)).toBe(3000);
  });
  test("blur and cancel disarm", () => {
    expect(run(initial(p), [["press", 0], ["blur", 10]]).effects).toEqual(["arm", "cancel"]);
    expect(run(initial(p), [["press", 0], ["cancel", 10]]).effects).toEqual(["arm", "cancel"]);
    expect(progress(step(initial(p), "press", 0).state, 5)).toBe(1);
  });
});

describe("undo", () => {
  const p = policy("undo", { undoMs: 6000 });
  test("stages, then commits when the time runs out", () => {
    const { s, effects } = run(initial(p), [["press", 0], ["timeout", 3000], ["timeout", 6000]]);
    expect(effects).toEqual(["stage", "", "commit"]);
    expect(s.phase).toBe("done");
  });
  test("undo brings it back", () => {
    const { s, effects } = run(initial(p), [["press", 0], ["undo", 2000], ["timeout", 7000]]);
    expect(effects).toEqual(["stage", "undo", ""]);
    expect(s.phase).toBe("idle");
  });
  test("the drain runs 1 → 0", () => {
    const s = step(initial(p), "press", 0).state;
    expect(progress(s, 0)).toBe(1);
    expect(progress(s, 3000)).toBeCloseTo(0.5);
    expect(progress(s, 6000)).toBe(0);
  });
  test("hover pauses the drain, leaving resumes it", () => {
    let { s } = run(initial(p), [["press", 0], ["hoverIn", 2000]]);
    expect(due(s, 50000)).toBe(-1);
    expect(progress(s, 50000)).toBeCloseTo(4000 / 6000);
    s = step(s, "timeout", 50000).state;
    expect(s.phase).toBe("pending");
    s = step(s, "hoverOut", 60000).state;
    expect(due(s, 60000)).toBe(4000);
    expect(step(s, "timeout", 64000).effect).toBe("commit");
  });
  test("a second hoverIn does not double-count", () => {
    let { s } = run(initial(p), [["press", 0], ["hoverIn", 1000], ["hoverIn", 3000]]);
    expect(s.left).toBe(5000);
  });
});

describe("cancel", () => {
  test("from idle is nothing", () => {
    expect(step(initial(policy("hold")), "cancel", 0).effect).toBe("");
  });
  test("from a held fill resets it quietly", () => {
    const s = run(initial(policy("hold")), [["press", 0], ["release", 200]]).s;
    const r = step(s, "cancel", 300);
    expect(r.effect).toBe("");
    expect(r.state.held).toBe(0);
  });
});

describe("the views use it", () => {
  const root = new URL("../../shell/", import.meta.url);
  const read = (/** @type {string} */ f) => readFileSync(new URL(f, root), "utf8");
  test("HoldPill keeps its API, backed by commit.mjs", () => {
    const src = read("components/ui/HoldPill.qml");
    expect(src).toContain("services/commit.mjs");
    for (const name of ["function begin()", "function end()", "property real held", "readonly property bool holding", "signal confirmed()"]) expect(src).toContain(name);
  });
  test("CommitPill draws tap, arm and undo from commit.mjs", () => {
    const src = read("components/ui/CommitPill.qml");
    expect(src).toContain("services/commit.mjs");
    expect(src).toContain("Theme.undoMs");
    expect(src).toContain("Qt.Key_Z");
  });
  test("Ports, Activity and Caches confirm their destructive actions with a hold, not a second press", () => {
    const ports = read("modules/island/PortsView.qml");
    expect(ports).toContain("Ui.HoldPill {");
    expect(ports).not.toContain('"Stop?"');
    expect(ports).toContain("Ports.holdRow(row.key, action)");
    const activity = read("modules/island/ActivityView.qml");
    expect(activity).toContain("Ui.HoldPill {");
    expect(activity).not.toContain("Press again to quit");
    expect(activity).toContain('Activity.holdRow(row.key, "force")');
    const caches = read("modules/island/CachesView.qml");
    expect(caches).toContain("Ui.HoldPill {");
    expect(caches).not.toContain("disarm");
    expect(caches).not.toMatch(/cv\.armed/);
  });
  test("holding a row freezes its list the way arming did", () => {
    for (const f of ["services/Ports.qml", "services/Activity.qml"]) {
      const src = read(f);
      expect(src).toContain("function holdRow(key, action)");
      expect(src).toContain("function confirmRow(key, action, name)");
      expect(src).toMatch(/freeze: hold \|\| armedKey !== ""/);
    }
  });
  test("the tsconfig checks it", () => {
    expect(readFileSync(new URL("../../tsconfig.check.json", import.meta.url), "utf8")).toContain('"shell/services/commit.mjs"');
  });
});
