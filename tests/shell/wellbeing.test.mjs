import { describe, expect, test } from 'bun:test';
import { readFileSync } from 'node:fs';
import * as W from '../../shell/services/wellbeing.mjs';

const read = p => readFileSync(new URL('../../' + p, import.meta.url), 'utf8');
const MIN = 60 * 1000;
const opts = { enabled: true, holdOff: false, breakMins: 50 };

const tick = (s, from, to) => {
  for (let t = from + W.TICK_MS; t <= to; t += W.TICK_MS) W.advance(s, t);
  return s;
};
const mins = s => Math.round(s.activeMs / MIN);

describe('wellbeing break tracking', () => {
  test('create starts clean, here or away', () => {
    expect(W.create(1000)).toEqual({ activeMs: 0, away: false, awaySince: 0, lastAt: 1000, lastNudge: 0 });
    expect(W.create(1000, true)).toEqual({ activeMs: 0, away: true, awaySince: 1000, lastAt: 1000, lastNudge: 0 });
  });

  test('four hours away then 18 minutes back is 18 minutes on screen, not 4 h 13 min', () => {
    const s = W.create(0);
    tick(s, 0, 35 * MIN);
    W.setAway(s, 35 * MIN, true, 5 * MIN);
    expect(mins(s)).toBe(30);
    tick(s, 35 * MIN, 35 * MIN + 253 * MIN);
    expect(mins(s)).toBe(30);
    const back = 35 * MIN + 253 * MIN;
    W.setAway(s, back, false);
    expect(s.activeMs).toBe(0);
    tick(s, back, back + 18 * MIN);
    const n = W.shouldNudgeBreak(s, back + 18 * MIN, opts);
    expect(n).toEqual({ show: false, mins: 18 });
  });

  test('a 2 minute screensaver pauses the count and never adds the away minutes', () => {
    const s = W.create(0);
    tick(s, 0, 40 * MIN);
    W.setAway(s, 41 * MIN, true, MIN);
    expect(mins(s)).toBe(40);
    W.advance(s, 42 * MIN);
    W.setAway(s, 43 * MIN, false);
    expect(mins(s)).toBe(40);
    tick(s, 43 * MIN, 52 * MIN);
    expect(W.shouldNudgeBreak(s, 52 * MIN, opts).show).toBe(false);
    W.advance(s, 53 * MIN);
    const n = W.shouldNudgeBreak(s, 53 * MIN, opts);
    expect(n).toEqual({ show: true, mins: 50, text: '50 min on screen' });
  });

  test('the quiet minutes before idle fired are taken back, and five of them are a break', () => {
    const s = W.create(0);
    tick(s, 0, 25 * MIN);
    W.setAway(s, 25 * MIN, true, 5 * MIN);
    expect(mins(s)).toBe(20);
    expect(s.awaySince).toBe(20 * MIN);
    W.setAway(s, 26 * MIN, false);
    expect(s.activeMs).toBe(0);
  });

  test('a backdate is clamped to an hour and never below zero time', () => {
    const s = W.create(0);
    tick(s, 0, 3 * MIN);
    W.setAway(s, 3 * MIN, true, 10 * 3600 * 1000);
    expect(s.activeMs).toBe(0);
    expect(s.awaySince).toBe(0);
    const t = W.create(0);
    tick(t, 0, 90 * MIN);
    W.setAway(t, 90 * MIN, true, 10 * 3600 * 1000);
    expect(mins(t)).toBe(30);
    expect(t.awaySince).toBe(30 * MIN);
    const u = W.create(0);
    tick(u, 0, 10 * MIN);
    W.setAway(u, 10 * MIN, true, -5000);
    expect(mins(u)).toBe(10);
  });

  test('a suspend with no idle edge never counts, and a long one is a break', () => {
    const s = W.create(0);
    tick(s, 0, 30 * MIN);
    W.advance(s, 30 * MIN + 3 * MIN);
    expect(mins(s)).toBe(30);
    W.advance(s, 33 * MIN + 2 * 3600 * 1000);
    expect(s.activeMs).toBe(0);
    expect(s.lastNudge).toBe(0);
  });

  test('time going backwards adds nothing and the next tick counts from now', () => {
    const s = W.create(10 * MIN);
    W.advance(s, 5 * MIN);
    expect(s.activeMs).toBe(0);
    W.advance(s, 6 * MIN);
    expect(mins(s)).toBe(1);
  });

  test('a short lock pauses, a long lock resets', () => {
    const s = W.create(0);
    tick(s, 0, 30 * MIN);
    W.setAway(s, 30 * MIN, true, 0);
    tick(s, 30 * MIN, 31 * MIN);
    W.setAway(s, 31 * MIN, false);
    expect(mins(s)).toBe(30);
    tick(s, 31 * MIN, 40 * MIN);
    W.setAway(s, 40 * MIN, true, 0);
    tick(s, 40 * MIN, 50 * MIN);
    W.setAway(s, 50 * MIN, false);
    expect(s.activeMs).toBe(0);
  });

  test('setAway to the same side only advances', () => {
    const s = W.create(0);
    W.setAway(s, MIN, false);
    expect(mins(s)).toBe(1);
    W.setAway(s, 2 * MIN, true);
    W.setAway(s, 3 * MIN, true);
    expect(s.awaySince).toBe(2 * MIN);
    expect(mins(s)).toBe(2);
  });

  test('one nudge per active stretch, never while away, held off or disabled', () => {
    const s = W.create(0);
    tick(s, 0, 60 * MIN);
    expect(W.shouldNudgeBreak(s, 60 * MIN, { ...opts, enabled: false }).show).toBe(false);
    expect(W.shouldNudgeBreak(s, 60 * MIN, { ...opts, holdOff: true }).show).toBe(false);
    const first = W.shouldNudgeBreak(s, 60 * MIN, opts);
    expect(first).toEqual({ show: true, mins: 60, text: '1 h on screen' });
    tick(s, 60 * MIN, 79 * MIN);
    expect(W.shouldNudgeBreak(s, 79 * MIN, opts).show).toBe(false);
    W.advance(s, 80 * MIN);
    expect(W.shouldNudgeBreak(s, 80 * MIN, opts).show).toBe(false);
    W.setAway(s, 81 * MIN, true, 0);
    expect(W.shouldNudgeBreak(s, 200 * MIN, opts).show).toBe(false);
    W.setAway(s, 200 * MIN, false);
    tick(s, 200 * MIN, 249 * MIN);
    expect(W.shouldNudgeBreak(s, 249.75 * MIN, opts).show).toBe(false);
    expect(W.shouldNudgeBreak(s, 250 * MIN, opts).show).toBe(true);
  });

  test('breakMins under 20 is held at 20', () => {
    const s = W.create(0);
    tick(s, 0, 19 * MIN);
    expect(W.shouldNudgeBreak(s, 19 * MIN, { ...opts, breakMins: 5 }).show).toBe(false);
    W.advance(s, 20 * MIN);
    expect(W.shouldNudgeBreak(s, 20 * MIN, { ...opts, breakMins: 5 }).show).toBe(true);
  });

  test('rest starts the count again', () => {
    const s = W.create(0);
    tick(s, 0, 45 * MIN);
    s.lastNudge = 40 * MIN;
    W.rest(s, 45 * MIN);
    expect(s).toMatchObject({ activeMs: 0, lastNudge: 0, lastAt: 45 * MIN });
  });

  test('formatOnScreen has no double space', () => {
    expect(W.formatOnScreen(50)).toBe('50 min on screen');
    expect(W.formatOnScreen(60)).toBe('1 h on screen');
    expect(W.formatOnScreen(75)).toBe('1 h 15 min on screen');
    expect(W.formatOnScreen(120)).toBe('2 h on screen');
    expect(W.formatOnScreen(253)).toBe('4 h 13 min on screen');
  });
});

describe('wellbeing wiring', () => {
  const qml = read('shell/services/Wellbeing.qml');
  test('break and sleep follow the same attention as Screen Time', () => {
    expect(qml).toContain('Saver.showing || Saver.screensOff || Saver.locked || (Idle.stWant.idle && Idle.stWant.watching === "")');
    expect(qml).toContain('W.setAway(track, now, away, backMs)');
    expect(qml).not.toContain('timeout: 300');
    expect(qml).toMatch(/holdOff \|\| root\.away \|\| here\.isIdle/);
  });
  test('a lock never wipes real time on its own', () => {
    expect(read('shell/modules/lock/Lock.qml')).not.toContain('Wellbeing.rested()');
  });
  test('the welcome back counts from the start of the whole absence', () => {
    const m = read('shell/services/Moments.qml');
    expect(m).toContain('readonly property bool screenAway: Saver.showing || Saver.screensOff || Saver.locked');
    expect(m).toContain('const from = awaySince > 0 ? Math.min(awaySince, since) : since;');
    expect(m).toContain('if (recap(from)) return;');
  });
});
