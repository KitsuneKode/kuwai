import { test, expect } from 'bun:test';
import { readFileSync } from 'node:fs';
import { functions } from '../helpers/qml.mjs';

const read = p => readFileSync(new URL('../../' + p, import.meta.url), 'utf8');

function spring(over = {}) {
  const s = functions('shell/components/Spring.qml', ['wake', 'step', 'settle'], {
    Theme: { reduceMotion: false }, tier: { stiffness: 380, damping: 39 }, target: 1, value: 1, velocity: 0, epsilon: 0.005, settled: true, ...over,
  });
  return s;
}

function run(s) {
  let t = 0;
  while (!s.settled && t < 3) { s.step(1 / 60); t += 1 / 60; }
  return t;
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

test('a value already at its target, or reduced motion, does not wake a spring', () => {
  const at = spring();
  at.value = 1;
  at.wake();
  expect(at.settled).toBe(true);
  const still = spring({ Theme: { reduceMotion: true } });
  still.value = 0.4;
  still.wake();
  expect(still.settled).toBe(true);
});

test('Spring wakes on every value change; the three page swaps that pull a value back rely on it', () => {
  expect(read('shell/components/Spring.qml')).toMatch(/onValueChanged: wake\(\)/);
  for (const [file, id] of [['shell/modules/island/SettingsPanel.qml', 'pageSpring'], ['shell/modules/island/SweepPanel.qml', 'tabSpring'], ['shell/modules/island/WelcomePanel.qml', 'swapSpring']]) {
    expect(read(file), file).toMatch(new RegExp(id + '\\.value = Math\\.min\\(' + id + '\\.value, 0\\.4\\)'));
  }
});
