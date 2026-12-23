import { test, expect, describe } from 'bun:test';
import { readFileSync } from 'node:fs';
import * as P from '../../shell/services/power.mjs';
import { functions } from '../helpers/qml.mjs';

const src = f => readFileSync(new URL('../../' + f, import.meta.url), 'utf8');

describe('firmwareSyncTarget', () => {
  const base = { currentProfile: 'balanced', available: true, expect: null, now: 10000 };
  test('Fn+Q on a standard mode brings the daemon along', () => {
    expect(P.firmwareSyncTarget({ ...base, fwRaw: 'performance' })).toBe('performance');
    expect(P.firmwareSyncTarget({ ...base, fwRaw: 'low-power\n' })).toBe('power-saver');
    expect(P.firmwareSyncTarget({ ...base, fwRaw: 'balanced', currentProfile: 'performance' })).toBe('balanced');
  });
  test('Extreme and Custom are never written over', () => {
    expect(P.firmwareSyncTarget({ ...base, fwRaw: 'max-power' })).toBe(null);
    expect(P.firmwareSyncTarget({ ...base, fwRaw: 'custom', currentProfile: 'performance' })).toBe(null);
    expect(P.firmwareSyncTarget({ ...base, fwRaw: 'something-new' })).toBe(null);
  });
  test('nothing to do when already matching, without a daemon, or while our own switch is landing', () => {
    expect(P.firmwareSyncTarget({ ...base, fwRaw: 'balanced' })).toBe(null);
    expect(P.firmwareSyncTarget({ ...base, fwRaw: 'performance', available: false })).toBe(null);
    expect(P.firmwareSyncTarget({ ...base, fwRaw: 'performance', expect: { profile: 'performance', at: 9000 } })).toBe(null);
    expect(P.firmwareSyncTarget({ ...base, fwRaw: 'performance', expect: { profile: 'performance', at: 1000 } })).toBe('performance');
    expect(P.firmwareSyncTarget({ ...base, fwRaw: 'performance', expect: { profile: 'power-saver', at: 9000 } })).toBe('performance');
  });
});

test('the five modes have a kind and a name', () => {
  expect(P.kind(P.firmware('max-power'), 'performance')).toBe('extreme');
  expect(P.kind(P.firmware('custom'), 'balanced')).toBe('custom');
  expect(P.kind(P.firmware('performance'), 'balanced')).toBe('performance');
  expect(P.kind(P.firmware('low-power'), 'balanced')).toBe('power-saver');
  expect(P.kind(P.firmware(''), 'performance')).toBe('performance');
  expect(P.kind(P.firmware(''), '')).toBe('balanced');
  expect(P.labelFor(P.firmware('max-power'), 'performance')).toBe('Extreme');
  expect(P.labelFor(P.firmware('performance'), 'balanced')).toBe('Performance');
  expect(P.labelFor(P.firmware('low-power'), 'power-saver')).toBe('Quiet');
  expect(P.labelFor(P.firmware(''), 'power-saver')).toBe('Power Saver');
});

test('a switch we asked for is ours; one we followed from Fn+Q is not', () => {
  expect(P.asked({ profile: 'balanced', at: 1000 }, 'balanced', 2000)).toBe(true);
  expect(P.asked({ profile: 'balanced', at: 1000, key: true }, 'balanced', 2000)).toBe(false);
  expect(P.asked(null, 'balanced', 2000)).toBe(false);
});

const ENUM = ['power-saver', 'balanced', 'performance'];

function mode({ fw = 'balanced', ppd = 'balanced', daemonUp = true, pinned = false, auto = false } = {}) {
  const said = [], learned = [];
  let s;
  const PowerProfiles = {
    sets: [],
    get profile() { return ENUM.indexOf(s.liveProfile); },
    set profile(v) { this.sets.push(ENUM[v]); s.liveProfile = ENUM[v]; s.profile = ENUM[v]; s.heard('key'); }
  };
  s = functions('shell/services/PowerMode.qml', ['heard', 'landed', 'follow'], {
    Power: P, PowerProfiles, Date, GameSession: { boost: false }, holdRelease: { running: false },
    fwRaw: fw, expect: null, settled: null, pinned, daemonUp, available: daemonUp,
    liveProfile: ppd, profile: ppd, levels: [0, 1, 2],
    sit: 'docked', previous: 'docked', prefs: { powerDocked: 'performance' },
    Settings: { powerAuto: auto, set: (k, v) => learned.push([k, v]) },
    sitFile: { setText() {} },
    fwWatch: { running: true },
    say: c => said.push([c, P.labelFor(P.firmware(s.fwRaw), s.profile)])
  });
  return { s, said, learned, PowerProfiles };
}

