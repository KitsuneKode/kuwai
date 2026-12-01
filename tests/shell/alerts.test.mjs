import { expect, test } from 'bun:test';
import { functions } from '../helpers/qml.mjs';
import * as Sizes from '../../shell/services/sizes.mjs';
import * as DiskHealth from '../../shell/services/diskHealth.mjs';

// services/Alerts.qml's commit(): what earns the island's orange pill.
function alerts(v) {
  const s = functions('shell/services/Alerts.qml', ['commit'], {
    active: [], shown: {}, hot: 0, batteryLow: false, banner: null,
    bannerFor: { restart() {} }, Screens: { focusedName: '' }, Sizes, DiskHealth,
  });
  s.commit(v);
  return s.active.map(a => a.id);
}
const GB = 1048576;     // /proc/meminfo counts kB

test('a full swap beside plenty of free memory is not a warning', () => {
  expect(alerts({ MemTotal: 23 * GB, MemAvailable: 13 * GB, SwapTotal: 18 * GB, SwapFree: 1.6 * GB })).not.toContain('swap');
});

test('a full swap while memory is short is', () => {
  expect(alerts({ MemTotal: 23 * GB, MemAvailable: 3 * GB, SwapTotal: 18 * GB, SwapFree: 1 * GB })).toContain('swap');
});

function run(v) {
  const s = functions('shell/services/Alerts.qml', ['commit'], {
    active: [], shown: {}, hot: 0, batteryLow: false, banner: null,
    bannerFor: { restart() {} }, Screens: { focusedName: '' }, Sizes, DiskHealth,
  });
  s.commit(v);
  return s;
}
const calm = { MemTotal: 23 * GB, MemAvailable: 13 * GB };
const depot = { mount: '/d', name: 'Depot', total: 2e11, used: 1.2e11, free: 8e10, pct: 60, limit: 80, perWeek: 3e9, days: 9 };

test('a disk near its limit is a mark at rest, never a banner', () => {
  const s = run({ ...calm, trend: [depot] });
  expect(s.active.map(a => a.id)).toEqual(['disk-trend:/d']);
  expect(s.banner).toBe(null);
});

test('a loud alert still banners beside a quiet one', () => {
  const s = run({ ...calm, trend: [depot], disks: [{ mount: '/', use: 95, free: '9 GB' }] });
  expect(s.active.map(a => a.id)).toEqual(['disk:/', 'disk-trend:/d']);
  expect(s.banner.id).toBe('disk:/');
});

test('no trend read yet is no notice', () => {
  expect(run({ ...calm }).active).toEqual([]);
});
