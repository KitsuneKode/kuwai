import { expect, test } from 'bun:test';
import { readFileSync } from 'node:fs';
import * as Ev from '../../shell/modules/screensaver/saverEvent.mjs';
import * as Privacy from '../../shell/services/notifPrivacy.mjs';

const source = path => readFileSync(new URL('../../' + path, import.meta.url), 'utf8');
const now = new Date(2026, 11, 5, 21, 0).getTime();
const words = (o) => ({ at: '9:30', dayOffset: 0, tomorrow: 'Tomorrow', named: '', ...o });

test('soon is counted in minutes, later today is the time, after midnight says tomorrow', () => {
  expect(Ev.line({ start: now + 12 * 60000 }, now, words({ named: 'Design review' }))).toEqual({ name: 'Design review', when: ' · in 12 min', call: false });
  expect(Ev.line({ start: now + 20 * 1000 }, now, words({ named: 'Stand-up' })).when).toBe(' · in 1 min');
  expect(Ev.line({ start: now + 59 * 60000 }, now, words({ named: 'A' })).when).toBe(' · in 59 min');
  expect(Ev.line({ start: now + 2 * 3600000 }, now, words({ named: 'A', at: '23:00' })).when).toBe(' · 23:00');
  expect(Ev.line({ start: now + 12 * 3600000 }, now, words({ named: 'A', dayOffset: 1 })).when).toBe(' · Tomorrow 9:30');
});

test('without its name it still says when', () => {
  expect(Ev.line({ start: now + 12 * 60000 }, now, words())).toEqual({ name: 'Next event', when: ' in 12 min', call: false });
  expect(Ev.line({ start: now + 2 * 3600000 }, now, words({ at: '23:00' })).when).toBe(' at 23:00');
  expect(Ev.line({ start: now + 12 * 3600000 }, now, words({ dayOffset: 1 })).when).toBe(' tomorrow at 9:30');
});

test('a call link is marked, an empty one is not', () => {
  expect(Ev.line({ start: now + 60000, call: 'https://meet.example.com/abc' }, now, words()).call).toBe(true);
  expect(Ev.line({ start: now + 60000, call: ' ' }, now, words()).call).toBe(false);
});

test('the name follows the desktop rule on the saver and the lock rule over the lock', () => {
  expect(Ev.namePlace('title', false)).toBe('desktop');
  expect(Ev.namePlace('title', true)).toBe('lock');
  expect(Ev.namePlace('time', false)).toBe('');
  expect(Ev.namePlace('off', true)).toBe('');
  const ev = { title: '1:1 with Sam', private: false };
  const ctx = (place, mode) => ({ sharing: false, place, mode, privateSenders: '' });
  expect(Privacy.eventTitle(ev, ctx('desktop', 'lock'))).toBe('1:1 with Sam');
  expect(Privacy.eventTitle(ev, ctx('lock', 'lock'))).toBe('');
  expect(Privacy.eventTitle(ev, ctx('desktop', 'always'))).toBe('');
  expect(Privacy.eventTitle(ev, ctx('lock', 'never'))).toBe('1:1 with Sam');
  expect(Privacy.eventTitle({ ...ev, private: true }, ctx('desktop', 'never'))).toBe('');
  expect(Privacy.eventTitle(ev, { ...ctx('desktop', 'never'), sharing: true })).toBe('');
});

test('the saver reads the next day from Calendar, on its minute tick, and the lock passes locked', () => {
  const line = source('shell/modules/screensaver/SaverEvent.qml');
  expect(Ev.windowMs).toBe(24 * 3600000);
  expect(line).toMatch(/Calendar\.nextAfter\(now, Logic\.windowMs\)/);
  expect(line).toMatch(/Logic\.namePlace\(choice, locked \|\| Saver\.locked\)/);
  expect(line).not.toMatch(/Timer|Process|FileView/);
  const clock = source('shell/modules/screensaver/SaverClock.qml');
  expect(clock).toMatch(/now: face\.now\.getTime\(\)/);
  expect(clock).toMatch(/locked: face\.locked/);
  expect(source('shell/modules/lock/LockRest.qml')).toMatch(/property: "locked"; value: true/);
});
