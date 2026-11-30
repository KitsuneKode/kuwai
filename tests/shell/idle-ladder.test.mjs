import { expect, test } from 'bun:test';
import { readFileSync } from 'node:fs';
import { ladder, afterText, fadeLead, longIdle, lockedOffAfter, caffeineUntil, caffeineRead, caffeineOver } from '../../shell/services/idleLadder.mjs';

const read = p => readFileSync(new URL('../../' + p, import.meta.url), 'utf8');
const schema = JSON.parse(read('shell/config/settings-schema.json'));
const def = k => schema.settings.find(e => e.key === k).default;
const defaults = battery => ({
  battery,
  dim: def(battery ? 'idleDimBattery' : 'idleDimAc'),
  off: def(battery ? 'idleOffBattery' : 'idleOffAc'),
  lock: def(battery ? 'idleLockBattery' : 'idleLockAc'),
  sleep: def(battery ? 'idleSleepBattery' : 'idleSleepAc'),
  saverMins: def('screensaverMins'),
  saverWhen: def('screensaverWhen'),
  saverBattery: def('screensaverBattery'),
  caffeine: false,
  awake: false,
  awakeLock: def('idleAwakeLockMins') * 60,
});

test('the default ladder runs saver, dim, fade, screens off, lock, in that order', () => {
  for (const battery of [false, true]) {
    const l = ladder(defaults(battery));
    expect(l.saver).toBeGreaterThan(0);
    expect(l.saver).toBeLessThanOrEqual(l.dim);
    expect(l.dim).toBeLessThan(l.fade);
    expect(l.fade).toBe(l.off - fadeLead);
    expect(l.off).toBeLessThan(l.lock);
    if (l.sleep) expect(l.lock).toBeLessThan(l.sleep);
  }
});

test('the chart in docs/IDLE.md is the defaults', () => {
  expect(ladder(defaults(false))).toMatchObject({ saver: 120, dim: 180, fade: 225, off: 240, lock: 300, sleep: 0, lockAnyway: 3600 });
  expect(ladder(defaults(true))).toMatchObject({ saver: 60, dim: 60, fade: 105, off: 120, lock: 180, sleep: 900, look: 'still' });
  const doc = read('docs/IDLE.md');
  for (const line of ['2:00', '3:00', '3:45', '4:00', '5:00', '1:00', '1:45', '15:00']) expect(doc).toContain(line);
});

test('the saver comes before the fade and no later than the dim', () => {
  for (const off of [0, 60, 120, 300, 900]) for (const lock of [0, 60, 180, 300]) for (const dim of [0, 30, 120]) for (const mins of [1, 3, 10]) {
    const l = ladder({ ...defaults(false), off, lock, dim, saverMins: mins });
    if (l.fade) expect(l.saver).toBeLessThan(l.fade);
    if (dim) expect(l.saver).toBeLessThanOrEqual(dim);
    expect(l.saver).toBeGreaterThanOrEqual(1);
  }
});

test('Caffeine and the other holds keep the screen as it is; the lock still comes after a long time away', () => {
  for (const hold of [{ caffeine: true }, { awake: true }]) {
    const l = ladder({ ...defaults(false), ...hold });
    expect([l.dim, l.fade, l.off, l.lock, l.sleep]).toEqual([0, 0, 0, 0, 0]);
    expect(l.lockAnyway).toBe(3600);
  }
  expect(ladder({ ...defaults(false), caffeine: true }).saver).toBe(0);
  expect(ladder({ ...defaults(false), caffeine: true, saverWhen: 'caffeine' }).saver).toBe(120);
  expect(ladder({ ...defaults(false), awake: true, saverWhen: 'caffeine' }).saver).toBe(0);
  expect(ladder({ ...defaults(false), lock: 0, caffeine: true }).lockAnyway).toBe(0);
  expect(ladder({ ...defaults(false), lock: 7200, awakeLock: 1800 }).lockAnyway).toBe(7200);
});

test('without Caffeine the "with Caffeine" saver never shows; off is off', () => {
  expect(ladder({ ...defaults(false), saverWhen: 'caffeine' }).saver).toBe(0);
  expect(ladder({ ...defaults(false), saverWhen: 'off' }).saver).toBe(0);
});

test('on battery the saver is the still look, or none', () => {
  expect(ladder(defaults(true)).look).toBe('still');
  expect(ladder({ ...defaults(true), saverBattery: 'same' }).look).toBe('same');
  expect(ladder({ ...defaults(true), saverBattery: 'off' }).saver).toBe(0);
  expect(ladder({ ...defaults(false), saverBattery: 'off' }).saver).toBeGreaterThan(0);
  expect(ladder(defaults(false)).look).toBe('same');
});

