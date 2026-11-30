import { expect, test } from 'bun:test';
import { readFileSync } from 'node:fs';

const read = p => readFileSync(new URL('../../' + p, import.meta.url), 'utf8');

test('a shell that starts while the screens are dimmed puts them back at once', () => {
  const shell = read('shell/shell.qml');
  expect(shell).toMatch(/readonly property var \w+: Dim\n/);
  const dim = read('shell/services/Dim.qml');
  expect(dim).toMatch(/Component\.onCompleted: if \(saved\.text\(\) !== ""\) up\(\)/);
});

test('one owner dims and wakes the screens: the idle ladder, never the saver on its own', () => {
  const saver = read('shell/modules/screensaver/Screensaver.qml');
  expect(saver).not.toMatch(/Dim\.(down|up)\(/);
  const idle = read('shell/services/Idle.qml');
  expect(idle).toMatch(/isIdle && enabled\) \{ down = true; Dim\.down\(\)/);
  expect(idle).toMatch(/onEnabledChanged: if \(!enabled && down\) \{ down = false; Dim\.up\(\)/);
});
