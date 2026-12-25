import { test, expect } from 'bun:test';
import { readFileSync } from 'node:fs';
import { notesFor, due, groupNotes, iconForGroup, toneForGroup, splitNote } from '../../shell/services/welcomeNotes.mjs';

test('a release section becomes plain bullets with their group', () => {
  const md = '# Changelog\n\n## Unreleased\n- not this\n\n## 0.2.0 — 2026-12-01\n\n### The notch\n- One `surface`, the\n  [notch](x) grown\n- Two\n\n### Install\n- **Three**\n\n## 0.1.0\n- old\n';
  expect(notesFor(md, '0.2.0')).toEqual([
    { group: 'The notch', text: 'One surface, the notch grown' },
    { group: 'The notch', text: 'Two' },
    { group: 'Install', text: 'Three' },
  ]);
  expect(notesFor(md, '0.3.0')).toEqual([]);
});
test('a long release shows two notes from each group before it runs out of room', () => {
  const md = '## 0.3.0\n### A\n- a1\n- a2\n- a3\n### B\n- b1\n- b2\n- b3\n### C\n- c1\n';
  expect(notesFor(md, '0.3.0', 5).map(n => n.text)).toEqual(['a1', 'a2', 'b1', 'b2', 'c1']);
  expect(notesFor(md, '0.3.0', 7).map(n => n.text)).toEqual(['a1', 'a2', 'a3', 'b1', 'b2', 'b3', 'c1']);
});
test('which welcome is due', () => {
  expect(due('', '0.2.0')).toBe('first');
  expect(due('0.1.0', '0.2.0')).toBe('new');
  expect(due('0.2.0', '0.2.0')).toBe('');
  expect(due('0.10.0', '0.9.1')).toBe('');
  expect(due('0.1.0', '')).toBe('');
});
test('the shipped changelog has notes for the shipped version', () => {
  const v = readFileSync(new URL('../../VERSION', import.meta.url), 'utf8').trim();
  expect(iconForGroup('Who is calling')).toBe('phone-call');
  expect(iconForGroup('Undo the last system update')).toBe('arrow-counter-clockwise');
  expect(iconForGroup('Put a saved machine back')).toBe('floppy-disk');
  expect(iconForGroup('kuwai knows more laptops')).toBe('laptop');
  expect(iconForGroup('Pulling feels the same everywhere')).toBe('hand-grabbing');
  const md = readFileSync(new URL('../../CHANGELOG.md', import.meta.url), 'utf8');
  expect(notesFor(md, v).length).toBeGreaterThan(2);
});
test('splitNote extracts a concise lead and detail when present', () => {
  expect(splitNote('')).toEqual({ lead: '', detail: '', text: '' });
  expect(splitNote('Short release bullet.')).toEqual({
    lead: 'Short release bullet.',
    detail: '',
    text: 'Short release bullet.',
  });
  expect(splitNote('Notifications and Controls are the island panels: going between panels is one smooth morph.')).toEqual({
    lead: 'Notifications and Controls are the island panels',
    detail: 'Going between panels is one smooth morph.',
    text: 'Notifications and Controls are the island panels: going between panels is one smooth morph.',
  });
  expect(splitNote('Rollback undoes migrations. A migration names what it changes first.')).toEqual({
    lead: 'Rollback undoes migrations.',
    detail: 'A migration names what it changes first.',
    text: 'Rollback undoes migrations. A migration names what it changes first.',
  });
});
test('groupNotes groups items in order with contextual icons and tones', () => {
  expect(groupNotes([])).toEqual([]);
  expect(groupNotes(null)).toEqual([]);
  const grouped = groupNotes([
    { group: 'The notch', text: 'First notch item.' },
    { group: 'Security', text: 'Signed releases only.' },
    { group: 'The notch', text: 'Second notch item.' },
    { group: '', text: 'Ungrouped item.' },
  ]);
  expect(grouped.map(g => [g.group, g.icon, g.tone, g.items.length])).toEqual([
    ['The notch', 'app-window', 'accent', 2],
    ['Security', 'shield-check', 'green', 1],
    ['Highlights', 'list-bullets', 'muted', 1],
  ]);
  expect(iconForGroup('Install and updates')).toBe('package');
  expect(toneForGroup('Install and updates')).toBe('blue');
  expect(iconForGroup('Polish before the announcement')).toBe('paint-brush');
  expect(toneForGroup('Polish before the announcement')).toBe('purple');
  expect(iconForGroup('Motion')).toBe('sparkle');
  expect(iconForGroup('Your other computers, one step away')).toBe('desktop-tower');
  const md = readFileSync(new URL('../../CHANGELOG.md', import.meta.url), 'utf8');
  const v = readFileSync(new URL('../../VERSION', import.meta.url), 'utf8').trim();
  const icons = groupNotes(notesFor(md, v, 14)).map(g => g.icon);
  expect(icons).not.toContain('list-bullets');
  expect(new Set(icons).size).toBe(icons.length);
});
