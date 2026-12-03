import { expect, test } from 'bun:test';
import { readFileSync } from 'node:fs';

const src = readFileSync(new URL('../../lib/koipond/interactive.jsx', import.meta.url), 'utf8');
const consts = src.slice(src.indexOf('const SPLASH_COOLDOWN_MS'), src.indexOf('const VERT'));
const clampDef = 'const clamp = (v, lo, hi) => (v < lo ? lo : v > hi ? hi : v);';
const body = src.slice(src.indexOf('function createPondController('), src.indexOf('\nfunction mountPond()'));
const { createVsyncPacer, createPondController } = new Function(
  `${consts}\n${clampDef}\n${body}\nreturn { createVsyncPacer, createPondController };`,
)();

const RATES = [60, 120, 144, 165, 200, 240];
const EXPECTED_K = { 60: 2, 120: 4, 144: 4, 165: 5, 200: 6, 240: 8 };

function rng(seed) {
  let s = seed >>> 0;
  return () => {
    s = (s * 1664525 + 1013904223) >>> 0;
    return s / 2 ** 32;
  };
}

function ticks(hz, seconds, { jitterMs = 0, seed = 7, drop = () => false } = {}) {
  const period = 1000 / hz;
  const rand = rng(seed);
  const out = [];
  for (let i = 1; i <= Math.round(seconds * hz); i++) {
    if (drop(i)) continue;
    out.push(1000 + i * period + (rand() * 2 - 1) * jitterMs);
  }
  return out;
}

function runPacer(stamps, fps, warm = 40) {
  const pacer = createVsyncPacer(fps);
  const draws = [];
  stamps.forEach((t, i) => {
    const ms = pacer.tick(t);
    if (ms > 0 && i >= warm) draws.push({ t, ms });
  });
  return { pacer, draws };
}

function oldLimiter(stamps, targetFps) {
  let nextRenderAt = 0;
  const draws = [];
  for (const t of stamps) {
    const frameMs = 1000 / targetFps;
    if (nextRenderAt > 0 && t < nextRenderAt - 1.5) continue;
    nextRenderAt = nextRenderAt === 0 || t - nextRenderAt > frameMs * 2 ? t + frameMs : nextRenderAt + frameMs;
    draws.push(t);
  }
  return draws;
}

const vsyncsBetween = (times, hz) => times.slice(1).map((t, i) => Math.round((t - times[i]) / (1000 / hz)));
const stats = xs => {
  const mean = xs.reduce((a, b) => a + b, 0) / xs.length;
  return { mean, sd: Math.sqrt(xs.reduce((a, b) => a + (b - mean) ** 2, 0) / xs.length) };
};

for (const hz of RATES) {
  test(`${hz} Hz at 30: every drawn frame lasts exactly ${EXPECTED_K[hz]} vsyncs`, () => {
    const { pacer, draws } = runPacer(ticks(hz, 5), 30);
    const k = EXPECTED_K[hz];
    expect(pacer.every()).toBe(k);
    expect(pacer.refreshHz()).toBeCloseTo(hz, 6);
    const gaps = vsyncsBetween(draws.map(d => d.t), hz);
    expect(gaps.length).toBeGreaterThan(100);
    expect(new Set(gaps)).toEqual(new Set([k]));
    for (const d of draws) expect(d.ms).toBeCloseTo((k * 1000) / hz, 6);
  });

  test(`${hz} Hz at 30 with rAF jitter up to ±1.2 ms: still exactly ${EXPECTED_K[hz]} vsyncs, even sim steps`, () => {
    const jitterMs = Math.min(1.2, 1000 / hz / 5);
    const { pacer, draws } = runPacer(ticks(hz, 8, { jitterMs, seed: hz }), 30);
    const k = EXPECTED_K[hz];
    expect(pacer.every()).toBe(k);
    expect(Math.abs(pacer.refreshHz() - hz) / hz).toBeLessThan(0.02);
    expect(new Set(vsyncsBetween(draws.map(d => d.t), hz))).toEqual(new Set([k]));
    const { mean, sd } = stats(draws.map(d => d.ms));
    expect(Math.abs(mean - (k * 1000) / hz)).toBeLessThan(0.1);
    expect(sd / mean).toBeLessThan(0.01);
  });
}

test('the old time-threshold limiter alternates vsync counts at 165 and 200 Hz', () => {
  const g165 = vsyncsBetween(oldLimiter(ticks(165, 5), 30), 165);
  const g200 = vsyncsBetween(oldLimiter(ticks(200, 5), 30), 200);
  expect(new Set(g165)).toEqual(new Set([5, 6]));
  expect(new Set(g200)).toEqual(new Set([6, 7]));
  const offBy = (gs, k) => gs.filter(g => g !== k).length / gs.length;
  expect(offBy(g165, 6)).toBeGreaterThan(0.3);
  expect(offBy(g200, 7)).toBeGreaterThan(0.3);
});

