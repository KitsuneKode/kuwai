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

test('a working row is calm: no breathing brand glow, its chip and newest step in the working tone', () => {
  expect(src).not.toContain('AmbientGlow');
  expect(src).not.toContain('brandOf');
  expect(src).toContain('Ui.Chip { text: ap.pillText(row.modelData); tone: ap.tone(row.modelData.state) }');
  expect(src).toContain('stepRow.newest ? ap.tone("working")');
});
