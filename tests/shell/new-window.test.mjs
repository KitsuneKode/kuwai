import { test, expect } from 'bun:test';
import { readFileSync } from 'node:fs';
import { parseOpen, takesKeyboard } from '../../shell/services/newWindow.mjs';

const read = p => readFileSync(new URL('../../' + p, import.meta.url), 'utf8');

test('the openwindow event reads as address, workspace, class and a title that may hold commas', () => {
  expect(parseOpen('5612,1,com.gabm.satty,shot, edited')).toEqual({ address: '5612', workspace: '1', cls: 'com.gabm.satty', title: 'shot, edited' });
});

test('a window Hyprland would have focused takes the keyboard from a panel: Satty on the workspace in view', () => {
  expect(takesKeyboard('56120500f990,1,com.gabm.satty,satty', ['1', '11'])).toBe('56120500f990');
  expect(takesKeyboard('56a,special:scratch,kitty,zsh', ['1', 'special:scratch'])).toBe('56a');
});

test('a window that would not have had focus leaves the panel be', () => {
  const shown = ['1'];
  expect(takesKeyboard('56a,4,kitty,zsh', shown)).toBe('');
  expect(takesKeyboard('56a,1,xwaylandvideobridge,', shown)).toBe('');
  expect(takesKeyboard('56a,1,plasma-changeicons,', shown)).toBe('');
  expect(takesKeyboard('56a,1,,', shown)).toBe('');
  expect(takesKeyboard('56a,1,jetbrains-idea,splash', shown)).toBe('');
  expect(takesKeyboard('56a,1,jetbrains-idea,win0', shown)).toBe('');
  expect(takesKeyboard('nothex,1,kitty,zsh', shown)).toBe('');
});

test('the never-focused windows are the ones hypr/kuwai/rules.lua keeps from focus', () => {
  const rules = read('hypr/kuwai/rules.lua');
  for (const cls of ['xwaylandvideobridge', 'plasma-changeicons']) expect(rules).toMatch(new RegExp(cls + '[^\\n]*no_(initial_)?focus = true'));
  expect(rules).toMatch(/jetbrains-splash[^\n]*no_focus = true/);
  expect(rules).toMatch(/title = "\^\(win\.\*\)\$"[^\n]*no_initial_focus = true/);
});

test('every surface that holds the keyboard yields to such a window, not only within 5 s of a launch', () => {
  const island = read('shell/services/Island.qml');
  expect(island).toMatch(/function yieldsTo\(data\)/);
  expect(island).toMatch(/NewWindow\.takesKeyboard\(/);
  expect(island).toMatch(/if \(to\) \{ root\.closeNotchMenu\(\); root\.giveFocus\(to\); \}/);
  expect(read('shell/modules/Shortcuts.qml')).toMatch(/Island\.closeNotchMenu\(\);/);
  expect(read('shell/modules/overview/Overview.qml')).toMatch(/Island\.yieldsTo\(event\.data\)/);
});
