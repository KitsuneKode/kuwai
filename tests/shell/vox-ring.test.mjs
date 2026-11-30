import { describe, expect, test } from 'bun:test';
import { captionWanted, listen, logical, pillWish, place, quiet, under } from '../../shell/modules/voxtype/voxRing.mjs';
import { readFileSync } from 'node:fs';

const look = { border: 2, rounding: 18, gap: 3, stroke: 3 };
const dp = { id: 0, name: 'DP-3', x: 1920, y: 0, width: 2560, height: 1440, scale: 1, transform: 0, reserved: [0, 36, 0, 0],
  activeWorkspace: { id: 12, name: '12' }, specialWorkspace: { name: '' } };
const edp = { id: 1, name: 'eDP-1', x: 0, y: 360, width: 2560, height: 1440, scale: 4 / 3, transform: 0, reserved: [0, 36, 0, 0],
  activeWorkspace: { id: 1, name: '1' }, specialWorkspace: { name: '' } };
const win = (over) => ({ address: '0xa', mapped: true, hidden: false, monitor: 0, fullscreen: 0,
  workspace: { id: 12, name: '12' }, at: [1937, 48], size: [2526, 1380], ...over });

describe('where the dictation ring goes', () => {
  test('a tiled window with gaps: just outside it, concentric', () => {
    const b = place('0xa', [win()], [dp], look);
    expect(b).toMatchObject({ monitor: 'DP-3', inside: false, x: 9, y: 40, w: 2542, h: 1396, radius: 26 });
    expect(b.win).toEqual({ x: 17, y: 48, w: 2526, h: 1380 });
  });
  test('maximised (fullscreen 1): inside its edge, over its border, never gone', () => {
    const b = place('0xa', [win({ fullscreen: 1, at: [1920, 36], size: [2560, 1404] })], [dp], look);
    expect(b).toMatchObject({ inside: true, x: 0, y: 34, w: 2560, h: 1406, radius: 20 });
  });
  test('fullscreen (2 or 3): the whole screen, square, inside', () => {
    for (const fs of [2, 3]) {
      const b = place('0xa', [win({ fullscreen: fs, at: [1920, 0], size: [2560, 1440] })], [dp], look);
      expect(b).toMatchObject({ inside: true, x: 0, y: 0, w: 2560, h: 1440, radius: 0 });
    }
  });
  test('no room under the bar or at the screen edge: inside', () => {
    expect(place('0xa', [win({ at: [1921, 40] })], [dp], look).inside).toBe(true);
    expect(place('0xa', [win({ at: [1937, 48], size: [2540, 1380] })], [dp], look).inside).toBe(true);
  });
  test('a scaled screen is measured in logical pixels', () => {
    expect(logical(edp)).toEqual({ w: 1920, h: 1080 });
    expect(logical({ width: 2560, height: 1440, scale: 1, transform: 1 })).toEqual({ w: 1440, h: 2560 });
    const b = place('0xa', [win({ monitor: 1, workspace: { id: 1, name: '1' }, at: [12, 408], size: [1896, 1020] })], [edp], look);
    expect(b).toMatchObject({ monitor: 'eDP-1', inside: false, x: 4, y: 40, w: 1912, h: 1036 });
  });
  test('a window nobody sees has no ring: hidden scratchpad, another workspace, unmapped, unknown', () => {
    const scratch = win({ workspace: { name: 'special:special' } });
    expect(place('0xa', [scratch], [dp], look)).toBeNull();
    expect(place('0xa', [scratch], [{ ...dp, specialWorkspace: { name: 'special:special' } }], look)).not.toBeNull();
    expect(place('0xa', [win({ workspace: { id: 3, name: '3' } })], [dp], look)).toBeNull();
    expect(place('0xa', [win({ mapped: false })], [dp], look)).toBeNull();
    expect(place('0xb', [win()], [dp], look)).toBeNull();
    expect(place('0xa', null, null, look)).toBeNull();
  });
});

