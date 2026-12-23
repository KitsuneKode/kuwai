import { test, expect } from 'bun:test';
import { readFileSync } from 'node:fs';
import { pullFor, closes, fromEdge, wheelUpDelta, isTouchpadWheel } from '../../shell/modules/island/panelSwipe.mjs';
import { surface } from "../helpers/surfaces.mjs";

const bar = surface("shell/modules/island/IslandBar.qml");
const edge = readFileSync(new URL('../../shell/modules/island/PanelEdgeSwipe.qml', import.meta.url), 'utf8');
const theme = readFileSync(new URL('../../shell/config/Theme.qml', import.meta.url), 'utf8');
const num = name => Number(theme.match(new RegExp(`readonly property (?:int|real) ${name}: ([\\d.]+)`))[1]);
const THRESHOLD = num('swipeThreshold'), FLICK = num('swipeFlick');

test('while the pointer is down the panel is the pointer: 20 px up is 20 px of island gone', () => {
  expect(pullFor(20, 520)).toBe(20);
  expect(pullFor(137, 520)).toBe(137);
  expect(pullFor(900, 520)).toBe(520);
});

test('pulled the wrong way it gives, damped, and never runs away', () => {
  expect(pullFor(-20, 520)).toBeLessThan(0);
  expect(pullFor(-20, 520)).toBeGreaterThan(-20);
  expect(pullFor(-400, 520)).toBeGreaterThan(-30);
});

test('let go short and stopped it comes home; past the line or flicked up it closes', () => {
  expect(closes(THRESHOLD - 1, 0, THRESHOLD, FLICK)).toBe(false);
  expect(closes(THRESHOLD, 0, THRESHOLD, FLICK)).toBe(true);
  expect(closes(4, -FLICK - 0.01, THRESHOLD, FLICK)).toBe(true);
});

test('a flick back down keeps it open, even past the line (the cards do the same)', () => {
  expect(closes(THRESHOLD + 40, FLICK + 0.01, THRESHOLD, FLICK)).toBe(false);
});

test('the panel swipe starts only from its edges, so lists inside still scroll', () => {
  expect(fromEdge(10, 500, 30, 36)).toBe(true);
  expect(fromEdge(480, 500, 30, 36)).toBe(true);
  expect(fromEdge(250, 500, 30, 36)).toBe(false);
});

test('the island wires the swipe 1:1, hands its speed to the shape, and the card release rule is the same', () => {
  expect(edge).toMatch(/edge\.bar\.panelPull\(-dy\)/);
  expect(edge).toMatch(/edge\.bar\.panelLet\(fling\.vy\(\)\)/);
  expect(bar).toMatch(/sh\.velocity = Math\.min\(0, vy \* 1000\)/);
  expect(bar).toMatch(/!win\.panelTracking && !surface\.cardWheelLet\.running; NumberAnimation/);
  expect(bar).toMatch(/v < Theme\.swipeFlick && \(win\.pull >= Theme\.swipeThreshold \|\| v < -Theme\.swipeFlick\)/);
  expect(bar).not.toMatch(/translation\.y < -60/);
});