test('60 stays available: k = floor(refresh / 60)', () => {
  for (const [hz, k] of [[60, 1], [120, 2], [144, 2], [165, 2], [200, 3], [240, 4]]) {
    const { pacer, draws } = runPacer(ticks(hz, 3), 60);
    expect(pacer.every()).toBe(k);
    expect(new Set(vsyncsBetween(draws.map(d => d.t), hz))).toEqual(new Set([k]));
  }
  const pacer = createVsyncPacer(30);
  for (const t of ticks(165, 1)) pacer.tick(t);
  expect(pacer.every()).toBe(5);
  pacer.setTarget(60);
  expect(pacer.every()).toBe(2);
});

test('59.94 and 119.88 Hz still divide evenly', () => {
  expect(runPacer(ticks(59.94, 2), 30).pacer.every()).toBe(2);
  expect(runPacer(ticks(119.88, 2), 30).pacer.every()).toBe(4);
});

test('a refresh change (165 Hz output to a 60 Hz one) is re-measured within a few ticks', () => {
  const pacer = createVsyncPacer(30);
  let t = 1000;
  for (let i = 0; i < 200; i++) pacer.tick((t += 1000 / 165));
  expect(pacer.every()).toBe(5);
  let ticked = 0;
  while (pacer.every() !== 2 && ticked < 40) {
    pacer.tick((t += 1000 / 60));
    ticked++;
  }
  expect(pacer.every()).toBe(2);
  expect(ticked).toBeLessThanOrEqual(17);
});

test('a missed vsync never shortens the next frame', () => {
  const stamps = ticks(165, 5, { drop: i => i % 97 === 0 });
  const { draws } = runPacer(stamps, 30);
  const gaps = vsyncsBetween(draws.map(d => d.t), 165);
  expect(Math.min(...gaps)).toBe(5);
  expect(gaps.filter(g => g !== 5).length / gaps.length).toBeLessThan(0.05);
  for (let i = 1; i < draws.length; i++) {
    expect(draws[i].ms).toBeCloseTo(draws[i].t - draws[i - 1].t, 6);
  }
});

function controller(fps) {
  let rafCb = null;
  const sim = { t: 0, steps: [] };
  const draws = [];
  const pond = {
    w: 1600, h: 900, pointer: { x: 0, y: 0, inside: false, speed: 0, still: 0 },
    current: { x: 0, y: 0 }, sparks: [],
    splash() {}, feed() {}, ripple() {},
    step(dt) { sim.t += dt; sim.steps.push(dt); },
    setFishSize() {}, setFishCount() {}, setPadCount() {}, setPetalCount() {},
  };
  const ctrl = createPondController({
    pond,
    getRect: () => ({ left: 0, top: 0, width: 1600, height: 900 }),
    getFishSizeRatio: () => 0.04,
    setFishSizeRatio: () => {},
    isContextLost: () => false,
    onLookChange: () => {},
    drawGpuPass: dt => draws.push(dt),
    requestFrame: cb => { rafCb = cb; return 1; },
    cancelFrame: () => { rafCb = null; },
    nowMs: () => 0,
    initialPaused: false,
    initialFps: fps,
    reduced: false,
  });
  const run = stamps => {
    for (const t of stamps) {
      const cb = rafCb;
      rafCb = null;
      if (cb) cb(t);
    }
  };
  return { ctrl, sim, draws, run };
}

test('the simulation stays time-based: fish cover the same ground at any k', () => {
  for (const hz of RATES) {
    for (const fps of [30, 60]) {
      const c = controller(fps);
      c.ctrl.startLoop();
      c.run(ticks(hz, 10, { jitterMs: Math.min(1.2, 1000 / hz / 5), seed: hz + fps }));
      expect(Math.abs(c.sim.t - 10) / 10).toBeLessThan(0.01);
      expect(Math.max(...c.sim.steps)).toBeLessThanOrEqual(1 / 60 + 1e-9);
      const settled = c.draws.slice(40);
      const { mean, sd } = stats(settled);
      expect(sd / mean).toBeLessThan(0.01);
      const k = c.ctrl.koi.pacing().every;
      expect(mean).toBeCloseTo(k / hz, 3);
    }
  }
});

test('the live pond defaults to 30, not 60', () => {
  expect(src).toMatch(/const POND_FPS = 30;/);
  expect(src).toMatch(/fps: POND_FPS/);
  expect(src).toMatch(/initialFps: settings\.fps > 0 \? settings\.fps : POND_FPS/);
  expect(createVsyncPacer(0).every()).toBe(1);
  const pacer = createVsyncPacer(undefined);
  for (const t of ticks(165, 1)) pacer.tick(t);
  expect(pacer.every()).toBe(5);
});
