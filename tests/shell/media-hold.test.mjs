import { expect, test } from 'bun:test';
import { readFileSync } from 'node:fs';
import * as Hold from '../../shell/services/mediaHold.mjs';

const source = path => readFileSync(new URL('../../' + path, import.meta.url), 'utf8');

test('only the binds\' own event counts as a media key', () => {
  expect(Hold.isMediaKey('custom', 'kuwai-media')).toBe(true);
  expect(Hold.isMediaKey('custom', 'kuwai-media\n')).toBe(true);
  expect(Hold.isMediaKey('custom', 'reaperkey:Super + Q')).toBe(false);
  expect(Hold.isMediaKey('activewindow', 'kuwai-media')).toBe(false);
});

test('a media key just before or within the grace holds the saver; anything else lets it go', () => {
  const t = 1_000_000;
  expect(Hold.woke(Hold.initial(), t - 40, t)).toEqual({ holding: true, grace: false });
  const graced = Hold.woke(Hold.initial(), t - 5000, t);
  expect(graced).toEqual({ holding: false, grace: true });
  expect(Hold.up(graced)).toBe(true);
  expect(Hold.touched(graced)).toEqual({ holding: true, grace: false });
  expect(Hold.up(Hold.graceOver(graced))).toBe(false);
  expect(Hold.touched(Hold.initial())).toEqual(Hold.initial());
  expect(Hold.woke({ holding: true, grace: false }, t - 5000, t)).toEqual({ holding: false, grace: true });
  expect(Hold.byMediaKey(0, t)).toBe(false);
  expect(Hold.byMediaKey(t + 10, t)).toBe(false);
});

test('the hold watches for the next input only while it holds', () => {
  const qml = source('shell/services/MediaHold.qml');
  expect(qml).toMatch(/IdleMonitor \{\s*enabled: hold\.holding/);
  expect(qml).toMatch(/respectInhibitors: false/);
  expect(qml).toMatch(/function onMediaKey\(\) \{ hold\.touched\(\); \}/);
  expect(source('shell/services/Saver.qml')).toMatch(/Hold\.isMediaKey\(name, data\)/);
});

test('the lock\'s saver is held the same way and any key or tap on the lock ends the hold', () => {
  const idle = source('shell/services/Idle.qml');
  expect(idle).toMatch(/lockResting: \(lockRest\.isIdle \|\| restHold\.up\) && lockRest\.wanted && !Saver\.screensOff/);
  const view = source('shell/modules/lock/LockView.qml');
  expect(view).toMatch(/function ask\(\) \{ Idle\.restTouched\(\);/);
  expect(view).toMatch(/Keys\.onPressed: e => \{ Idle\.restTouched\(\);/);
});
