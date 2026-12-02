import { test, expect } from 'bun:test';
import { readFileSync } from 'node:fs';
import { functions } from '../helpers/qml.mjs';

const read = p => readFileSync(new URL('../../' + p, import.meta.url), 'utf8');

function spring(over = {}) {
  const s = functions('shell/components/Spring.qml', ['wake', 'replay', 'step', 'settle'], {
    Theme: { reduceMotion: false }, tier: { stiffness: 380, damping: 39 }, target: 1, value: 1, velocity: 0, epsilon: 0.005, settled: true, ...over,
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

test('replay mid-flight never jumps the value up, and keeps playing', () => {
  const s = spring({ value: 0.2, velocity: 3, settled: false });
  s.replay(0.4);
  expect(s.value).toBe(0.2);
  expect(s.settled).toBe(false);
  run(s);
  expect(s.value).toBe(1);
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

test('the three page swaps replay their spring from 40 % instead of re-setting a target that is already 1', () => {
  expect(read('shell/components/Spring.qml')).toMatch(/onValueChanged: wake\(\)/);
  for (const [file, id] of [['shell/modules/island/SettingsPanel.qml', 'pageSpring'], ['shell/modules/island/SweepPanel.qml', 'tabSpring'], ['shell/modules/island/WelcomePanel.qml', 'swapSpring']]) {
    const src = read(file);
    expect(src, file).toContain(id + '.replay(0.4)');
    expect(src, file).not.toContain(id + '.target = 1');
  }
});
