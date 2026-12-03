import { describe, expect, test } from "bun:test";
import { feed, folded, PHASE, rest, swallow, TAIL_GAP_MS, TAIL_MAX_MS } from "../../shell/modules/island/wheelFlick.mjs";

const THRESHOLD = 60;

function flick(t0, peak, { rise = 4, decay = 0.88, every = 8, sign = -1, until = 6 } = {}) {
  const out = [];
  let t = t0;
  for (let i = 1; i <= rise; i++) { out.push([t, sign * Math.round((peak * i) / rise)]); t += every; }
  let d = peak;
  while (d >= until) { d *= decay; out.push([t, sign * Math.round(d)]); t += every; }
  return out;
}

function run(events) {
  let s = rest();
  const steps = [];
  for (const [t, dy] of events.sort((a, b) => a[0] - b[0])) {
    const r = feed(s, t, dy, THRESHOLD);
    s = r.state;
    if (r.step) steps.push({ t, step: r.step });
  }
  return steps;
}

describe("a touchpad flick on the capsules", () => {
  test("one flick and its momentum step once", () => {
    const steps = run(flick(0, 40));
    expect(steps.map(s => s.step)).toEqual([1]);
  });

  test("a second flick while the first one's momentum decays steps again", () => {
    const first = flick(0, 40, { decay: 0.94, until: 4 });
    const tailAt = 200;
    const events = first.filter(([t]) => t < tailAt).concat(flick(tailAt, 45));
    expect(run(events).map(s => s.step)).toEqual([1, 1]);
  });

  test("a long, slow drag of momentum never steps twice", () => {
    const events = [];
    for (let i = 0; i < 80; i++) events.push([i * 8, -(i < 6 ? 6 + i * 3 : Math.max(3, 24 - i * 0.25))]);
    expect(run(events).length).toBe(1);
  });

  test("the direction follows the delta", () => {
    expect(run(flick(0, 40, { sign: 1 })).map(s => s.step)).toEqual([-1]);
  });

  test("after the quiet gap, a fresh flick steps without needing a tail", () => {
    let s = rest();
    for (const [t, dy] of flick(0, 40)) s = feed(s, t, dy, THRESHOLD).state;
    s = rest();
    let stepped = 0;
    for (const [t, dy] of flick(2000, 40)) { const r = feed(s, t, dy, THRESHOLD); s = r.state; if (r.step) stepped++; }
    expect(stepped).toBe(1);
  });
});

function tailRun(tail, events) {
  const out = [];
  for (const [t, dy, phase] of events) {
    const r = swallow(tail, t, dy, phase);
    tail = r.tail;
    out.push(r.swallow);
  }
  return { tail, out };
}

describe("the tail of a two-finger fold", () => {
  test("nothing folded, nothing is swallowed", () => {
    expect(swallow(null, 0, 12, PHASE.momentum)).toEqual({ tail: null, swallow: false });
  });

  test("the folding gesture's momentum and end are swallowed", () => {
    const events = [[8, 30, PHASE.momentum], [16, 24, PHASE.momentum], [24, 18, PHASE.momentum], [32, 0, PHASE.end]];
    const { tail, out } = tailRun(folded(0, 1), events);
    expect(out).toEqual([true, true, true, true]);
    expect(tail).not.toBeNull();
  });

  test("its fingers still moving the same way are swallowed", () => {
    const { out } = tailRun(folded(0, 1), [[10, 8, PHASE.update], [20, 6, PHASE.update]]);
    expect(out).toEqual([true, true]);
  });

  test("a new contact passes and ends the tail", () => {
    const { tail, out } = tailRun(folded(0, 1), [[8, 20, PHASE.momentum], [40, 2, PHASE.begin], [48, 10, PHASE.update]]);
    expect(out).toEqual([true, false, false]);
    expect(tail).toBeNull();
  });

  test("a swipe the other way passes at once", () => {
    const { tail, out } = tailRun(folded(0, 1), [[8, 20, PHASE.momentum], [16, -14, PHASE.update]]);
    expect(out).toEqual([true, false]);
    expect(tail).toBeNull();
  });

  test("after a pause the next frame is fresh", () => {
    const { out } = tailRun(folded(0, 1), [[TAIL_GAP_MS + 1, 20, PHASE.momentum]]);
    expect(out).toEqual([false]);
  });

  test("without phases, a decaying tail is swallowed and a fresh flick passes", () => {
    const decay = flick(0, 40, { rise: 0, decay: 0.92, until: 4, sign: 1 }).filter(([t]) => t < 220);
    const events = decay.concat(flick(220, 45, { sign: 1 }));
    let tail = folded(-1, 1);
    const kept = [];
    let freshAt = -1;
    for (const [t, dy] of events) {
      const r = swallow(tail, t, dy);
      tail = r.tail;
      if (r.swallow) kept.push(t);
      else if (freshAt < 0) freshAt = t;
      if (!tail) break;
    }
    expect(kept.length).toBeGreaterThan(decay.length - 1);
    expect(freshAt).toBeGreaterThanOrEqual(220);
    expect(tail).toBeNull();
  });

  test("without phases, a tail never outlives its longest gesture", () => {
    let tail = folded(0, 1);
    let last = true;
    for (let t = 8; t <= TAIL_MAX_MS + 16; t += 8) { const r = swallow(tail, t, 6); tail = r.tail; last = r.swallow; if (!tail) break; }
    expect(last).toBe(false);
    expect(tail).toBeNull();
  });

  test("a fresh flick after the tail still steps the capsules", () => {
    const { tail } = tailRun(folded(0, 1), [[8, 20, PHASE.momentum], [200, 4, PHASE.begin]]);
    expect(tail).toBeNull();
    let s = rest();
    let stepped = 0;
    for (const [t, dy] of flick(200, 40)) { const r = feed(s, t, dy, THRESHOLD); s = r.state; if (r.step) stepped++; }
    expect(stepped).toBe(1);
  });
});
