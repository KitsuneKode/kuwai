import { describe, expect, test } from 'bun:test';
import { readFileSync } from 'node:fs';
import * as P from '../../shell/services/powerActions.mjs';
import * as K from '../../shell/modules/lock/lockKeys.mjs';
import { KEY, MOD } from '../../shell/services/keynav.mjs';

const read = p => readFileSync(new URL('../../' + p, import.meta.url), 'utf8');
const all = { sleep: 'yes', hibernate: 'yes', reboot: 'yes', poweroff: 'yes' };
const answer = (over = {}) => P.reading(JSON.stringify({ can: all, sleep: 'ready', end: 'ready', ticket: '', ...over }));

describe('what the machine offers', () => {
  test('everything it can do, restart and shut down last', () => {
    expect(P.onLock(answer())).toEqual(['screens', 'sleep', 'hibernate', 'reboot', 'poweroff']);
  });
  test('hibernate only on a clear yes; an unanswered question hides nothing else', () => {
    for (const said of ['na', 'no', 'challenge', '']) expect(P.onLock(answer({ can: { ...all, hibernate: said } }))).not.toContain('hibernate');
    expect(P.onLock(answer({ can: { ...all, hibernate: 'inhibited' } }))).toContain('hibernate');
    for (const junk of ['', 'no', '[]', '{"can":3}']) expect(P.onLock(P.reading(junk))).toEqual(['screens', 'sleep', 'reboot', 'poweroff']);
  });
  test('sleep a machine cannot do is not offered', () => {
    expect(P.onLock(answer({ can: { ...all, sleep: 'na', reboot: 'no' } }))).toEqual(['screens', 'hibernate', 'poweroff']);
  });
});

