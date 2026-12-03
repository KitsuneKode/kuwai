import { expect, test } from 'bun:test';
import { MINUTE, needs, startDelay, retake } from './stagepace.mjs';

const ROLL = 420;
const at = (second) => 1_800_000_000_000 - (1_800_000_000_000 % MINUTE) + second * 1000;

test('a scene starts at once when the minute will not turn while it is staged', () => {
  expect(startDelay({}, at(10), ROLL)).toBe(60);
  expect(startDelay({ window: true, settle: 1400, lateSettle: 70 }, at(55), ROLL)).toBe(60);
});

test('a scene that would see the clock roll waits until the digits have rolled', () => {
  const scene = { window: true, settle: 1400, lateSettle: 70 };
  const wait = startDelay(scene, at(58), ROLL);
  expect(wait).toBe(2000 + ROLL + 600);
  expect((at(58) + wait) % MINUTE).toBeGreaterThan(ROLL);
  expect(MINUTE - ((at(58) + wait) % MINUTE)).toBeGreaterThan(needs(scene));
});

test('what a scene needs counts its settle, its late change and its dialog', () => {
  expect(needs({})).toBe(700 + 1500);
  expect(needs({ window: true })).toBe(900 + 1500);
  expect(needs({ settle: 1400, lateSettle: 70, open: ['ask', []] })).toBe(1400 + 70 + 600 + 1500);
});

test('a frame that moved between its facts and its picture is taken again, three times at most', () => {
  expect(retake(false, 0, 'a', 'b')).toBe(true);
  expect(retake(false, 2, 'a', 'b')).toBe(true);
  expect(retake(false, 3, 'a', 'b')).toBe(false);
  expect(retake(false, 0, 'a', 'a')).toBe(false);
});

test('a scene caught mid-change on purpose is never retaken', () => {
  expect(retake(true, 0, 'a', 'b')).toBe(false);
});
