import { test, expect } from 'bun:test';
import { readFileSync } from 'node:fs';
import { FEELS, ratio, tuned } from '../../shell/config/feel.mjs';
import { functions } from '../helpers/qml.mjs';

const read = p => readFileSync(new URL('../../' + p, import.meta.url), 'utf8');
const TIERS = [[3329, 115], [1069, 57.5], [300, 22.5], [300, 27.7], [560, 47.3], [900, 60]].map(([stiffness, damping]) => ({ stiffness, damping, exitMs: 120 }));

function furthest(tier) {
  const s = functions('shell/components/Spring.qml', ['wake', 'step', 'settle'], {
    Theme: { reduceMotion: false }, tier, target: 1, value: 0, velocity: 0, epsilon: 0.0005, settled: false, lastTickMs: 0, movedMs: 0 });
  let most = 0, t = 0;
  while (!s.settled && t < 3) { s.step(1 / 60); t += 1 / 60; most = Math.max(most, s.value); }
  return { most, t };
}

test('Natural is exactly what it was, and an unknown feel is Natural', () => {
  for (const t of TIERS) { expect(tuned(t, 'natural')).toBe(t); expect(tuned(t, 'wild')).toBe(t); }
  const theme = read('shell/config/Theme.qml');
  expect(theme).toContain('springModerate: Feel.tuned({ stiffness: 3329, damping: 115, exitMs: 120 }, Settings.motionFeel)');
});

test('Calm never goes past its goal and still arrives within half a second longer', () => {
  for (const t of TIERS) {
    const calm = furthest(tuned(t, 'calm')), was = furthest(t);
    expect(calm.most).toBeLessThan(1.001);
    expect(calm.t - was.t).toBeLessThan(0.5);
    expect(tuned(t, 'calm').exitMs).toBe(120);
  }
});

test('Lively goes past by a little, never by more than an eighth, unless the spring already did', () => {
  for (const t of TIERS) {
    const lively = furthest(tuned(t, 'lively')).most;
    expect(lively).toBeGreaterThanOrEqual(furthest(t).most);
    expect(lively).toBeLessThan(Math.max(1.125, furthest(t).most + 0.06));
    expect(ratio(tuned(t, 'lively'))).toBeGreaterThanOrEqual(0.55 - 1e-9);
  }
});

test('Something that leaves never bounces', () => {
  for (const t of TIERS) expect(tuned(t, 'lively', true)).toBe(t);
  expect(read('shell/config/Theme.qml')).toMatch(/surfaceOut: Feel\.tuned\(.*, true\)/);
});

test('the setting names the three feels', () => {
  const row = JSON.parse(read('shell/config/settings-schema.json')).settings.find(s => s.key === 'motionFeel');
  expect(row.enum).toEqual([...FEELS]);
});