describe('PowerMode follows Fn+Q', () => {
  test('the temporary game hold and its release never train the saved AC profile', () => {
    const { s, learned, said } = mode({ auto: true });
    s.GameSession.boost = true;
    s.profile = 'performance';
    s.landed('performance');
    s.heard('key');
    s.GameSession.boost = false;
    s.holdRelease.running = true;
    s.profile = 'balanced';
    s.heard('key');
    expect(learned).toEqual([]);
    expect(said).toEqual([]);
  });
  test('a press onto Performance shows it once and brings the daemon along', () => {
    const { s, said, PowerProfiles } = mode({ fw: 'balanced', ppd: 'balanced' });
    s.landed('performance\n');
    expect(said).toEqual([['key', 'Performance']]);
    expect(PowerProfiles.sets).toEqual(['performance']);
    expect(s.fwRaw).toBe('performance');
  });
  test('Extreme and Custom are announced but the daemon is left alone', () => {
    const { s, said, PowerProfiles } = mode({ fw: 'performance', ppd: 'performance' });
    s.landed('max-power');
    s.landed('custom');
    expect(said.map(x => x[1])).toEqual(['Extreme', 'Custom']);
    expect(PowerProfiles.sets).toEqual([]);
  });
  test('a press the daemon already followed is still announced, once', () => {
    const { s, said, PowerProfiles } = mode({ fw: 'balanced', ppd: 'balanced' });
    s.liveProfile = s.profile = 'power-saver';
    s.heard('key');
    s.landed('low-power');
    expect(said).toEqual([['key', 'Quiet']]);
    expect(PowerProfiles.sets).toEqual([]);
  });
  test('Fn+Q with automatic on is remembered for this place', () => {
    const { s, learned } = mode({ fw: 'performance', ppd: 'performance', auto: true });
    s.landed('balanced');
    expect(learned).toEqual([['powerDocked', 'balanced']]);
  });
  test('our own switch landing in the firmware says nothing more', () => {
    const { s, said, PowerProfiles } = mode({ fw: 'balanced', ppd: 'balanced' });
    s.expect = { profile: 'performance', at: Date.now() };
    PowerProfiles.profile = 2;
    s.landed('performance');
    expect(said).toEqual([]);
    expect(PowerProfiles.sets).toEqual(['performance']);
  });
  test('the first reading only quietly mends a daemon that drifted', () => {
    const { s, said, PowerProfiles, learned } = mode({ fw: '', ppd: 'balanced', auto: true });
    s.landed('performance');
    expect(said).toEqual([]);
    expect(learned).toEqual([]);
    expect(PowerProfiles.sets).toEqual(['performance']);
  });
  test('the first reading of Extreme leaves the daemon alone', () => {
    const { s, PowerProfiles } = mode({ fw: '', ppd: 'balanced' });
    s.landed('max-power');
    s.follow();
    expect(PowerProfiles.sets).toEqual([]);
  });
  test('nothing moves while pinned for a rehearsal', () => {
    const { s, said, PowerProfiles } = mode({ fw: 'balanced', ppd: 'balanced', pinned: true });
    s.landed('performance');
    expect(said).toEqual([]);
    expect(PowerProfiles.sets).toEqual([]);
  });
});

test('PowerMode hears Fn+Q through the poll() helper, not an inotify watch sysfs never sends', () => {
  const qml = src('shell/services/PowerMode.qml');
  expect(qml).toContain('Paths.bin + "/kuwai-power-watch"');
  expect(qml).toContain('"setpriv", "--pdeathsig", "KILL"');
  expect(qml).toContain('running: root.fwPresent && !root.pinned');
  expect(qml).toContain('SplitParser { onRead: line => root.landed(line) }');
  expect(qml).not.toMatch(/platform_profile"\s*\n\s*watchChanges/);
});

test('Controls shows the mode PowerMode names, Fn+Q ones included', () => {
  const view = src('shell/modules/notifications/DisplayView.qml');
  expect(view).toContain('subtitle: PowerMode.label');
  expect(view).toContain('[PowerMode.kind]');
  expect(view).toContain('extreme: { icon: "rocket-launch", tone: Theme.red }');
  expect(view).toContain('performance: { icon: "speedometer", tone: Theme.orange }');
  expect(view).toContain('"power-saver": { icon: "leaf", tone: Theme.green }');
  expect(view).toContain('custom: { icon: "sliders", tone: Theme.accent }');
  expect(view).not.toContain('PowerProfiles.profile');
  expect(view).not.toContain('profileLabel');
});
