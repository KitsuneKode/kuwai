import { expect, test } from 'bun:test';
import { readFileSync } from 'node:fs';

const read = p => readFileSync(new URL('../../' + p, import.meta.url), 'utf8');

test('the dictation ring reads the target window again at every take start, since shuush swaps the file and a watch on it goes stale', () => {
  const target = read('shell/modules/voxtype/VoxTarget.qml');
  expect(target).toMatch(/id: targetFile\n\s+path: root\.runtime \+ "\/voxtype\/target_window"/);
  expect(target).toMatch(/onTakingChanged: \{ if \(taking\) begin\(\);/);
  expect(target).toMatch(/function begin\(\) \{[^\n]*fieldFile\.reload\(\); targetFile\.reload\(\); \}/);
  expect(target).toMatch(/onLoaded: \{[\s\S]*?root\.lookNow\(\);\n\s+\}/);
  expect(target).toMatch(/function onVoxSinceChanged\(\) \{ targetFile\.reload\(\); \}/);
});

test('the field box is swapped in the same way: read at take start and again while the pill waits for it', () => {
  const target = read('shell/modules/voxtype/VoxTarget.qml');
  expect(target).toMatch(/id: fieldFile\n\s+path: root\.runtime \+ "\/voxtype\/field_box\.json"/);
  expect(target).toContain('running: fieldWait.running && root.waiting; onTriggered: fieldFile.reload()');
});
