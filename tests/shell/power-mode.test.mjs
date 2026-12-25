import { test, expect } from 'bun:test';
import * as P from '../../shell/services/power.mjs';

const prefs = { powerDocked: 'performance', powerBalanced: 'balanced', powerBattery: 'power-saver' };

test('where the laptop is: battery wins, then an external screen, else plugged in', () => {
  expect(P.situation({ onBattery: true, external: true })).toBe('battery');
  expect(P.situation({ onBattery: false, external: true })).toBe('docked');
  expect(P.situation({ onBattery: false, external: false })).toBe('balanced');
  expect(P.hasExternal(['eDP-1', 'DP-3'])).toBe(true);
  expect(P.hasExternal(['eDP-1'])).toBe(false);
  expect(P.hasExternal(['eDP-1', 'HEADLESS-2', 'FALLBACK', 'Virtual-1'])).toBe(false);
});

test('a new situation asks for its own mode, once', () => {
  expect(P.plan({ auto: true, available: true, sit: 'battery', previous: 'docked', profile: 'performance', prefs })).toBe('power-saver');
  expect(P.plan({ auto: true, available: true, sit: 'docked', previous: 'balanced', profile: 'balanced', prefs })).toBe('performance');
  expect(P.plan({ auto: true, available: true, sit: 'battery', previous: 'battery', profile: 'performance', prefs })).toBe(null);
  expect(P.plan({ auto: true, available: true, sit: 'battery', previous: 'docked', profile: 'power-saver', prefs })).toBe(null);
});

test('a login in a different place than the last one switches; a shell restart in the same place leaves Fn+Q alone', () => {
  expect(P.plan({ auto: true, available: true, sit: 'battery', previous: 'docked', profile: 'performance', prefs })).toBe('power-saver');
  expect(P.plan({ auto: true, available: true, sit: 'docked', previous: 'docked', profile: 'balanced', prefs })).toBe(null);
  expect(P.plan({ auto: true, available: true, sit: 'battery', previous: '', profile: 'performance', prefs })).toBe('power-saver');
});

test('nothing switches when automatic is off or the daemon is missing', () => {
  expect(P.plan({ auto: false, available: true, sit: 'battery', previous: 'docked', profile: 'performance', prefs })).toBe(null);
  expect(P.plan({ auto: true, available: false, sit: 'battery', previous: 'docked', profile: 'performance', prefs })).toBe(null);
});

test('a situation change while the daemon is unavailable is not recorded until it recovers', () => {
  const down = P.step({ auto: true, available: false, sit: 'battery', previous: 'docked', profile: '', prefs });
  expect(down).toEqual({ want: null, record: false });
  const up = P.step({ auto: true, available: true, sit: 'battery', previous: 'docked', profile: 'performance', prefs });
  expect(up).toEqual({ want: 'power-saver', record: true });
  const steady = P.step({ auto: true, available: true, sit: 'battery', previous: 'battery', profile: 'power-saver', prefs });
  expect(steady).toEqual({ want: null, record: false });
});

test('missing or broken preferences fall back to performance docked, power saver on battery', () => {
  expect(P.wanted('docked', {})).toBe('performance');
  expect(P.wanted('battery', { powerBattery: 'turbo' })).toBe('power-saver');
  expect(P.wanted('balanced', null)).toBe('balanced');
});

test('Fn+Q is remembered for the place it was pressed in; our own switch is not', () => {
  expect(P.learn({ auto: true, available: true, sit: 'docked', profile: 'balanced', prefs, ours: false })).toEqual({ key: 'powerDocked', value: 'balanced' });
  expect(P.learn({ auto: true, available: true, sit: 'docked', profile: 'performance', prefs, ours: false })).toBe(null);
  expect(P.learn({ auto: true, available: true, sit: 'docked', profile: 'balanced', prefs, ours: true })).toBe(null);
  expect(P.learn({ auto: false, available: true, sit: 'docked', profile: 'balanced', prefs, ours: false })).toBe(null);
  expect(P.learn({ auto: true, available: true, sit: 'docked', profile: '', prefs, ours: false })).toBe(null);
});