describe('the voice on the ring', () => {
  const run = (peak, ms) => {
    let s = quiet();
    for (let t = 0; t < ms; t += 45) s = listen(s, peak, 45);
    return s;
  };
  test('speech on a quiet chain (-50 dBFS over a -60 room) lights it, where sqrt(peak) gave 0.08', () => {
    let s = run(0.001, 900);
    for (let t = 0; t < 300; t += 45) s = listen(s, 0.00316, 45);
    expect(s.glow).toBeGreaterThan(0.45);
  });
  test('loud speech fills it; the room alone stays dim', () => {
    let s = run(0.001, 900);
    expect(s.glow).toBeLessThan(0.15);
    for (let t = 0; t < 300; t += 45) s = listen(s, 0.05, 45);
    expect(s.glow).toBeGreaterThan(0.85);
  });
  test('digital silence (RNNoise zeros) is dark and never moves the floor', () => {
    const s = run(0, 2000);
    expect(s.glow).toBe(0);
    expect(s.noise).toBe(quiet().noise);
  });
  test('it falls back slower than it rises', () => {
    let s = run(0.001, 900);
    s = listen(s, 0.05, 45);
    const up = s.glow;
    s = listen(s, 0.001, 45);
    expect(up).toBeGreaterThan(0.5);
    expect(s.glow).toBeGreaterThan(up * 0.7);
  });
});

describe('what the pill is told', () => {
  test('the style, the text size and the target window in its monitor\'s pixels', () => {
    const b = place('0xa', [win()], [dp], look);
    expect(pillWish('ticker', 1.2, b, 3)).toEqual({ style: 'ticker', textScale: 1.2,
      target: { address: '0xa', monitor: 'DP-3', x: 17, y: 48, w: 2526, h: 1380, seam: 1434.5 }, glide: null, still: false });
  });
  test('fullscreen: the target is the whole screen', () => {
    const b = place('0xa', [win({ fullscreen: 2, at: [1920, 0], size: [2560, 1440] })], [dp], look);
    expect(pillWish('ticker', 1, b, 3).target).toMatchObject({ x: 0, y: 0, w: 2560, h: 1440, seam: null });
  });
  test('the ring\'s spring and reduced motion go with it, so the pill glides as the ring does', () => {
    const w = pillWish('ticker', 1, null, 3, { tier: { stiffness: 1069, damping: 57.5, exitMs: 160 }, still: true });
    expect(w.glide).toEqual({ stiffness: 1069, damping: 57.5 });
    expect(w.still).toBe(true);
  });
  test('an unknown style is the island, the default; the scale stays within 1 to 2, no box is no target', () => {
    expect(pillWish('fancy', 7, null)).toEqual({ style: 'island', textScale: 2, target: null, glide: null, still: false });
    expect(pillWish(undefined, 1, null).style).toBe('island');
    expect(pillWish('ticker', 1, null).style).toBe('ticker');
    expect(pillWish('field', 1, null).style).toBe('field');
    expect(pillWish('status', 0, null).textScale).toBe(1);
  });
  test('the caption shows words only where nothing else does', () => {
    expect(captionWanted('field', false)).toBe(true);
    expect(captionWanted('status', false)).toBe(true);
    expect(captionWanted('status', true)).toBe(false);
    expect(captionWanted('words', false)).toBe(false);
    expect(captionWanted('ticker', false)).toBe(false);
    expect(captionWanted('island', false)).toBe(false);
    expect(captionWanted('island', true)).toBe(false);
  });
});

