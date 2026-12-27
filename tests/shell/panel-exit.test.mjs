import { describe, expect, test } from 'bun:test';
import { readFileSync } from 'node:fs';
import { closeLanding, exitReveal, holdsExpanded, COLLAPSE_HOLD_MS } from '../../shell/modules/island/panelSwipe.mjs';
import { surface } from "../helpers/surfaces.mjs";

const bar = surface("shell/modules/island/IslandBar.qml");
const closing = bar.slice(bar.indexOf('onPanelHereChanged: {'), bar.indexOf('Connections {', bar.indexOf('onPanelHereChanged: {')));

describe('a closing panel goes straight home', () => {
  test('a click outside, Esc, the notch or a swipe up land on the resting notch, even with the pointer over the panel', () => {
    expect(closeLanding({ backHome: false, hovered: true, inHoverBox: true })).toBe('rest');
    expect(closeLanding({ backHome: false, hovered: false, inHoverBox: false })).toBe('rest');
  });

  test('only Back to the island, with the pointer where the hover view grows, returns to the hover view', () => {
    expect(closeLanding({ backHome: true, hovered: true, inHoverBox: true })).toBe('hover');
    expect(closeLanding({ backHome: true, hovered: true, inHoverBox: false })).toBe('rest');
    expect(closeLanding({ backHome: true, hovered: false, inHoverBox: true })).toBe('rest');
  });

  test('the island bar no longer lets hover turn a close into the hover size, and pushes the notch under the pointer', () => {
    expect(closing).not.toMatch(/if \(hovered\) grown = true/);
    expect(closing).toMatch(/PanelSwipe\.closeLanding\(/);
    expect(closing).toMatch(/grown = landing === "hover"/);
    expect(closing).toMatch(/if \(!grown && hovered\) pushed = true/);
  });

  test('Back from the chevron, a right click or the mouse back button arms the return, only for a panel the island opened', () => {
    expect(bar).toMatch(/function backByPointer\(\) \{\s*backAt = !Island\.inner && Island\.history\.length === 1 && Island\.history\[0\] === "island" \? Date\.now\(\) : 0;\s*Island\.back\(\);/);
    expect(bar).toMatch(/id: backArea;[^\n]*onClicked: win\.backByPointer\(\)/);
    expect(bar).toMatch(/acceptedButtons: Qt\.RightButton \| Qt\.BackButton\s*onTapped: win\.backByPointer\(\)/);
  });
});

describe('the content leaves with the shape', () => {
  test('it fades over the first two thirds of the way home, smoothly, never cut at 80 %', () => {
    expect(exitReveal(1)).toBe(1);
    expect(exitReveal(0.34)).toBe(0);
    expect(exitReveal(0)).toBe(0);
    expect(exitReveal(0.8)).toBeGreaterThan(0.6);
    expect(exitReveal(0.8)).toBeLessThan(1);
    let last = 1;
    for (let pv = 1; pv >= 0; pv -= 0.05) { const k = exitReveal(pv); expect(k).toBeLessThanOrEqual(last + 1e-9); last = k; }
  });

  test('closing, it fades on its spring alone and shrinks with the shape instead of being cut when the shape clips it', () => {
    expect(bar).toMatch(/leaving \? PanelSwipe\.exitReveal\(pv\.value\)/);
    expect(bar).toMatch(/opacity: byKey \|\| leaving \? k : k \* fit\.shown/);
    expect(bar).toMatch(/leaving \? Math\.min\(0\.95 \+ 0\.05 \* k, win\.exitScale\(width, height\)\)/);
    expect(bar).toMatch(/\(panelScope\.byKey \|\| panelScope\.leaving \? 0 : -Theme\.s2\) \* \(1 - panelScope\.k\)/);
  });

  test('a drag is dropped when a surface opens and handed to the shape when it leaves', () => {
    expect(bar).toMatch(/onShownPanelChanged: \{ pullGesture\.reset\(\);/);
    expect(bar).toMatch(/onHoverFullChanged: \{ pullGesture\.settle\(\); if \(!hoverFull\) markExit\(\); \}/);
    expect(closing).toMatch(/if \(panelHere\) pullGesture\.reset\(\); else pullGesture\.settle\(\);/);
    expect(bar).toMatch(/win\.sh\.value = Math\.max\(0, win\.sh\.value - off\);/);
  });
});

describe('the window keeps constant height so Hyprland never squashes a buffer on close', () => {
  test('panelSwipe still exports holdsExpanded for callers while IslandBar holds implicitHeight at maxWinH', () => {
    expect(holdsExpanded({ wanted: true, settled: true, loaded: false })).toBe(true);
    expect(holdsExpanded({ wanted: false, settled: false, loaded: false })).toBe(true);
    expect(holdsExpanded({ wanted: false, settled: true, loaded: true })).toBe(true);
    expect(holdsExpanded({ wanted: false, settled: true, loaded: false })).toBe(false);
    expect(COLLAPSE_HOLD_MS).toBe(120);
    expect(bar).toMatch(/implicitWidth: Math\.max\(maxWinW, /);
    expect(bar).toMatch(/implicitHeight: sharedStrip \? Math\.min\(maxWinH, [^\n]*\) : maxWinH/);
    expect(bar).not.toMatch(/islandExpanded \? maxWinH/);
  });
});

describe('rapid switches never cross-fade a panel over itself', () => {
  test('back to the panel still showing drops the pending swap', () => {
    const conn = bar.slice(bar.indexOf('function onPanelChanged()'), bar.indexOf('function swapNow()'));
    expect(conn).toMatch(/\} else \{\s*[^}]*panelGhost\.pending = "";\s*swapLater\.stop\(\);\s*win\.shownPanel = Island\.panel;/);
  });
});
