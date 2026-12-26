import { test, expect } from 'bun:test';
import { readFileSync } from 'node:fs';
import { fromEdge, wheelUpDelta, isTouchpadWheel } from '../../shell/modules/island/panelSwipe.mjs';
import { shown, travelOf, lands, resist } from '../../shell/config/pull.mjs';
import { surface } from "../helpers/surfaces.mjs";

const bar = surface("shell/modules/island/IslandBar.qml");
const part = name => readFileSync(new URL(`../../shell/components/${name}.qml`, import.meta.url), 'utf8');
const theme = readFileSync(new URL('../../shell/config/Theme.qml', import.meta.url), 'utf8');
const num = name => Number(theme.match(new RegExp(`readonly property (?:int|real) ${name}: ([\\d.]+)`))[1]);
const THRESHOLD = num('swipeThreshold'), FLICK = num('swipeFlick');

test('while the pointer is down the surface is the pointer: 20 px up is 20 px of island gone', () => {
  expect(shown(20, 520, 0)).toBe(20);
  expect(shown(137, 520, 0)).toBe(137);
  expect(shown(520, 520, 0)).toBe(520);
});

test('past either end it gives, damped, and never runs away', () => {
  for (const far of [20, 400, 4000]) {
    expect(shown(-far, 520, 0)).toBeLessThan(0);
    expect(shown(-far, 520, 0)).toBeGreaterThan(-20);
    expect(shown(520 + far, 520, 0)).toBeGreaterThan(520);
    expect(shown(520 + far, 520, 0)).toBeLessThan(540);
  }
  expect(resist(30)).toBe(-resist(-30));
});

test('caught past an end, the hand takes it from where it is drawn', () => {
  for (const travel of [-60, -12, 0, 80, 520, 545])
    expect(shown(travelOf(shown(travel, 520, 0), 520, 0), 520, 0)).toBeCloseTo(shown(travel, 520, 0), 6);
});

test('let go short and stopped it comes home; past the line or flicked it goes', () => {
  const go = (travel, v) => lands(travel, v, THRESHOLD, Infinity, FLICK);
  expect(go(THRESHOLD - 1, 0)).toBe(0);
  expect(go(THRESHOLD, 0)).toBe(1);
  expect(go(4, FLICK + 0.01)).toBe(1);
  expect(go(-400, -3)).toBe(0);
  expect(lands(-THRESHOLD, 0, THRESHOLD, THRESHOLD, FLICK)).toBe(-1);
});

test('a flick back always keeps it, from either side and however far past the line', () => {
  expect(lands(THRESHOLD + 400, -FLICK, THRESHOLD, THRESHOLD, FLICK)).toBe(0);
  expect(lands(-THRESHOLD - 400, FLICK, THRESHOLD, THRESHOLD, FLICK)).toBe(0);
});

test('the panel swipe starts only from its edges, so lists inside still scroll', () => {
  expect(fromEdge(10, 500, 30, 36)).toBe(true);
  expect(fromEdge(480, 500, 30, 36)).toBe(true);
  expect(fromEdge(250, 500, 30, 36)).toBe(false);
});

test('the panel, the menu, the cards and the hover views are one pull, and it hands its speed to the shape', () => {
  const pull = readFileSync(new URL('../../shell/modules/island/IslandPull.qml', import.meta.url), 'utf8');
  expect(pull.match(/\bPull \{/g)).toHaveLength(1);
  expect(pull).toMatch(/drag\.carried -= win\.sh\.velocity;/);
  expect(pull).toMatch(/win\.sh\.velocity = Theme\.reduceMotion \? 0 : -speed \* 1000/);
  expect(bar).not.toMatch(/\bDragHandler \{/);
  expect(part('Pull')).toMatch(/Shortcut \{ sequence: "Escape"; enabled: p\.held;/);
});

test('the full-width edges sit behind the controls, and the grabber is the shared handle', () => {
  const edges = bar.match(/PullHandler \{ pull: win\.drag; enabled: win\.panelHere \}/g) || [];
  expect(edges).toHaveLength(2);
  expect(bar).toMatch(/PullGrip \{\n\s+id: panelGrabber/);
  expect(bar).toMatch(/y: body\.height - height/);
  expect(part('PullHandler')).toMatch(/PointerDevice\.TouchPad/);
  for (const name of ['Pull', 'PullHandler', 'PullGrip']) expect(part(name)).not.toMatch(/\b(TapHandler|Tip|WheelHandler) \{/);
});

test('a passive mask keeps the hit bounds stable while the shape shrinks under the hand', () => {
  expect(bar).toMatch(/id: pullMask\n\s+visible: win\.drag\.moved && win\.drag\.axis === "y"/);
  expect(bar).toMatch(/Region \{ item: surface\.pullMask\.visible \? surface\.pullMask : null \}/);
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
