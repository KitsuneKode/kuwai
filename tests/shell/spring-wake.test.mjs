import { test, expect } from 'bun:test';
import { readFileSync } from 'node:fs';
import { functions } from '../helpers/qml.mjs';

const read = p => readFileSync(new URL('../../' + p, import.meta.url), 'utf8');

function spring(over = {}) {
  const s = functions('shell/components/Spring.qml', ['wake', 'replay', 'step', 'settle', 'recover'], {
    Theme: { reduceMotion: false, springStallMs: 85, springGiveUpMs: 2000 }, tier: { stiffness: 380, damping: 39 }, target: 1, value: 1, velocity: 0, epsilon: 0.005, settled: true,
    lastTickMs: 0, movedMs: 0, ...over,
  });
  return s;
}

function run(s) {
  let t = 0;
  const seen = [];
  while (!s.settled && t < 3) { s.step(1 / 60); t += 1 / 60; seen.push(s.value); }
  return { t, seen };
}

test('a page swap that pulls the value back with the target unchanged still plays to the end (Settings sat at 40 %)', () => {
  const s = spring();
  s.value = 0.4;
  s.wake();
  expect(s.settled).toBe(false);
  run(s);
  expect(s.settled).toBe(true);
  expect(s.value).toBe(1);
});

test('replay wakes a settled spring by itself and animates 0.4 to 1, every swap', () => {
  const s = spring();
  for (let swap = 0; swap < 3; swap++) {
    s.replay(0.4);
    expect(s.value).toBe(0.4);
    expect(s.settled).toBe(false);
    const { t, seen } = run(s);
    expect(seen.length).toBeGreaterThan(2);
    expect(seen[0]).toBeGreaterThan(0.4);
    expect(seen[0]).toBeLessThan(1);
    expect(t).toBeLessThan(1);
    expect(s.settled).toBe(true);
    expect(s.value).toBe(1);
  }
});

test('replay mid-flight never jumps up or snaps backward, and keeps playing', () => {
  const low = spring({ value: 0.2, velocity: 3, settled: false });
  low.replay(0.4);
  expect(low.value).toBe(0.2);
  expect(low.settled).toBe(false);
  run(low);
  expect(low.value).toBe(1);

  const high = spring();
  high.replay(0.4);
  for (let i = 0; i < 3; i++) high.step(1 / 60);
  const mid = high.value;
  expect(mid).toBeGreaterThan(0.4);
  expect(high.settled).toBe(false);
  high.replay(0.4);
  expect(high.value).toBe(mid);
  expect(high.settled).toBe(false);
  run(high);
  expect(high.value).toBe(1);
});

test('a value already at its target, or reduced motion, does not wake a spring', () => {
  const at = spring();
  at.value = 1;
  at.wake();
  expect(at.settled).toBe(true);
  const still = spring({ Theme: { reduceMotion: true } });
  still.value = 0.4;
  still.wake();
  expect(still.settled).toBe(true);
  const calm = spring({ Theme: { reduceMotion: true } });
  calm.replay(0.4);
  expect(calm.value).toBe(1);
  expect(calm.settled).toBe(true);
});

test('the page swaps replay their spring from 40 % instead of re-setting a target that is already 1', () => {
  expect(read('shell/components/Spring.qml')).toMatch(/onValueChanged: wake\(\)/);
  for (const [file, id] of [['shell/modules/island/SettingsPanel.qml', 'pageSpring'], ['shell/modules/island/WelcomePanel.qml', 'swapSpring']]) {
    const src = read(file);
    expect(src, file).toContain(id + '.replay(0.4)');
    expect(src, file).not.toContain(id + '.target = 1');
  }
});

test('a frame with no time, negative time or NaN never corrupts the spring or moves it', () => {
  for (const dt of [NaN, 0, -1 / 60, Infinity, -Infinity, undefined]) {
    const s = spring({ value: 0.3, velocity: 2, settled: false, lastTickMs: Date.now() + 1000 });
    s.step(dt);
    expect(Number.isFinite(s.value), String(dt)).toBe(true);
    expect(Number.isFinite(s.velocity), String(dt)).toBe(true);
    expect(s.value, String(dt)).toBe(0.3);
    expect(s.velocity, String(dt)).toBe(2);
    expect(s.settled, String(dt)).toBe(false);
  }
});

