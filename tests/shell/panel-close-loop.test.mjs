import { expect, test } from 'bun:test';
import { readFileSync } from 'node:fs';
import { surface } from "../helpers/surfaces.mjs";

const bar = surface("shell/modules/island/IslandBar.qml");

test('a closing panel keeps the size it had open: its hidden content can no longer re-size it and feed a layout loop', () => {
  expect(bar).toMatch(/readonly property size livePanelSize: panelLoader\.item/);
  expect(bar).toMatch(/property size panelSize: Qt\.size\(Theme\.panelS, 300\)\n/);
  expect(bar).toMatch(/Binding on panelSize \{ value: win\.livePanelSize; when: win\.panelHere && !!panelLoader\.item && panelLoader\.item\.implicitHeight > 0 && panelLoader\.item\.implicitWidth > 0; restoreMode: Binding\.RestoreNone \}/);
  expect(bar).not.toMatch(/readonly property size panelSize:/);
});

test('the panel content is sized from the held size, and its fade still reads the shape against it', () => {
  expect(bar).toMatch(/width: win\.panelSize\.width\n\s*height: win\.panelSize\.height/);
  expect(bar).toMatch(/readonly property var fit: Morph\.panelFit\(win\.fitIn\(width, height\), win\.shownPanel, win\.fitPanel\)/);
  expect(bar).toMatch(/opacity: leaving \? k : k \* \(win\.panelTracking \? 1 : fit\.shown\)/);
  expect(bar).toMatch(/function exitScale\(cw, ch\) \{ return Morph\.exitScale\(shapeW, frame\.height, Math\.min\(cw, exitW\), Math\.min\(ch, exitH\)\); \}/);
  expect(bar).toMatch(/visible: win\.panelHere \|\| opacity > 0\.05/);
});
