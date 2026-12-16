import { describe, expect, test } from 'bun:test';
import { readFileSync } from 'node:fs';
import * as D from '../../shell/services/dictationLive.mjs';
import { surface } from "../helpers/surfaces.mjs";

const take = { phase: 'listening', here: true, away: false };

describe('where a take shows: in the island, or beside it', () => {
  test('a free island holds the take itself', () => {
    expect(D.stage(take)).toEqual({ mode: 'island', warn: false });
  });
  test('whatever the island already shows stays, and the take splits out beside it', () => {
    for (const busy of [{ panel: 'agents' }, { panel: 'launcher' }, { grown: true }, { banner: true }, { peek: true }, { device: true }, { activity: 'moment' }, { activity: 'auth' }, { bare: true }])
      expect(D.stage({ ...take, ...busy, activity: busy.activity || 'vox' }).mode).toBe('split');
  });
  test('its own expanded view is not something else: no split for it', () => {
    expect(D.stage({ ...take, panel: 'dictation', activity: 'vox' }).mode).toBe('island');
  });
  test('a password prompt or a critical message beside it: the split warns', () => {
    expect(D.stage({ ...take, activity: 'auth', auth: true }).warn).toBe(true);
    expect(D.stage({ ...take, peek: true, critical: true, activity: 'vox' }).warn).toBe(true);
    expect(D.stage({ ...take, peek: true, activity: 'vox' }).warn).toBe(false);
  });
  test('not on this screen, locked, the saver up, or nothing live: nothing shows', () => {
    expect(D.stage({ ...take, here: false, panel: 'agents' }).mode).toBe('');
    expect(D.stage({ ...take, away: true, panel: 'agents' }).mode).toBe('');
    expect(D.stage({ ...take, phase: '' }).mode).toBe('');
  });
  test('every ending shows split too, with the same words', () => {
    for (const phase of D.ENDINGS) expect(D.stage({ ...take, phase, panel: 'usage' }).mode).toBe('split');
  });
});

describe('the key press shows before the helpers answer', () => {
  test('only the dictation keys mark a press', () => {
    for (const k of D.PRESSES) expect(D.press(k + ' 12\n')).toBe(k);
    expect(D.press('')).toBe('');
    expect(D.press('do 3')).toBe('');
    expect(D.press('rm -rf /')).toBe('');
  });
  test('from idle, F9, the toggle and the command key start listening at once', () => {
    for (const k of ['hold', 'toggle', 'command']) expect(D.guess(k, 'idle', 'idle', 0)).toBe('recording');
    expect(D.guess('toggle', '', '', 0)).toBe('recording');
  });
  test('listening, F9 or the toggle stop it: the bars turn to writing at once', () => {
    expect(D.guess('hold', 'streaming', 'streaming', 0)).toBe('transcribing');
    expect(D.guess('toggle', 'recording', 'recording', 0)).toBe('transcribing');
  });
  test('a brief F9 tap defers to Shuush, including a second tap while still listening', () => {
    expect(D.guess('hold', 'recording', 'recording', 120, 100)).toBe('');
    expect(D.guess('hold', 'recording', 'recording', 750, 500)).toBe('transcribing');
    expect(D.guess('release', 'idle', 'recording', D.TAP_MS + 50)).toBe('transcribing');
    expect(D.guess('release', 'recording', 'recording', D.TAP_MS - 50)).toBe('');
  });
  test('while writing, a press is the helper’s call (a queued take, or the cleanup skipped): no guess', () => {
    expect(D.guess('hold', 'transcribing', 'transcribing', 0)).toBe('');
    expect(D.guess('toggle', 'transcribing', 'transcribing', 0)).toBe('');
    expect(D.guess('command', 'recording', 'recording', 0)).toBe('');
  });
  test('cancel ends a live or writing take at once, and does nothing idle', () => {
    expect(D.guess('cancel', 'recording', 'recording', 0)).toBe('idle');
    expect(D.guess('cancel', 'transcribing', 'transcribing', 0)).toBe('idle');
    expect(D.guess('cancel', 'idle', 'recording', 0)).toBe('');
  });
  test('a guess lasts long enough for the slowest helper, and no longer', () => {
    expect(D.PRESS_MS).toBeGreaterThanOrEqual(1000);
    expect(D.PRESS_MS).toBeLessThanOrEqual(2000);
  });
});

describe('endings never lost, never in the way', () => {
  test('behind an asking card every ending waits its turn', () => {
    expect(D.later({ kind: 'delivered', at: 1 }, true).kind).toBe('delivered');
  });
  test('behind a command or a new take, only the endings you must act on wait', () => {
    for (const kind of D.MUST_SEE) expect(D.later({ kind, at: 1 }, false)).not.toBeNull();
    expect(D.later({ kind: 'delivered', at: 1 }, false)).toBeNull();
    expect(D.later({ kind: 'cancelled', at: 1 }, false)).toBeNull();
    expect(D.later(null, true)).toBeNull();
  });
  test('the engine stopping mid-take says so plainly', () => {
    const e = D.stopped(5);
    expect(D.said(e.kind, 'Kitty', '')).toBe('Stopped · nothing typed');
    expect(D.tone(e.kind)).toBe('bad');
    expect(D.glyph(e.kind)).toBe('warning-circle');
    expect(D.holdFor(e.kind)).toBeGreaterThan(3000);
    expect(D.said(e.kind, '', '')).not.toMatch(/voxtype|exit|status|\//i);
  });
});

describe('the take’s screen is its window’s', () => {
  test('a window address matches with or without 0x, in any case', () => {
    expect(D.sameWindow('0x55aa', '55AA')).toBe(true);
    expect(D.sameWindow('55aa', '0x55ab')).toBe(false);
    expect(D.sameWindow('', '')).toBe(false);
  });
});

describe('the split in the shell', () => {
  const bar = surface("shell/modules/island/IslandBar.qml");
  const sat = readFileSync(new URL('../../shell/modules/island/DictationSatellite.qml', import.meta.url), 'utf8');
  const live = readFileSync(new URL('../../shell/services/DictationLive.qml', import.meta.url), 'utf8');
  test('the satellite is its own file, under the island, and takes clicks only while out', () => {
    expect(bar).toContain('DictationSatellite {');
    expect(bar.indexOf('DictationSatellite {')).toBeLessThan(bar.indexOf('id: frame'));
    expect(bar).toContain('voxSat.visible && voxSat.enabled ? voxSat.inputTarget : null');
    expect(bar).not.toMatch(/component \w+:/);
  });
  test('the satellite never asks for the keyboard', () => {
    expect(sat).not.toMatch(/keyboardFocus|forceActiveFocus|focus:\s*true/);
  });
  test('a closed expanded view gives the user’s own panel back', () => {
    expect(live).toContain('if (Island.history.length) Island.back(); else Island.close();');
  });
  test('locking with a take running cancels it: its words never reach the lock’s field', () => {
    expect(live).toMatch(/onLockedChanged\(\)[\s\S]{0,200}root\.cancel\(\)/);
  });
});