test('a frame with no time still advances by the wall clock since the last real tick', () => {
  const s = spring({ value: 0.3, settled: false, lastTickMs: Date.now() - 30 });
  s.step(NaN);
  expect(s.value).toBeGreaterThan(0.3);
  expect(s.value).toBeLessThan(1.05);
  expect(Number.isFinite(s.velocity)).toBe(true);
});

test('a corrupted value or velocity lands on the target instead of spreading NaN', () => {
  const s = spring({ value: NaN, velocity: NaN, settled: false });
  s.step(1 / 60);
  expect(Number.isFinite(s.value)).toBe(true);
  expect(Number.isFinite(s.velocity)).toBe(true);
  run(s);
  expect(s.settled).toBe(true);
  expect(s.value).toBe(1);
});

test('one long main-thread hitch keeps its wall time instead of stuttering, and stays stable', () => {
  const hitch = spring({ value: 0, settled: false });
  hitch.step(0.1);
  const frames = spring({ value: 0, settled: false });
  for (let i = 0; i < 6; i++) frames.step(1 / 60);
  expect(Math.abs(hitch.value - frames.value)).toBeLessThan(0.02);
  const stiff = spring({ value: 0, settled: false, tier: { stiffness: 13300, damping: 231 } });
  stiff.step(0.5);
  expect(Number.isFinite(stiff.value)).toBe(true);
  expect(stiff.value).toBeGreaterThan(0.9);
  expect(stiff.value).toBeLessThan(1.05);
});

test('a spring whose frames stopped arriving is carried to rest by the watchdog (the launcher froze at 82 %)', () => {
  const s = spring({ value: 0.82, velocity: 0, settled: false });
  let ticks = 0;
  while (!s.settled && ticks < 40) {
    s.lastTickMs = Date.now() - 90;
    s.movedMs = Date.now();
    s.recover(Date.now());
    ticks++;
    expect(Number.isFinite(s.value)).toBe(true);
  }
  expect(s.settled).toBe(true);
  expect(s.value).toBe(1);
  expect(ticks).toBeLessThan(20);
});

test('the watchdog leaves a spring alone while frames are arriving, and does nothing at rest', () => {
  const live = spring({ value: 0.5, settled: false, lastTickMs: Date.now(), movedMs: Date.now() });
  live.recover(Date.now());
  expect(live.value).toBe(0.5);
  const rest = spring({ value: 1, settled: true, lastTickMs: Date.now() - 5000, movedMs: Date.now() - 5000 });
  rest.recover(Date.now());
  expect(rest.value).toBe(1);
  expect(rest.settled).toBe(true);
});

test('a spring that cannot settle gives up and lands on its target after two seconds without a new target', () => {
  const s = spring({ value: 0.4, velocity: 1, settled: false, lastTickMs: Date.now(), movedMs: Date.now() - 2500 });
  s.recover(Date.now());
  expect(s.settled).toBe(true);
  expect(s.value).toBe(1);
  expect(s.velocity).toBe(0);
});

test('the watchdog only exists while the spring moves, and remembers when it woke', () => {
  const src = read('shell/components/Spring.qml');
  expect(src).toMatch(/readonly property Timer watchdog: Timer \{\n\s*interval: Theme\.springWatchMs\n\s*repeat: true\n\s*running: !s\.settled && s\.alive\n\s*onTriggered: if \(s\.alive && typeof s\.recover === "function"\) s\.recover\(Date\.now\(\)\)/);
  expect(src).toMatch(/onSettledChanged: if \(!settled\) \{ lastTickMs = Date\.now\(\); movedMs = lastTickMs; \}/);
  expect(src).toMatch(/onTriggered: if \(s\.alive && typeof s\.step === "function"\) s\.step\(frameTime\)/);
  expect(src).toMatch(/let t = Math\.min\(given, 0\.12\);/);
  expect(src).toMatch(/const h = Math\.min\(t, 0\.002\);/);
});

test("a direct landing rejects outgoing momentum and stops a fast swipe at rest", () => {
  for (const hz of [30, 60, 120, 165, 200]) {
    for (const velocity of [7000, -36000]) {
      const s = spring({value:220, target:34, velocity, settled:false, monotonic:true, tier:{stiffness:900, damping:60}, epsilon:0.3});
      for (let i=0; i<hz && !s.settled; i++) {
        const before = s.value;
        s.step(1/hz);
        expect(s.value).toBeLessThanOrEqual(before);
        expect(s.value).toBeGreaterThanOrEqual(34);
      }
      expect(s.settled).toBe(true);
      expect(s.value).toBe(34);
    }
  }
});
