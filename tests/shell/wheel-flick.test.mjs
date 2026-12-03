import { describe, expect, test } from "bun:test";
import { feed, rest } from "../../shell/modules/island/wheelFlick.mjs";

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