describe('what happens when one is chosen', () => {
  test('sleep goes at once, restart and shut down always ask', () => {
    expect(P.verdict('sleep', answer()).step).toBe('go');
    for (const id of ['reboot', 'poweroff']) {
      const v = P.verdict(id, answer());
      expect(v.step).toBe('ask');
      expect(v.ends).toBe(true);
    }
    expect(P.verdict('poweroff', answer()).title).toBe('Shut down now?');
    expect(P.verdict('reboot', P.reading('')).step).toBe('ask');
  });
  test('running work asks and carries its ticket', () => {
    const v = P.verdict('sleep', answer({ sleep: 'agents', ticket: '42' }));
    expect([v.step, v.ticket, v.confirm]).toEqual(['ask', '42', 'Sleep anyway']);
    expect(P.command('sleep', '/b', v.ticket)).toEqual(['/b/kuwai', 'sleep', '--pause-agents', '42']);
    expect(P.command('hibernate', '/b', v.ticket)).toEqual(['/b/kuwai-sleep', 'hibernate', '--pause-agents', '42']);
  });
  test('an update stops all of them, whoever noticed it', () => {
    for (const id of ['sleep', 'hibernate', 'reboot', 'poweroff']) {
      expect(P.verdict(id, answer(), { updating: true }).step).toBe('say');
      expect(P.verdict(id, answer({ sleep: 'updates', end: 'updates' })).say).toMatch(/update is installing/);
    }
  });
  test('a block or a locked-down policy is said plainly, without a name', () => {
    const blocked = { can: { ...all, reboot: 'challenge' }, sleep: 'blocked', end: 'blocked', who: 'T3 Code', why: 'secret work' };
    for (const id of ['sleep', 'hibernate', 'reboot', 'poweroff']) {
      const v = P.verdict(id, answer(blocked));
      expect(v.step).toBe('say');
      expect(JSON.stringify(v)).not.toMatch(/T3|secret|kuwai|systemctl|\//);
    }
    expect(P.verdict('reboot', answer(blocked)).say).toBe('Unlock to restart.');
  });
  test('turning the screens off is never held up', () => {
    expect(P.verdict('screens', answer({ sleep: 'blocked' }), { updating: true }).step).toBe('go');
  });
});

test('the island and the login screen say the same words with the same marks', () => {
  const panel = read('shell/modules/island/PowerPanel.qml');
  for (const [id, a] of [['sleep', P.ACTIONS.sleep], ['reboot', P.ACTIONS.reboot], ['off', P.ACTIONS.poweroff]])
    expect(panel).toMatch(new RegExp(`id: "${id}", label: Tr\\.t\\("${a.label}"\\).*glyph: "${a.glyph}".*bye: "${a.bye}"`));
  const greeter = read('shell/modules/lock/GreeterView.qml');
  for (const id of ['sleep', 'reboot', 'poweroff']) expect(greeter).toContain(`label: Actions.ACTIONS.${id}.label`);
});

const press = (key, text = '', modifiers = 0) => ({ key, text, modifiers });
const rest = { empty: true, open: false, cards: 2 };

describe('keys from the password', () => {
  test('letters, Enter and shortcuts stay with the password', () => {
    for (const e of [press(0x41, 'a'), press(KEY.Space, ' '), press(KEY.Return, '\r'), press(KEY.Escape), press(KEY.Down, '', MOD.Control)])
      expect(K.fromField(e, rest)).toBe('');
  });
  test('Tab steps on, arrows enter the cards only while the password is empty', () => {
    expect(K.fromField(press(KEY.Tab, '\t'), rest)).toBe('next');
    expect(K.fromField(press(KEY.Backtab, '', MOD.Shift), rest)).toBe('previous');
    expect(K.fromField(press(KEY.Tab, '', MOD.Shift), rest)).toBe('previous');
    expect(K.inMenu(press(KEY.Tab, '', MOD.Shift), 0, 5)).toBe('previous');
    expect(K.fromField(press(KEY.Down), rest)).toBe('cards-first');
    expect(K.fromField(press(KEY.Up), rest)).toBe('cards-last');
    expect(K.fromField(press(KEY.Down), { ...rest, empty: false })).toBe('');
    expect(K.fromField(press(KEY.Down), { ...rest, cards: 0 })).toBe('');
  });
  test('with the menu opened by the pointer, arrows enter it, Esc and typing close it', () => {
    const open = { ...rest, open: true };
    expect(K.fromField(press(KEY.Down), open)).toBe('menu-first');
    expect(K.fromField(press(KEY.Up), open)).toBe('menu-last');
    expect(K.fromField(press(KEY.Escape), open)).toBe('close');
    expect(K.fromField(press(0x41, 'a'), open)).toBe('type');
  });
});

test('Right opens a card to read, Left or Esc closes it, nothing else does', () => {
  expect(K.fold(press(KEY.Right), false)).toBe(true);
  expect(K.fold(press(KEY.Left), false)).toBe(null);
  expect(K.fold(press(KEY.Escape), false)).toBe(null);
  expect(K.fold(press(KEY.Left), true)).toBe(false);
  expect(K.fold(press(KEY.Escape), true)).toBe(false);
  expect(K.fold(press(KEY.Right), true)).toBe(null);
  expect(K.fold(press(KEY.Right, '', MOD.Control), false)).toBe(null);
});

test('the player has one tab stop, and arrows skip what it cannot do', () => {
  expect(K.stop(1, [true, true, true], 1)).toBe(1);
  expect(K.stop(2, [true, true, false], 1)).toBe(1);
  expect(K.stop(0, [false, false, true], 1)).toBe(2);
  expect(K.across(KEY.Left, 1, [false, true, true])).toBe(1);
  expect(K.across(KEY.Right, 1, [false, true, true])).toBe(2);
  expect(K.across(KEY.Down, 1, [true, true, true])).toBe(-1);
});

test('down past the last card goes back to the password', () => {
  expect(K.down(press(KEY.Down), 0, 2)).toBe(1);
  expect(K.down(press(KEY.Down), 1, 2)).toBe('leave');
  expect(K.down(press(KEY.Up), 0, 2)).toBe(0);
  expect(K.down(press(0x41, 'a'), 0, 2)).toBe(null);
});

test('a card that goes hands the keyboard to its neighbour', () => {
  expect(K.heir(['a', 'b', 'c'], 1, ['a', 'c'])).toBe(2);
  expect(K.heir(['a', 'b'], 1, ['a'])).toBe(0);
  expect(K.heir(['a', 'b'], 0, ['a', 'b'])).toBe(0);
  expect(K.heir(['a'], 0, [])).toBe(-1);
});

test('the menu wraps, Tab leaves it, Esc closes it', () => {
  expect(K.inMenu(press(KEY.Down), 4, 5)).toBe(0);
  expect(K.inMenu(press(KEY.End), 0, 5)).toBe(4);
  expect(K.inMenu(press(KEY.Tab), 0, 5)).toBe('next');
  expect(K.inMenu(press(KEY.Escape), 0, 5)).toBe('close');
  expect(K.inMenu(press(0x41, 'a'), 0, 5)).toBe(null);
});

test('the key that wakes is swallowed with its repeats, the next one is not', () => {
  let s = K.waking({ armed: true, key: 0 }, 0x41, false);
  expect(s.eaten).toBe(true);
  s = K.waking(s, 0x41, true);
  expect(s.eaten).toBe(true);
  s = K.waking(s, 0x41, false);
  expect(s.eaten).toBe(false);
  expect(K.waking(s, 0x41, true).eaten).toBe(false);
});