test('a change we asked for is recognised for a few seconds only', () => {
  expect(P.ours({ profile: 'balanced', at: 1000 }, 'balanced', 2000)).toBe(true);
  expect(P.ours({ profile: 'balanced', at: 1000 }, 'performance', 2000)).toBe(false);
  expect(P.ours({ profile: 'balanced', at: 1000 }, 'balanced', 9000)).toBe(false);
  expect(P.ours(null, 'balanced', 9000)).toBe(false);
});

test("Lenovo's firmware modes: Extreme and Custom have no daemon profile but still have a name", () => {
  expect(P.firmware('max-power')).toEqual({ id: 'max-power', profile: '', label: 'Extreme' });
  expect(P.firmware('custom').label).toBe('Custom');
  expect(P.firmware('low-power').profile).toBe('power-saver');
  expect(P.firmware('balanced\n').profile).toBe('balanced');
  expect(P.firmware('').label).toBe('');
  expect(P.firmware('something-new')).toEqual({ id: 'something-new', profile: '', label: 'something-new' });
});

test('one quiet notice: the mode, and the place only when it switched by itself', () => {
  expect(P.notice({ label: 'Performance', sit: 'docked', cause: 'auto' })).toEqual({ kind: 'profile', label: 'Performance', value: 'Docked', ring: -1 });
  expect(P.notice({ label: 'Extreme', sit: 'docked', cause: 'key' }).value).toBe('');
  expect(P.notice({ label: '', sit: 'docked', cause: 'key' })).toBe(null);
});

test('daemon enum indexes and names both map to profiles', () => {
  expect(P.profileOf(0)).toBe('power-saver');
  expect(P.profileOf(2)).toBe('performance');
  expect(P.profileOf('balanced')).toBe('balanced');
  expect(P.profileOf(7)).toBe('');
});

test('the NVIDIA card: asleep, awake but able to sleep, or stuck on', () => {
  const on = 'Runtime D3 status:          Enabled (fine-grained)\nVideo Memory:               Off\n';
  const off = 'Runtime D3 status:          Disabled by default\n';
  expect(P.nvidiaState(on, 'suspended\n').id).toBe('asleep');
  expect(P.nvidiaState(on, 'active\n').id).toBe('awake');
  expect(P.nvidiaState(off, 'active\n').id).toBe('stuck');
  expect(P.nvidiaState('', '').id).toBe('none');
});

test('the session file Hyprland writes at login, and a forged one', () => {
  const s = P.gpuSession('instance=abc\nprimary=nvidia\nprofile=docked\nmode=auto\nac=1\nnvidia_outputs=DP-3\nnvidia_pci=0000:01:00.0\n');
  expect(s).toEqual({ profile: 'docked', primary: 'nvidia', mode: 'auto', nvidiaPci: '0000:01:00.0', integrated: '', nvidiaOutputs: ['DP-3'], integratedOutputs: [] });
  const bad = P.gpuSession('profile=../../x\nnvidia_pci=../../../etc/passwd\n');
  expect(bad.profile).toBe('');
  expect(bad.nvidiaPci).toBe('');
});

test('next login follows the choice and actual GPU wiring, leaving new ports undecided', () => {
  const gpu = P.gpuSession('igpu_outputs=eDP-1,HDMI-A-2\nnvidia_outputs=DP-12');
  const next = (outputs, onBattery = false, mode = 'auto') => P.gpuNext({mode, onBattery, outputs, gpu});
  expect(next(['eDP-1', 'DP-12'])).toBe('docked');
  expect(next(['eDP-1', 'HDMI-A-2'])).toBe('balanced');
  expect(next(['eDP-1', 'Virtual-1'], true)).toBe('battery');
  expect(next(['eDP-1', 'DP-9'])).toBe('');
  expect(next([])).toBe('');
  expect(next(['DP-12'], false, 'intel')).toBe('balanced');
  expect(next([], true, 'nvidia')).toBe('docked');
});

