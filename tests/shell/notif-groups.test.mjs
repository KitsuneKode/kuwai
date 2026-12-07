import { describe, expect, test } from 'bun:test';
import { bucketOf, clearedText, compareGroups, ghostOf, groupKeyOf, grouped, isUpdate } from '../../shell/services/notifGroups.mjs';

const now = Date.parse('2026-12-08T12:00:00Z');
const min = 60000;
const n = (o) => Object.assign({ app: 'App', title: 't', body: 'b', status: '', time: now - min, urgency: 1, severity: 'normal', replyable: false, quiet: false, bulk: false, discard: false }, o);
const all = () => true;

describe('buckets: what needs you first, the ambient last', () => {
  test('critical, warnings and agents asking need you', () => {
    expect(bucketOf(n({ severity: 'critical' }))).toBe('needs-you');
    expect(bucketOf(n({ severity: 'warning' }))).toBe('needs-you');
    expect(bucketOf(n({ app: 'Codex', jump: '1:2', agentState: 'waiting' }))).toBe('needs-you');
  });
  test('bulk mail, bots, low urgency and news apps are ambient', () => {
    expect(bucketOf(n({ app: 'Gmail', bulk: true, replyable: true }))).toBe('ambient');
    expect(bucketOf(n({ app: 'Gmail', replyable: false }))).toBe('ambient');
    expect(bucketOf(n({ quiet: true }))).toBe('ambient');
    expect(bucketOf(n({ urgency: 0 }))).toBe('ambient');
    expect(bucketOf(n({ app: 'Morning News' }))).toBe('ambient');
  });
  test('a person writing, a calendar reminder: normal', () => {
    expect(bucketOf(n({ app: 'Gmail', replyable: true }))).toBe('normal');
    expect(bucketOf(n({ app: 'Calendar', title: 'Stand-up in 10 minutes' }))).toBe('normal');
  });
});

describe('Gmail: people and updates are two groups', () => {
  test('bulk or no-reply mail is an update', () => {
    expect(isUpdate(n({ app: 'Gmail', bulk: true, replyable: true }))).toBe(true);
    expect(isUpdate(n({ app: 'Gmail', replyable: true }))).toBe(false);
    expect(isUpdate(n({ app: 'Slack', bulk: true }))).toBe(false);
    expect(groupKeyOf(n({ app: 'Gmail', bulk: true }))).toBe('Gmail · Updates');
    expect(groupKeyOf(n({ app: 'Gmail', replyable: true }))).toBe('Gmail');
  });
  test('grouped splits them and keeps the app for the icon', () => {
    const g = grouped([n({ app: 'Gmail', replyable: true }), n({ app: 'Gmail', bulk: true, time: now })], all);
    expect(g.map(x => [x.key, x.app, x.label])).toEqual([['Gmail', 'Gmail', 'Gmail'], ['Gmail · Updates', 'Gmail', 'Gmail · Updates']]);
  });
});

describe('grouped: sorted by [bucket, newest]', () => {
  test('a needs-you group outranks a newer normal one; ambient sinks under older normal ones', () => {
    const items = [
      n({ app: 'Digest News', time: now }),
      n({ app: 'Slack', time: now - 2 * min }),
      n({ app: 'Backups', severity: 'warning', time: now - 30 * min }),
      n({ app: 'Mail', time: now - 5 * min }),
      n({ app: 'Slack', time: now - 50 * min })
    ];
    const g = grouped(items, all);
    expect(g.map(x => x.key)).toEqual(['Backups', 'Slack', 'Mail', 'Digest News']);
    expect(g.find(x => x.key === 'Slack').items.length).toBe(2);
    expect(g.find(x => x.key === 'Slack').latest).toBe(now - 2 * min);
  });
  test('one needing item lifts its whole group', () => {
    const g = grouped([n({ app: 'CI', quiet: true, time: now }), n({ app: 'CI', severity: 'critical', time: now - 9 * min })], all);
    expect(g[0].bucket).toBe('needs-you');
  });
  test('filtered and discarded items are left out', () => {
    const g = grouped([n({ app: 'A', discard: true }), n({ app: 'B' })], i => i.app !== 'C');
    expect(g.map(x => x.key)).toEqual(['B']);
    expect(compareGroups({ bucket: 'normal', latest: 1 }, { bucket: 'normal', latest: 2 })).toBeGreaterThan(0);
  });
});

describe('the ghost a cleared group leaves', () => {
  const items = [n({ app: 'A', time: now }), n({ app: 'B', time: now - min }), n({ app: 'C', time: now - 2 * min })];
  test('stands where the group stood, with what went and when', () => {
    const before = grouped(items, all, i => 'icon:' + i.app);
    const ghost = ghostOf(before[1], before, 3, now);
    expect(ghost).toEqual({ key: 'B', app: 'B', label: 'B', icon: 'icon:B', count: 3, at: now, index: 1 });
    const after = grouped(items.filter(i => i.app !== 'B'), all, undefined, ghost);
    expect(after.map(x => [x.key, !!x.ghost])).toEqual([['A', false], ['B', true], ['C', false]]);
    expect(after[1].items).toEqual([]);
    expect(after[1].count).toBe(3);
    expect(clearedText(3)).toBe('3 cleared');
  });
  test('gives way once its group is back (undo, or a new one arrived)', () => {
    const ghost = ghostOf({ key: 'B', app: 'B', label: 'B', icon: '' }, [], 1, now);
    const g = grouped(items, all, undefined, ghost);
    expect(g.filter(x => x.ghost)).toEqual([]);
    expect(ghost.index).toBe(0);
  });
  test('an index past the end lands at the end', () => {
    const g = grouped(items.slice(0, 1), all, undefined, { key: 'Z', app: 'Z', label: 'Z', icon: '', count: 2, at: now, index: 9 });
    expect(g.map(x => x.key)).toEqual(['A', 'Z']);
  });
});
