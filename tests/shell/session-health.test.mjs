import { expect, test } from 'bun:test';
import * as SessionHealth from '../../shell/services/sessionHealth.mjs';

const GB = 1048576;

test('parseFailedUnits splits backups from services, deduplicates path+service pairs, and skips anonymous runs', () => {
  const sample = [
    '● kunai-wip-backup.service loaded failed failed Back up unpushed Kunai branches',
    '● shiori-watch.path loaded failed failed Watch Downloads for Shiori',
    '● shiori-watch.service loaded failed failed Incremental Shiori index',
    '● run-p9999-i1234.service loaded failed failed [systemd-run] transient test',
  ].join('\n');
  const parsed = SessionHealth.parseFailedUnits(sample);
  expect(parsed.backups.map(u => [u.unit, u.label])).toEqual([['kunai-wip-backup.service', 'Kunai Wip Backup']]);
  expect(parsed.services.map(u => [u.unit, u.label])).toEqual([['shiori-watch.service', 'Shiori Watch']]);
});

test('alerts build plain-word health items with actions and no paths or exit codes', () => {
  const items = SessionHealth.alerts({
    failedText: [
      'kunai-wip-backup.service loaded failed failed Nightly backup',
      'shiori-watch.service loaded failed failed File finder watch',
    ].join('\n'),
    swapTotalKiB: 38 * GB,
    swapFreeKiB: 16 * GB,
  });
  expect(items.map(i => i.id)).toEqual(['health:backup', 'health:units', 'health:swap']);
  expect(items[0]).toMatchObject({
    title: 'A backup stopped',
    detail: 'Kunai Wip Backup didn’t finish',
    action: 'Run again',
    runUnit: 'kunai-wip-backup.service',
  });
  expect(items[1]).toMatchObject({
    title: 'A background service stopped',
    detail: 'Shiori Watch stopped working',
    action: 'Open check',
    panel: 'settings',
    settingsPage: 'about',
  });
  expect(items[2]).toMatchObject({
    title: 'Swap is over half full',
    action: 'Open System',
    panel: 'system',
  });
  for (const item of items) {
    expect(item.title + ' ' + item.detail).not.toMatch(/\/|exit|status|systemctl/i);
  }
});

test('swap at or below half full produces no alert', () => {
  expect(SessionHealth.alerts({ failedText: '', swapTotalKiB: 20 * GB, swapFreeKiB: 10 * GB })).toEqual([]);
  expect(SessionHealth.alerts({ failedText: '', swapTotalKiB: 20 * GB, swapFreeKiB: 12 * GB })).toEqual([]);
});

test('tell announces each issue once, persists across restarts, and resets once cleared', () => {
  const backup = SessionHealth.alerts({ failedText: 'kunai-wip-backup.service loaded failed failed Backup' });
  const first = SessionHealth.tell(backup, {});
  expect(first.say.map(a => a.id)).toEqual(['health:backup']);
  expect(first.told).toEqual({ 'health:backup': 'kunai-wip-backup.service' });

  const repeat = SessionHealth.tell(backup, first.told);
  expect(repeat.say).toEqual([]);
  expect(repeat.told).toEqual(first.told);

  const cleared = SessionHealth.tell([], repeat.told);
  expect(cleared.say).toEqual([]);
  expect(cleared.told).toEqual({});

  const again = SessionHealth.tell(backup, cleared.told);
  expect(again.say.map(a => a.id)).toEqual(['health:backup']);
});

test('safeUnitName rejects flags, paths, and non-service units', () => {
  expect(SessionHealth.safeUnitName('kunai-wip-backup.service')).toBe(true);
  expect(SessionHealth.safeUnitName('foo@bar.service')).toBe(true);
  expect(SessionHealth.safeUnitName('--help')).toBe(false);
  expect(SessionHealth.safeUnitName('../evil.service')).toBe(false);
  expect(SessionHealth.safeUnitName('shiori-watch.path')).toBe(false);
  expect(SessionHealth.safeUnitName('a; rm -rf /.service')).toBe(false);
});