test('kuwai state lines: the last value of a key wins', () => {
  expect(P.stateValue('gpu=intel\nmode=focus\ngpu=nvidia\n', 'gpu')).toBe('nvidia');
  expect(P.stateValue('gpu_leakfix=off\n', 'gpu')).toBe('');
  expect(P.stateValue('', 'gpu')).toBe('');
});

test('the 80% charge limit is read from the helper, and only shown when the hardware has one', () => {
  expect(P.limitStatus('{"supported": true, "enabled": true, "once": false, "path": "/sys/x"}')).toEqual({ supported: true, enabled: true, once: false });
  expect(P.limitStatus('{"supported": true, "enabled": false, "once": true}')).toEqual({ supported: true, enabled: false, once: true });
  expect(P.limitStatus('{"supported": true, "enabled": true, "once": true}').once).toBe(false);
  expect(P.limitStatus('{"supported": false, "enabled": false, "once": false}').supported).toBe(false);
  expect(P.limitStatus('{"supported": "yes", "enabled": true}').supported).toBe(false);
  expect(P.limitStatus('unsupported').supported).toBe(false);
  expect(P.limitStatus('').supported).toBe(false);
  expect(P.limitStatus(null).supported).toBe(false);
  expect(P.limitDetail({ supported: true, enabled: true, once: false })).toMatch(/80%/);
  expect(P.limitDetail({ supported: true, enabled: false, once: true })).toMatch(/full this time/);
  expect(P.limitDetail({ supported: true, enabled: false, once: false })).toBe('Charges to 100%');
});

test('the charge limit says what the computer kept, and no number where it gives none', () => {
  const read = o => P.limitStatus(JSON.stringify({ supported: true, enabled: true, once: false, ...o }));
  expect(P.limitDetail(read({}), true)).toBe('Stops at 80%. Plug in to top up.');
  expect(P.limitDetail(read({ at: 60 }))).toBe('Stops at 60% to keep the battery healthy');
  expect([P.limitTitle(read({ at: 80 })), P.limitTitle(read({ at: 60 })), P.limitTitle(read({ at: 0 }))]).toEqual(['Limit charge to 80%', 'Limit charge', 'Limit charge']);
  expect([P.limitMark(read({})), P.limitMark(read({ at: 60 })), P.limitMark(read({ at: 0 })), P.limitMark(read({ enabled: false }))]).toEqual([0.8, 0.6, -1, -1]);
  expect(P.limitDetail(read({ at: 0 }))).toBe('Stops before it is full to keep the battery healthy');
  expect(P.limitDetail(read({ at: 0, enabled: false, once: true }))).toBe('Charging to full this time, then back to the limit');
  expect(P.limitDetail(read({ enabled: false, note: 'forgotten' }))).toMatch(/off again/);
  expect(P.limitDetail(read({ enabled: false, note: 'partly' }))).toMatch(/Only one battery/);
  expect(read({ at: 'x', note: '<b>' })).toEqual({ supported: true, enabled: true, once: false });
});

test('integrated graphics names come from the login record', () => {
  const g = P.gpuSession('primary=amd\nprofile=battery\nigpu=amd\nnvidia_pci=0000:01:00.0');
  expect(g.integrated).toBe('amd');
  expect(P.gpuText(g.profile, g.primary)).toBe('AMD graphics');
  expect(P.gpuText('balanced', 'none')).toBe('System default');
  expect(P.gpuNext({mode:'igpu', onBattery:false, outputs:[], gpu:g})).toBe('balanced');
  expect(P.gpuSession('igpu=bogus').integrated).toBe('');
});
