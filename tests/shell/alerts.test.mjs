import { expect, test } from 'bun:test';
import { functions } from '../helpers/qml.mjs';
import { busiest } from '../../shell/services/systemstats.mjs';
import * as Sizes from '../../shell/services/sizes.mjs';
import * as DiskHealth from '../../shell/services/diskHealth.mjs';
import * as Defer from '../../shell/services/cardDeferral.mjs';
import * as Pressure from '../../shell/services/pressure.mjs';
import * as SessionHealth from '../../shell/services/sessionHealth.mjs';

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
  const s = functions('shell/services/Alerts.qml', ['commit', 'tellDisks', 'tellHealth', 'runBannerAction', 'say', 'stands'], {
    active: [], shown: {}, hot: 0, batteryLow: false, banner: null, diskReady: true, healthReady: true, diskTold: {}, temporary: null, kept: 0,
    healthTold: {}, healthKept: 0, quiet: false,
    keepDisks() { this.kept++; },
    keepHealth() { this.healthKept++; },
    dismiss() { this.banner = null; },
    Moments: { settled: true, now: null, card: null, shown: [], show(m) { this.shown.push(m); } },
    Island: { settingsPage: '', opened: [], open(p, sc, how) { this.opened.push([p, sc, how]); } },
    Theme: { textPrimary: '#fff' },
    unitStarter: { running: false, command: [] }, whoWorks: { running: false }, busiest: '', tempLimit: 95, Slow: { note() {} },
    bannerFor: { restart() {} }, Screens: { focusedName: '' }, Sizes, DiskHealth, Defer, Pressure, SessionHealth, parked: false, ...extra,
  });
  s.keepDisks = () => { s.kept++; };
  s.keepHealth = () => { s.healthKept++; };
  s.dismiss = () => { s.banner = null; };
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

test('a slow disk history read does not overwrite a previous warning', () => {
  const s = run({ ...calm, trend: [depot] }, { diskReady: false });
  expect(s.banner).toBeNull();
  expect(s.kept).toBe(0);
  s.diskTold = { '/d': 1 };
  s.diskReady = true;
  s.commit({ ...calm, trend: [depot] });
  expect(s.banner).toBeNull();
});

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

test('temporary space is told on its own first, then the disks, and its button opens the review', () => {
  const temporary = { kind: 'personal space', pct: 92, total: 1e10, used: 9.2e9, free: 8e8 };
  const ran = [];
  const s = run({ ...calm, trend: [depot] }, { temporary, Apps: { run(c) { ran.push(c); } }, Paths: { bin: '/b' } });
  expect(s.active.map(a => a.disk).sort()).toEqual(['/d', '/tmp']);
  expect(s.banner.title).toBe('Temporary space at 92%');
  expect(s.diskTold).toEqual({ '/tmp': 3 });
  s.runBannerAction(s.banner, 'DP-1', {});
  expect(ran[0].slice(-3)).toEqual(['/b/kuwai-doctor', '--space', '--clean']);
  s.commit({ ...calm, trend: [depot] });
  expect(s.banner.disk).toBe('/d');
});

test('an almost empty temporary space leaves nothing beside the clock', () => {
  const temporary = { kind: 'personal space', pct: 1, total: 1e10, used: 1e8, free: 9.9e9 };
  const s = run({ ...calm }, { temporary, diskTold: { '/tmp': 3 } });
  expect(s.active).toEqual([]);
  expect(s.diskTold).toEqual({});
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

test('health alerts announce a stopped backup, failed service, and half-full swap once with working actions', () => {
  const health = {
    failedText: 'kunai-wip-backup.service loaded failed failed Backup\nshiori-watch.service loaded failed failed Watch\n',
    swapTotalKiB: 38 * GB,
    swapFreeKiB: 16 * GB,
  };
  const s = run({ ...calm, health });
  expect(s.active.map(a => a.id)).toEqual(['health:backup', 'health:units', 'health:swap']);
  expect(s.banner.id).toBe('health:backup');
  expect(s.banner.action).toBe('Run again');
  expect(s.healthKept).toBe(1);

  s.runBannerAction(s.banner, 'DP-3', 'pointer');
  expect(s.unitStarter.command).toEqual(['systemctl', '--user', 'start', 'kunai-wip-backup.service']);
  expect(s.unitStarter.running).toBe(true);
  expect(s.banner).toBe(null);

  s.commit({ ...calm, health });
  expect(s.banner).toBe(null);

  const unitAlert = s.active.find(a => a.id === 'health:units');
  s.runBannerAction(unitAlert, 'DP-3', 'pointer');
  expect(s.Island.settingsPage).toBe('about');
  expect(s.Island.opened).toEqual([['settings', 'DP-3', 'pointer']]);
});

test('a hot processor names the app that works the hardest, looked up once', () => {
  const s = run({ ...calm, cpuTemp: 97 });
  expect(s.whoWorks.running).toBe(false);
  s.commit({ ...calm, cpuTemp: 97 });
  expect(s.whoWorks.running).toBe(true);
  s.whoWorks.running = false;
  s.busiest = 'Blender';
  s.commit({ ...calm, cpuTemp: 97, busiest: s.busiest });
  expect([s.banner.title, s.banner.detail]).toEqual(['CPU at 97°', 'Mostly Blender · hot for 30 seconds']);
  s.commit({ ...calm, cpuTemp: 97, busiest: s.busiest });
  expect(s.whoWorks.running).toBe(false);
  s.commit({ ...calm, cpuTemp: 60 });
  expect([s.active, s.busiest]).toEqual([[], '']);
});

test('the busiest app needs a core of its own and a third of all the work', () => {
  const units = list => JSON.stringify({ units: list.map(([label, cpu]) => ({ label, cpu })) });
  expect(busiest(units([['T3 Code', 420], ['Zen', 90]]))).toBe('T3 Code');
  expect(busiest(units([['Zen', 60], ['Hyprland', 10]]))).toBe('');
  expect(busiest(units([['a', 150], ['b', 149], ['c', 148], ['d', 147]]))).toBe('');
  expect(busiest('')).toBe('');
});