describe('one palette for the island, the ring and the pill', () => {
  const theme = readFileSync(new URL('../../shell/config/Theme.qml', import.meta.url), 'utf8');
  const tokens = JSON.parse(theme.match(/readonly property var dictation: \((\{.*\})\)/)[1].replace(/(\w+):/g, '"$1":'));
  test('Theme names the five colours and the bars once', () => {
    expect(Object.keys(tokens).sort()).toEqual(['bad', 'bar', 'barGap', 'done', 'listening', 'warn', 'writing']);
    expect(tokens.listening).toBe('#ff7a98');
  });
  test('the pill is told the same colours, and only well-formed ones', () => {
    const w = pillWish('ticker', 1, null, 3, null, tokens);
    expect(w.palette).toEqual({ listening: '#ff7a98', writing: '#a9a4ff', done: '#86e0b4', warn: '#f2cc4d', bad: '#f2594d' });
    expect(pillWish('ticker', 1, null, 3, null, { ...tokens, bad: 'red' }).palette).toBeUndefined();
    expect(pillWish('ticker', 1, null, 3).palette).toBeUndefined();
    expect(pillWish('ticker', 1, null, 3, null, null, { hide: true, contrast: true })).toMatchObject({ hide: true, contrast: true });
    expect(pillWish('ticker', 1, null, 3, null, null, { hide: false }).hide).toBeUndefined();
  });
  test('the ring and the island draw from it, not from the system red or the accent', () => {
    const read = p => readFileSync(new URL('../../shell/' + p, import.meta.url), 'utf8');
    const ring = read('modules/voxtype/VoxTarget.qml');
    expect(ring).toContain('property color listenColor: Theme.dictation.listening');
    expect(ring).toContain('property color writeColor: Theme.dictation.writing');
    expect(ring).toContain('Theme.dictation, { hide: Notifs.sharing');
    const mark = read('modules/island/DictationMark.qml');
    expect(mark).not.toMatch(/Theme\.(red|orange|green|accent)\b/);
    expect(read('services/DictationLive.qml')).not.toMatch(/Theme\.(red|orange|green|accent)\b/);
  });
  test('text in these colours reads at 4.5:1 or more on the island', () => {
    const lum = hex => { const c = [1, 3, 5].map(i => parseInt(hex.slice(i, i + 2), 16) / 255).map(v => v <= 0.03928 ? v / 12.92 : ((v + 0.055) / 1.055) ** 2.4); return 0.2126 * c[0] + 0.7152 * c[1] + 0.0722 * c[2]; };
    const ground = lum('#0f0f0f');
    for (const k of ['listening', 'writing', 'done', 'warn', 'bad']) expect((lum(tokens[k]) + 0.05) / (ground + 0.05)).toBeGreaterThanOrEqual(4.5);
  });
});

describe('the pill sits under the island, on the take\'s screen', () => {
  test('each screen\'s island edge, a gap below it: the notch, the floating island, one grown for a peek', () => {
    expect(under({ 'eDP-1': 34, 'DP-3': 40 }, 8)).toEqual({ 'eDP-1': 42, 'DP-3': 48 });
    expect(under({ 'DP-3': 196.4 }, 8)).toEqual({ 'DP-3': 204 });
    expect(under({ 'DP-3': 0 }, 8)).toEqual({ 'DP-3': 8 });
    expect(under({ '': 34, 'DP-3': -1, 'eDP-1': NaN }, 8)).toEqual({});
    expect(under(null, 8)).toEqual({});
  });
  test('the wish carries it; with no island anywhere the pill keeps its own place', () => {
    expect(pillWish('ticker', 1, null, 3, null, null, null, { under: { 'DP-3': 48 } }).under).toEqual({ 'DP-3': 48 });
    expect('under' in pillWish('ticker', 1, null, 3, null, null, null, { under: {} })).toBe(false);
    expect('under' in pillWish('ticker', 1, null, 3)).toBe(false);
  });
  test('the take\'s window not focused any more, while a take is on: away', () => {
    const there = place('0xa', [win({ focusHistoryID: 0 })], [dp], look);
    const gone = place('0xa', [win({ focusHistoryID: 2 })], [dp], look);
    expect(there.focused).toBe(true);
    expect(gone.focused).toBe(false);
    expect(pillWish('ticker', 1, gone, 3, null, null, null, { away: true }).away).toBe(true);
    expect('away' in pillWish('ticker', 1, there, 3, null, null, null, { away: true })).toBe(false);
    expect('away' in pillWish('ticker', 1, gone, 3, null, null, null, { away: false })).toBe(false);
  });
});

describe('the island says where it ends', () => {
  const bar = readFileSync(new URL('../../shell/modules/island/IslandBar.qml', import.meta.url), 'utf8');
  const target = readFileSync(new URL('../../shell/modules/voxtype/VoxTarget.qml', import.meta.url), 'utf8');
  test('its target height (grown, peeking, a panel) while it shows, published per screen', () => {
    expect(bar).toContain('readonly property real reach: (showBar ? outNow : panelHere || grown || bannerHere || peekHere || deviceHere) ? Math.round(top + targetH) : 0');
    expect(bar).toContain('onReachChanged: Island.setReach(screenName, reach)');
  });
  test('VoxTarget hands it to the pill, and looks again when focus moves mid-take', () => {
    expect(target).toContain('{ under: VoxRing.under(Island.reaches, Theme.s2), away: on }');
    expect(target).toMatch(/monitorremoved\|activewindowv2\)\//);
  });
});