test('once locked, the screens go off after half a minute', () => {
  expect(lockedOffAfter).toBe(30);
  expect(ladder({ ...defaults(false), caffeine: true }).lockedOff).toBe(30);
});

test('the wait reads as hours, minutes and seconds', () => {
  expect(afterText(180)).toBe('3 min');
  expect(afterText(270)).toBe('4 min 30 s');
  expect(afterText(30)).toBe('30 s');
  expect(afterText(3600)).toBe('1 h');
  expect(afterText(5400)).toBe('1 h 30 min');
});

test('after an hour on the saver it goes to a clock on black, when nothing else ends it first', () => {
  expect(longIdle(60, 180, 0, 0)).toEqual({ at: 3600, action: 'clock' });
  expect(longIdle(0, 180, 0, 0)).toEqual({ at: 0, action: 'none' });
  expect(longIdle(60, 180, 0, 600)).toEqual({ at: 420, action: 'screens' });
  expect(longIdle(60, 180, 300, 0)).toEqual({ at: 120, action: 'none' });
  expect(longIdle(60, 120, 3600, 0)).toEqual({ at: 3480, action: 'none' });
});

test('Caffeine lasts an hour, until turned off, or while charging, and never past its end', () => {
  const now = 1_800_000_000_000;
  expect(caffeineUntil('hour', now)).toBe(now + 3600_000);
  expect(caffeineUntil('until', now)).toBe(0);
  expect(caffeineUntil('charging', now)).toBe(-1);
  expect(caffeineOver(now + 1000, now, false)).toBe(false);
  expect(caffeineOver(now, now, false)).toBe(true);
  expect(caffeineOver(0, now, true)).toBe(false);
  expect(caffeineOver(-1, now, false)).toBe(false);
  expect(caffeineOver(-1, now, true)).toBe(true);
});

test('a restart reads Caffeine back, and one that ran out while the shell was down stays off', () => {
  const now = 1_800_000_000_000;
  expect(caffeineRead('on\n', now, false)).toEqual({ on: true, until: 0 });
  expect(caffeineRead('off\n', now, false)).toEqual({ on: false, until: 0 });
  expect(caffeineRead('', now, false)).toEqual({ on: false, until: 0 });
  expect(caffeineRead(JSON.stringify({ on: true, until: now + 60_000 }), now, false)).toEqual({ on: true, until: now + 60_000 });
  expect(caffeineRead(JSON.stringify({ on: true, until: now - 1 }), now, false)).toEqual({ on: false, until: 0 });
  expect(caffeineRead(JSON.stringify({ on: true, until: -1 }), now, true)).toEqual({ on: false, until: 0 });
  expect(caffeineRead(JSON.stringify({ on: true, until: -1 }), now, false)).toEqual({ on: true, until: -1 });
  expect(caffeineRead('{not json', now, false)).toEqual({ on: false, until: 0 });
});

test('Idle runs the ladder; the saver and Caffeine read it', () => {
  const idle = read('shell/services/Idle.qml');
  expect(idle).toMatch(/Ladder\.ladder\(\{/);
  for (const step of ['dim', 'fade', 'lock', 'lockAnyway', 'off', 'sleep']) expect(idle).toContain('root.steps.' + step);
  expect(idle).toMatch(/id: lockedOff[\s\S]*?enabled: root\.enabled && Saver\.locked[\s\S]*?respectInhibitors: false/);
  expect(idle).toMatch(/timeout: Math\.max\(1, root\.steps\.lockAnyway\)\n\s*respectInhibitors: false/);
  const saver = read('shell/modules/screensaver/Screensaver.qml');
  expect(saver).toMatch(/readonly property bool allowed: Idle\.saverAllowed/);
  expect(saver).toMatch(/timeout: Math\.max\(1, Idle\.saverAfter\)/);
  expect(saver).toMatch(/Idle\.saverLook === "still"/);
  expect(saver).not.toMatch(/Dim\.down\(\)/);
  const caffeine = read('shell/services/Caffeine.qml');
  expect(caffeine).not.toMatch(/IdleInhibitor/);
  expect(caffeine).toMatch(/Ladder\.caffeineRead/);
});

test('the saver goes dark without leaving anything running', () => {
  const saver = read('shell/modules/screensaver/Screensaver.qml');
  expect(saver).toMatch(/running: root\.showing && Idle\.saverLongAfter > 0 && !root\.longBlack/);
  expect(saver).toMatch(/wantedFilm: showing && darkened && !longDark \? film : ""/);
  expect(saver).toMatch(/else longBlack = false/);
  const schema2 = schema.settings.find(k => k.key === 'screensaverLongMins');
  expect([schema2.default, schema2.min, schema2.type, schema2.section]).toEqual([60, 0, 'integer', 'saver']);
});
