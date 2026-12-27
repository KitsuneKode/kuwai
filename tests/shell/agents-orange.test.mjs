import { test, expect } from 'bun:test';
import { readFileSync } from 'node:fs';
import { functions } from '../helpers/qml.mjs';

const panel = 'shell/modules/island/AgentsPanel.qml';
const src = readFileSync(new URL('../../' + panel, import.meta.url), 'utf8');
const Theme = { activityWarning: 'amber', orange: 'orange', red: 'red', green: 'green', cyan: 'cyan', textTertiary: 'grey' };

test('orange means "needs you" in the Agents panel: only an agent that waits on you is orange', () => {
  const { tone } = functions(panel, ['tone'], { Theme });
  expect(tone('needs')).toBe('orange');
  for (const s of ['working', 'done', 'idle', 'error', 'limited', 'recent']) expect(tone(s), s).not.toBe('orange');
  expect(tone('working')).toBe('cyan');
  expect(tone('limited')).toBe('amber');
});

test('a working row is calm: no breathing brand glow, one line without progress chips', () => {
  expect(src).not.toContain('AmbientGlow');
  expect(src).not.toContain('brandOf');
  expect(src).not.toContain('Ui.Chip');
  expect(src).not.toContain('stepRow');
  expect(src).toContain('forceStacked: (!work || family) && Theme.textScale >= 1.5');
});
