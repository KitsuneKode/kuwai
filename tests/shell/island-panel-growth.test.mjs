import { describe, expect, test } from 'bun:test';
import { readFileSync } from 'node:fs';
import { fitIn, panelFit, settledPanel } from '../../shell/modules/island/islandMorph.mjs';
import { surface } from "../helpers/surfaces.mjs";

const bar = surface("shell/modules/island/IslandBar.qml");

function play({ from, to, panel, settled, steps = 20 }) {
  const seen = [];
  let fitted = settled;
  for (let i = 0; i <= steps; i++) {
    const s = i / steps;
    const shapeW = from.w + (to.w - from.w) * s;
    const shapeH = from.h + (to.h - from.h) * s;
    const raw = fitIn(shapeW, shapeH, to.w, to.h);
    const gate = panelFit(raw, panel, fitted);
    seen.push(gate);
    fitted = settledPanel(raw.scale, panel, fitted);
  }
  return { seen, fitted };
}

describe('a panel growing in place never flashes empty glass', () => {
  test('the same panel growing by more than a quarter keeps its content fully shown', () => {
    const { seen } = play({ from: { w: 640, h: 420 }, to: { w: 640, h: 760 }, panel: 'system', settled: 'system' });
    for (const gate of seen) {
      expect(gate.shown).toBe(1);
      expect(gate.scale).toBe(1);
    }
  });

  test('loading to a long list, wider and taller, stays opaque the whole way', () => {
    const { seen } = play({ from: { w: 460, h: 220 }, to: { w: 800, h: 700 }, panel: 'updates', settled: 'updates' });
    expect(Math.min(...seen.map(g => g.shown))).toBe(1);
  });

  test('another panel arriving still waits for room and cross-fades in', () => {
    const { seen, fitted } = play({ from: { w: 460, h: 300 }, to: { w: 800, h: 700 }, panel: 'theme', settled: 'calendar' });
    expect(seen[0].shown).toBe(0);
    expect(seen[seen.length - 1].shown).toBe(1);
    for (let i = 1; i < seen.length; i++) expect(seen[i].shown).toBeGreaterThanOrEqual(seen[i - 1].shown);
    expect(fitted).toBe('theme');
  });

  test('opening from the notch fades in with the shape', () => {
    const { seen, fitted } = play({ from: { w: 200, h: 36 }, to: { w: 640, h: 500 }, panel: 'system', settled: '' });
    expect(seen[0].shown).toBe(0);
    expect(seen[seen.length - 1].shown).toBe(1);
    expect(fitted).toBe('system');
  });

  test('a panel only counts as fitted once it is whole, and never under no name', () => {
    expect(settledPanel(0.5, 'system', '')).toBe('');
    expect(settledPanel(0.99, 'system', '')).toBe('system');
    expect(settledPanel(1, '', 'system')).toBe('system');
    expect(panelFit({ scale: 0.9, shown: 0 }, '', '')).toEqual({ scale: 0.9, shown: 0 });
  });

  test('IslandBar gates the panel on panelFit and forgets the fit on every panel change', () => {
    expect(bar).toMatch(/readonly property var fit: Morph\.panelFit\(win\.fitIn\(width, height\), win\.shownPanel, win\.fitPanel\)/);
    expect(bar).toMatch(/onShownPanelChanged: \{[^\n]*fitPanel = ""; Qt\.callLater\(settleFit\); \}/);
    expect(bar).toMatch(/onPanelHereChanged: \{\n\s+if \(panelHere\) pullGesture\.reset\(\); else pullGesture\.settle\(\);\n\s+fitPanel = "";/);
    expect(bar).toMatch(/onFitScaleChanged: win\.settleFit\(\)/);
    const body = readFileSync(new URL('../../shell/modules/island/IslandBody.qml', import.meta.url), 'utf8');
    expect(body).toMatch(/^Item \{\n    id: body\n/m);
    expect(body).toMatch(/\n    clip: true\n/);
  });
});