test('full-width edge swipes sit behind controls (click-safe) while a dedicated body-pinned grabber slides the panel up like a drawer', () => {
  const edges = bar.match(/PanelEdgeSwipe \{[^}]*\}/g) || [];
  expect(edges.length).toBe(2);
  for (const e of edges) { expect(e).toMatch(/z: -1/); expect(e).toMatch(/enabled: win\.panelHere/); }
  expect(bar).toMatch(/id: panelGrabber/);
  expect(bar).toMatch(/y: body\.height - height/);
  expect(bar).toMatch(/id: panelGrabArea[\s\S]*preventStealing: true/);
  expect(bar).toMatch(/\(!panelScope\.leaving && win\.pull > 0 \? win\.pull : 0\)/);
  expect(edge).not.toMatch(/MouseArea/);
  expect(edge).toMatch(/DragHandler \{/);
  expect(edge).toMatch(/PointerDevice\.TouchPad/);
  expect(edge).not.toMatch(/Tip \{/);
  expect(edge).not.toMatch(/WheelHandler/);
});

test('the grabber has a 32 x 3 drag-only handle (no click-close, no xdg_popup Tip, no panel scroll hijack) and a passive mask keeps hit bounds stable while shrinking', () => {
  expect(edge).toMatch(/property bool grabber: false/);
  expect(edge).toMatch(/width: 32; height: 3; radius: height \/ 2/);
  expect(edge).toMatch(/dragThreshold: 4/);
  expect(edge).toMatch(/fling\.add\(0, 0\)/);
  expect(edge).not.toMatch(/TapHandler/);
  expect(bar).toMatch(/id: panelWheelMask/);
  expect(bar).not.toMatch(/id: panelWheelHandler/);
  expect(bar).toMatch(/Region \{ item: \(win\.panelHere && win\.panelTracking\) \|\| \(win\.grown && win\.glanceDragging\) \? surface\.panelWheelMask : null \}/);
});

test('open panels do not hijack scroll events to close, leaving scrolling strictly to panel content', () => {
  expect(bar).not.toMatch(/function wheelSwipe\(/);
  expect(bar).not.toMatch(/onWheel:[\s\S]*wheelSwipe/);
});

test('a click on the notch closes the open panel, and the notch takes input while it shows', () => {
  const band = bar.slice(bar.indexOf('id: notchBand'), bar.indexOf('id: notchMenuBand'));
  expect(band).toMatch(/visible: win\.panelHere/);
  expect(band).toMatch(/onClicked: Island\.close\(\)/);
  expect(band).toMatch(/Accessible\.role: Accessible\.Button/);
  expect(bar).toMatch(/Region \{ item: surface\.notchBand\.visible \? surface\.notchBand : null \}/);
});

test('the close bands over the notch are the island frame\'s own children, so resting on them never takes the hover from the open panel', () => {
  const lineOf = id => bar.match(new RegExp(`\\n( *)id: ${id}\\n`));
  const frame = lineOf('frame');
  const hover = lineOf('frameHover');
  expect(hover.index).toBeGreaterThan(frame.index);
  for (const id of ['notchBand', 'notchMenuBand']) {
    const band = lineOf(id);
    expect(band.index).toBeGreaterThan(hover.index);
    expect(band[1]).toBe(hover[1]);
  }
});

test('wheelUpDelta respects Wayland natural scrolling and phased touchpad frames without double inversion', () => {
  expect(wheelUpDelta(-18, 0, false, true)).toBe(18);
  expect(wheelUpDelta(18, 0, false, true)).toBe(-18);
  expect(wheelUpDelta(18, 0, false, false)).toBe(18);
  expect(wheelUpDelta(-18, 0, true, false)).toBe(18);
  expect(wheelUpDelta(-18, 0, true, true)).toBe(18);
  expect(wheelUpDelta(0, -120, false, true, false)).toBe(40);
  expect(wheelUpDelta(0, -120, false, true, true)).toBe(0);
  expect(wheelUpDelta(10, 120, false, false, false, false)).toBe(40);
  expect(isTouchpadWheel(1, 10, 0, 0, 120, 0)).toBe(false);
  expect(isTouchpadWheel(1, -12, 0, 2, -120, 0)).toBe(true);
  expect(isTouchpadWheel(0, 0, 0, 0, 0, 0)).toBe(false);
  expect(isTouchpadWheel(4, 0, 0, 0, 0, 0)).toBe(true);
  expect(isTouchpadWheel(4, -15, 0, 0, -120, 0)).toBe(false);
  expect(isTouchpadWheel(4, -15, 0, 2, -120, 0)).toBe(true);
  expect(isTouchpadWheel(1, -12, 0, 0, 0, 0)).toBe(true);
  expect(bar).toMatch(/PanelSwipe\.wheelUpDelta\(/);
  const caps = readFileSync(new URL('../../shell/modules/island/Capsules.qml', import.meta.url), 'utf8');
  expect(caps).toMatch(/^Item \{\n\s+id: caps/m);
  expect(caps).toMatch(/id: pillRow/);
  expect(caps).toMatch(/PanelSwipe\.isTouchpadWheel\(/);
});

test('clipboard panel uses accent theming, concentric r3/r2 cards, keeps the leading header unclipped, and supports drag-up close', () => {
  const clip = surface('shell/modules/clipboard/ClipboardPanel.qml');
  const card = readFileSync(new URL('../../shell/modules/clipboard/ClipCard.qml', import.meta.url), 'utf8');
  const dp = readFileSync(new URL('../../shell/modules/clipboard/DatePicker.qml', import.meta.url), 'utf8');
  const ql = readFileSync(new URL('../../shell/modules/clipboard/QuickLook.qml', import.meta.url), 'utf8');
  for (const src of [clip, card, dp, ql]) expect(src).not.toMatch(/Theme\.blue\b/);
  expect(card).toMatch(/radius: Theme\.r3/);
  expect(card).toMatch(/radius: Theme\.r2/);
  expect(clip).toMatch(/const lead = panel\.rows\.slice\(0, i\)\.every\(r => r\.header\)/);
  expect(clip).toMatch(/ClipState\.shelfX\(/);
  expect(clip).toMatch(/leftMargin: 16/);
  expect(clip).toMatch(/id: clipGrabber/);
  expect(clip).toMatch(/LiquidRim \{/);
});
