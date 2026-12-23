import { expect, test } from 'bun:test';
import { functions } from '../helpers/qml.mjs';
import * as Sizes from '../../shell/services/sizes.mjs';
import * as DiskHealth from '../../shell/services/diskHealth.mjs';
import * as Defer from '../../shell/services/cardDeferral.mjs';
import * as Pressure from '../../shell/services/pressure.mjs';

// services/Alerts.qml's commit(): what earns the island's orange pill.
function alerts(v) {
  return run(v).active.map(a => a.id);
}
const GB = 1048576;     // /proc/meminfo counts kB

test('a full swap beside plenty of free memory is not a warning', () => {
  expect(alerts({ MemTotal: 23 * GB, MemAvailable: 13 * GB, SwapTotal: 18 * GB, SwapFree: 1.6 * GB })).not.toContain('swap');
});

test('a full swap while memory is short is', () => {
  expect(alerts({ MemTotal: 23 * GB, MemAvailable: 3 * GB, SwapTotal: 18 * GB, SwapFree: 1 * GB })).toContain('swap');
});

function run(v, extra = {}) {
  const s = functions('shell/services/Alerts.qml', ['commit', 'tellDisks', 'say', 'stands'], {
    active: [], shown: {}, hot: 0, batteryLow: false, banner: null, diskTold: {}, kept: 0, quiet: false,
    keepDisks() { this.kept++; },
    Moments: { settled: true, now: null, card: null },
    bannerFor: { restart() {} }, Screens: { focusedName: '' }, Sizes, DiskHealth, Defer, Pressure, parked: false, ...extra,
  });
  s.keepDisks = () => { s.kept++; };
  s.commit(v);
  return s;
}
const calm = { MemTotal: 23 * GB, MemAvailable: 13 * GB };

test('quiet (a sandbox scenario) commits nothing: no list, no banner', () => {
  const s = run({ MemTotal: 23 * GB, MemAvailable: 1 * GB, cpuTemp: 99 }, { quiet: true });
  expect(s.active).toEqual([]);
  expect(s.banner).toBe(null);
});
const depot = { mount: '/d', name: 'Depot', total: 2e11, used: 1.2e11, free: 8e10, pct: 60, limit: 80, perWeek: 3e9, days: 9 };

test('a disk near its limit is a mark at rest, told once', () => {
  const s = run({ ...calm, trend: [depot] });
  expect(s.active.map(a => a.id)).toEqual(['disk-trend:/d']);
  expect(s.banner.title).toBe('Depot disk at 60%');
  expect(s.banner.detail).toBe('Limit in 9 days · +3 GB a week');
  expect(s.diskTold).toEqual({ '/d': 1 });
  expect(s.kept).toBe(1);
  s.banner = null;
  s.commit({ ...calm, trend: [depot] });
  expect(s.banner).toBe(null);
  expect(s.kept).toBe(1);
});

test('told before a restart is not told again', () => {
  const s = run({ ...calm, trend: [depot] }, { diskTold: { '/d': 1 } });
  expect(s.active.map(a => a.id)).toEqual(['disk-trend:/d']);
  expect(s.banner).toBe(null);
  expect(s.kept).toBe(0);
});

test('a disk notice waits for the session to settle and for the island to be free', () => {
  const s = run({ ...calm, trend: [depot] }, { Moments: { settled: false } });
  expect(s.banner).toBe(null);
  expect(s.diskTold).toEqual({});
  s.Moments = { settled: true };
  s.commit({ ...calm, trend: [depot] });
  expect(s.banner.id).toBe('disk-trend:/d');
});

test('the minute reads every disk: a full Depot is loud, by its name', () => {
  const s = run({ ...calm, trend: [depot], disks: [{ mount: '/', use: 50, free: 9e10, total: 2e11, used: 1e11 }, { mount: '/d', use: 95, free: 9e9, total: 2e11, used: 1.9e11 }] });
  expect(s.active.map(a => a.id)).toEqual(['disk:/d']);
  expect(s.banner.title).toBe('Depot disk at 95%');
  expect(s.banner.detail).toBe('Almost full · 9 GB free');
});

test('a loud alert still banners beside a quiet one', () => {
  const s = run({ ...calm, trend: [depot], disks: [{ mount: '/', use: 95, free: 9e9, total: 2e11, used: 1.9e11 }] });
  expect(s.active.map(a => a.id)).toEqual(['disk:/', 'disk-trend:/d']);
  expect(s.banner.id).toBe('disk:/');
  expect(s.banner.title).toBe('2 disks need room');
  expect(s.banner.detail).toBe('System: almost full');
});

test('no trend read yet is no notice', () => {
  expect(run({ ...calm }).active).toEqual([]);
});

test('a warning that comes behind an open panel keeps its place and its clock does not run', () => {
  let started = 0;
  const s = run({ ...calm, MemAvailable: 1 * GB }, { parked: true, bannerFor: { restart() { started++; } } });
  expect(s.banner.id).toBe('mem');
  expect(started).toBe(0);
  expect(s.stands(s.banner)).toBe(true);
  s.commit(calm);
  expect(s.stands(s.banner)).toBe(false);
});

test('a lesser warning never takes the place of a critical one', () => {
  const s = run({ ...calm, MemAvailable: 1 * GB });
  expect(s.banner.level).toBe('crit');
  s.commit({ ...calm, MemAvailable: 1 * GB, hog: { name: 'Helium', kb: 9 * GB } });
  expect(s.banner.id).toBe('mem');
  expect(s.active.map(a => a.id)).toContain('hog:Helium');
});

const short = { MemTotal: 23 * GB, MemAvailable: 3 * GB, SwapTotal: 18 * GB, SwapFree: 1 * GB, hog: { kb: 6 * GB, name: 'node' },
  stalled: true, quiet: false, holder: { app: 'T3 Code', bytes: 8e9 } };

test('a stall is one alert in place of memory, swap and hog, and its button opens System', () => {
  const s = run(short);
  expect(s.active.map(a => a.id)).toEqual(['pressure']);
  expect(s.active[0]).toMatchObject({ level: 'warn', title: 'Memory is running short', detail: 'T3 Code holds the most, 8 GB', panel: 'system' });
  expect(s.banner.id).toBe('pressure');
  s.banner = null;
  s.commit(short);
  expect(s.banner).toBe(null);
});

test('a stall leaves disks and heat alone, keeps a critical level, and a quiet one has no banner', () => {
  const s = run({ ...short, MemAvailable: 1 * GB, quiet: true, disks: [{ mount: '/d', use: 99, free: 1e9, total: 2e11, used: 1.9e11 }] });
  expect(s.active.map(a => [a.id, a.level])).toEqual([['pressure', 'crit'], ['disk:/d', 'crit']]);
  expect(s.banner.id).toBe('disk:/d');
});
