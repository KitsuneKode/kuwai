import { expect, test } from 'bun:test';
import { readFileSync } from 'node:fs';

const read = p => readFileSync(new URL('../../' + p, import.meta.url), 'utf8');

test('GreeterSync debounces passwordless greeter sync on display, settings and wallpaper changes', () => {
  const src = read('shell/services/GreeterSync.qml');
  expect(src).toContain('pragma Singleton');
  expect(src).toContain('Paths.root + "/greeter/sync"');
  expect(src).toContain('monitoradded');
  expect(src).toContain('monitorremoved');
  expect(src).toContain('activelayout');
  expect(src).toContain('if (syncProc.running) { queued = true; return; }');
  expect(src).toContain('if (lastSettingsSig === "") { lastSettingsSig = settingsSig; return; }');
  const root = read('shell/shell.qml');
  expect(root).toContain('readonly property var greeterSync: GreeterSync');
});
