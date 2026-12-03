import { describe, expect, test } from 'bun:test';
import { readFileSync } from 'node:fs';
import { closeLanding, exitReveal, holdsExpanded, COLLAPSE_HOLD_MS } from '../../shell/modules/island/panelSwipe.mjs';

const bar = readFileSync(new URL('../../shell/modules/island/IslandBar.qml', import.meta.url), 'utf8');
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
    expect(bar).toMatch(/function backByPointer\(\) \{\s*backAt = !Island\.innerBack && Island\.history\.length === 1 && Island\.history\[0\] === "island" \? Date\.now\(\) : 0;\s*Island\.back\(\);/);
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
    expect(bar).toMatch(/readonly property real k: !leaving \? [^\n]* : PanelSwipe\.exitReveal\(pv\.value\)/);
    expect(bar).toMatch(/opacity: leaving \? k : k \* \(win\.panelTracking \? 1 : win\.fitIn\(width, height\)\.shown\)/);
    expect(bar).toMatch(/leaving \? Math\.min\(0\.95 \+ 0\.05 \* k, win\.exitScale\(width, height\)\)/);
    expect(bar).toMatch(/\(panelScope\.leaving \? 0 : -8\) \* \(1 - panelScope\.k\)/);
  });

  test('drag and glance-wheel state resets cleanly and is sequence-guarded across panel/hover/full changes', () => {
    expect(bar).toMatch(/function resetPanelDrag\(\)/);
    expect(bar).toMatch(/function resetGlanceWheel\(\)/);
    expect(bar).toMatch(/if \(had\) pull = 0/);
    expect(bar).toMatch(/onHoverFullChanged: \{ glanceSeq\+\+; if \(!hoverFull\) markExit\(\); resetGlanceWheel\(\); \}/);
    expect(bar).toMatch(/win\.glanceWheelSeq !== win\.glanceSeq/);
    expect(closing).toMatch(/resetPanelDrag\(\)/);
    expect(closing).toMatch(/resetGlanceWheel\(\)/);
  });
});

describe('the window resizes only once everything is home', () => {
  test('held while anything is wanted, a spring moves or the panel is loaded', () => {
    expect(holdsExpanded({ wanted: true, settled: true, loaded: false })).toBe(true);
    expect(holdsExpanded({ wanted: false, settled: false, loaded: false })).toBe(true);
    expect(holdsExpanded({ wanted: false, settled: true, loaded: true })).toBe(true);
    expect(holdsExpanded({ wanted: false, settled: true, loaded: false })).toBe(false);
    expect(COLLAPSE_HOLD_MS).toBe(120);
  });

  test('every spring that can reach past the resting strip counts, and the collapse waits out the hold before the surface shrinks', () => {
    for (const s of ['m', 'pv', 'bv', 'nv', 'dv', 'wv']) expect(bar).toMatch(new RegExp(`springsHome: [^\\n]*\\b${s}\\.settled`));
    expect(bar).toMatch(/springsHome: [^\n]*\n\s*&& Morph\.restWindowHolds\(sh\.settled, sh\.value, sh\.target, restH\)/);
    expect(bar).not.toMatch(/springsHome: [^\n]*\bsw\.settled/);
    expect(bar).toMatch(/loaded: panelLoader\.active/);
    expect(bar).toMatch(/onExpandHeldChanged: \{\s*if \(expandHeld\) \{ collapseHold\.stop\(\); islandExpanded = true; \}\s*else collapseHold\.restart\(\);/);
    expect(bar).toMatch(/interval: PanelSwipe\.COLLAPSE_HOLD_MS; onTriggered: if \(!win\.expandHeld\) win\.islandExpanded = false/);
    expect(bar).toMatch(/implicitWidth: Math\.max\(maxWinW, /);
  });
});

describe('rapid switches never cross-fade a panel over itself', () => {
  test('back to the panel still showing drops the pending swap', () => {
    const conn = bar.slice(bar.indexOf('function onPanelChanged()'), bar.indexOf('function swapNow()'));
    expect(conn).toMatch(/\} else \{\s*[^}]*panelGhost\.pending = "";\s*swapLater\.stop\(\);\s*win\.shownPanel = Island\.panel;/);
  });
});
