import { describe, expect, test } from 'bun:test';
import { ATTACK_MS, BATTERY_TICK_MS, COMMAND_MOTION, DRIFT_PER_S, EDGE_REACH, EDGE_SPILL_MIN, EDGE_STYLES, EDGE_VEIL, RELEASE_MS, RING_TONE, TARGET_STYLES, VARIANTS, breathe, dictationPalette, drift, edgeFrame, edgeLook, travel, ribbonPlace, targetKind, variantMix, captionWanted, fieldBox, fieldWait, pillSeat, seatKey, COMPOSERS, FIELD_WAIT_MS, TERMINAL, listen, logical, notchRect, others, pillRect, pillWish, place, quiet, ringKind, ringLook, shift, skin, tagSpot, under } from '../../shell/services/voxRing.mjs';
import { tone, words, LIVE } from '../../shell/services/dictationLive.mjs';
import { readFileSync } from 'node:fs';
import { surface } from "../helpers/surfaces.mjs";
import { dark } from '../helpers/theme.mjs';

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
      target: { address: '0xa', monitor: 'DP-3', x: 17, y: 48, w: 2526, h: 1380, seam: 1434.5, top: 41.5 }, glide: null, still: false });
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
  const roles = dark();
  const named = k => '#' + ['r', 'g', 'b'].map(c => Math.round(roles[k][c] * 255).toString(16).padStart(2, '0')).join('');
  const tokens = { ...dictationPalette(named('blue'), { done: named('green'), warn: named('yellow'), bad: named('red') }), bar: 3, barGap: 2 };
  test('Theme derives the colours from its accent and names the bars once', () => {
    expect(roles.dictation).toEqual(tokens);
    expect(roles.dictationGlow).toEqual(tokens);
    expect(theme).not.toMatch(/#ff7a98|#a9a4ff/i);
    expect(Object.keys(tokens).sort()).toEqual(['bad', 'bar', 'barGap', 'done', 'listening', 'private', 'warn', 'writing']);
    expect(tokens.done).toBe(named('green'));
    expect(tokens.warn).toBe(named('yellow'));
    expect(tokens.bad).toBe(named('red'));
  });
  test('the pill is told the same colours, and only well-formed ones', () => {
    const w = pillWish('ticker', 1, null, 3, null, tokens);
    expect(w.palette).toEqual({ listening: tokens.listening, writing: tokens.writing, done: tokens.done, warn: tokens.warn, bad: tokens.bad });
    expect(pillWish('ticker', 1, null, 3, null, { ...tokens, bad: 'red' }).palette).toBeUndefined();
    expect(pillWish('ticker', 1, null, 3).palette).toBeUndefined();
    expect(pillWish('ticker', 1, null, 3, null, null, { hide: true, contrast: true })).toMatchObject({ hide: true, contrast: true });
    expect(pillWish('ticker', 1, null, 3, null, null, { hide: false }).hide).toBeUndefined();
  });
  test('the ring and the island draw from it, not from the system red or the accent', () => {
    const read = p => readFileSync(new URL('../../shell/' + p, import.meta.url), 'utf8');
    const ring = read('modules/voxtype/VoxTarget.qml');
    expect(ring).toContain('Theme.dictationGlow[VoxRing.RING_TONE[shownKind]]');
    expect(ring).not.toMatch(/Theme\.(red|orange|green|accent)\b/);
    expect(ring).toContain('Theme.dictationGlow, { hide: Notifs.sharing');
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

describe('the ring says where the words go, in the take\'s colour', () => {
  const kind = (phase, priv) => ringKind(phase, tone(phase), !!priv);
  test('dictation and a command are different kinds, a warning while the mic is too quiet', () => {
    expect(kind('listening')).toBe('listening');
    expect(kind('writing')).toBe('writing');
    expect(kind('do-listening')).toBe('command');
    expect(kind('do-working')).toBe('command');
    for (const p of ['quiet', 'muted', 'silent-mic']) expect(kind(p)).toBe('warn');
  });
  test('dictation is the accent while it listens and writes, a command its companion, a private field the neutral', () => {
    expect(RING_TONE.listening).toBe('listening');
    expect(RING_TONE.writing).toBe('listening');
    expect(RING_TONE.command).toBe('writing');
    expect(RING_TONE.private).toBe('private');
  });
  test('typed, sent or done flashes green; every other ending lets it go', () => {
    for (const p of ['delivered', 'sent', 'did']) expect(kind(p)).toBe('done');
    for (const p of ['cancelled', 'failed', 'clipboard', 'nothing', 'send-moved', 'do-ask', 'recovered', '']) expect(kind(p)).toBe('');
  });
  test('a private field is a dim neutral ring for the whole take, and no green flash', () => {
    for (const p of ['listening', 'quiet', 'writing', 'do-listening']) expect(kind(p, true)).toBe('private');
    expect(kind('delivered', true)).toBe('');
  });
});

describe('how strong the ring is', () => {
  test('dark: a 2 px stroke and a glow of at most 0.45 while the mic hears you', () => {
    expect(ringLook('listening', { hearing: true })).toMatchObject({ stroke: 2, alpha: 0.9, glowMax: 0.45, breathes: true, pulse: 0, sweep: false });
    expect(ringLook('writing', { hearing: false }).glowMax).toBe(0);
    expect(ringLook('writing', {}).alpha).toBeLessThan(ringLook('listening', {}).alpha);
    expect(ringLook('done', { hearing: true }).breathes).toBe(false);
  });
  test('light: a fuller 3 px stroke, a softer glow', () => {
    const l = ringLook('listening', { light: true, hearing: true });
    expect(l.stroke).toBe(3);
    expect(l.alpha).toBe(1);
    expect(l.glowMax).toBeLessThan(0.45);
  });
  test('high contrast: solid 3 px, no glow; reduced motion: a still ring; private: no glow', () => {
    expect(ringLook('listening', { contrast: true, hearing: true })).toMatchObject({ stroke: 3, alpha: 1, glowMax: 0, breathes: false, pulse: 0 });
    expect(ringLook('listening', { still: true, hearing: true })).toMatchObject({ glowMax: 0, breathes: false });
    expect(ringLook('private', { hearing: true })).toMatchObject({ glowMax: 0, breathes: false });
  });
});

describe('the glow breathes with the voice', () => {
  const settle = (peak, ms, s0) => { let s = s0 || quiet(); for (let t = 0; t < ms; t += 40) s = breathe(s, peak, 40); return s; };
  test('it rises within a tick or two of speech and falls back over about 180 ms', () => {
    const room = settle(0.001, 1200);
    expect(room.glow).toBeLessThan(0.15);
    const up = breathe(breathe(room, 0.05, 40), 0.05, 40);
    expect(up.glow).toBeGreaterThan(0.85);
    let down = up;
    for (let t = 0; t < RELEASE_MS; t += 40) down = breathe(down, 0.001, 40);
    expect(down.glow).toBeLessThan(up.glow * 0.5);
    expect(down.glow).toBeGreaterThan(0.1);
    expect(ATTACK_MS).toBeLessThan(RELEASE_MS);
  });
  test('silence settles to exactly zero, so nothing redraws', () => {
    expect(settle(0, 2000, { ...quiet(), glow: 1 }).glow).toBe(0);
  });
  test('the waveform history moves one step per push, newest first', () => {
    const h = shift([0.1, 0.2, 0.3, 0.4], [0.5, 0.6, 0.7, 0.8], 0.9);
    expect(h).toEqual({ h0: [0.9, 0.1, 0.2, 0.3], h1: [0.4, 0.5, 0.6, 0.7] });
  });
});

describe('the ring is wired as it is drawn', () => {
  const ring = readFileSync(new URL('../../shell/modules/voxtype/VoxTarget.qml', import.meta.url), 'utf8');
  test('the level comes from the pill\'s own bridge when this shell hosts it, peaks between ticks kept', () => {
    expect(ring).toContain('host && host.audio && host.audio.running ? host.audio : null');
    expect(ring).toMatch(/function onFrameReceived\(p\) \{ root\.held = Math\.max\(root\.held, p\); \}/);
    expect(readFileSync(new URL('../../shell/shell.qml', import.meta.url), 'utf8')).toContain('VoxTarget { host: voxHost; kuu: companion.dock }');
  });
  test('nothing loops: no infinite animation, sampling only while the mic is heard', () => {
    expect(ring).not.toContain('Animation.Infinite');
    expect(ring).toMatch(/running: root\.hearing\n/);
  });
  test('it enters at 0.99 to 1 and fades, a colour change crossfades', () => {
    expect(ring).toContain('scale: shown || root.still ? 1 : 0.99');
    expect(ring).toMatch(/Behavior on tint \{ ColorAnimation \{ duration: Theme\.durBase/);
  });
  test('a private take and a shared screen never show the words', () => {
    expect(ring).toContain('!Notifs.sharing && !DictationLive.privateTake');
  });
});

describe('on the charger and on battery', () => {
  test('battery: no glow, the stroke brightens with the voice, sampled less often', () => {
    const b = ringLook('listening', { hearing: true, battery: true });
    expect(b).toMatchObject({ glowMax: 0, breathes: true, pulse: 1, tickMs: BATTERY_TICK_MS });
    expect(ringLook('listening', { hearing: true }).tickMs).toBeLessThan(BATTERY_TICK_MS);
  });
  test('battery and silence or reduced motion: nothing moves', () => {
    expect(ringLook('listening', { hearing: false, battery: true }).pulse).toBe(0);
    expect(ringLook('listening', { hearing: true, battery: true, still: true })).toMatchObject({ pulse: 0, breathes: false });
  });
});

describe('a command looks and moves unlike dictation', () => {
  test('a slower breath and one sweep as it starts; none with reduced motion', () => {
    const c = ringLook('command', { hearing: true });
    expect(c).toMatchObject({ breathes: true, sweep: true, attackMs: COMMAND_MOTION.attackMs, releaseMs: COMMAND_MOTION.releaseMs });
    expect(c.releaseMs).toBeGreaterThan(ringLook('listening', { hearing: true }).releaseMs * 2);
    expect(ringLook('listening', { hearing: true }).sweep).toBe(false);
    expect(ringLook('command', { hearing: true, still: true }).sweep).toBe(false);
  });
  test('the slow release holds the glow longer', () => {
    let fast = { ...quiet(), glow: 1 }, slow = { ...quiet(), glow: 1 };
    for (let t = 0; t < 200; t += 40) { fast = breathe(fast, 0, 40); slow = breathe(slow, 0, 40, COMMAND_MOTION.attackMs, COMMAND_MOTION.releaseMs); }
    expect(slow.glow).toBeGreaterThan(fast.glow * 2);
  });
});

describe('the app tag on the ring', () => {
  const scr = { ...dp, x: 0 };
  const tiled = place('0xa', [win({ at: [17, 48] })], [scr], look);
  const size = { w: 140, h: 22 };
  test('above the top edge at the right, its foot on the ring line, never over the window', () => {
    const t = tagSpot(tiled, 3, size, [], 8);
    expect(t).toMatchObject({ edge: 'top', x: tiled.x + tiled.w - tiled.radius - 140, w: 140, h: 22 });
    expect(t.y + t.h).toBeLessThanOrEqual(tiled.win.y);
    expect(t.x + t.w).toBeLessThanOrEqual(tiled.x + tiled.w);
  });
  test('the notch and the pill keep it out; it moves to the bottom right, then the left', () => {
    const right = tagSpot(tiled, 3, size, [], 8);
    const short = place('0xa', [win({ at: [17, 48], size: [2526, 1000] })], [scr], look);
    const low = tagSpot(short, 3, size, [{ ...right, x: right.x - 4 }], 8);
    expect(low).toMatchObject({ edge: 'bottom', x: right.x });
    const max = place('0xa', [win({ fullscreen: 1, at: [0, 36], size: [2560, 1404] })], [scr], look);
    const maxRight = tagSpot(max, 3, size, [], 8);
    const t = tagSpot(max, 3, size, [{ ...maxRight, x: maxRight.x - 4 }], 8);
    expect(t.edge).toBe('top');
    expect(t.x).toBeLessThan(max.x + max.w / 2);
    const t2 = tagSpot(short, 3, size, [{ x: 0, y: 0, w: 2560, h: short.y + 10 }], 8);
    expect(t2.edge).toBe('bottom');
    expect(t2.y).toBeGreaterThanOrEqual(short.win.y + short.win.h);
    expect(tagSpot(tiled, 3, size, [{ x: 0, y: 0, w: 2560, h: tiled.y + 10 }], 8)).toBeNull();
  });
  test('a window above it in the way: not over that window either', () => {
    const lower = place('0xa', [win({ at: [17, 760], size: [2526, 660] })], [scr], look);
    const upper = { x: 17, y: 48, w: 2526, h: 700 };
    const t = tagSpot(lower, 3, size, [upper], 8);
    expect(t === null || t.edge === 'bottom').toBe(true);
  });
  test('fullscreen has no room outside: no tag; a window too narrow: no tag', () => {
    const full = place('0xa', [win({ fullscreen: 2, at: [0, 0], size: [2560, 1440] })], [scr], look);
    expect(tagSpot(full, 3, size, [], 8)).toBeNull();
    const narrow = place('0xa', [win({ at: [600, 300], size: [120, 300] })], [scr], look);
    expect(tagSpot(narrow, 3, size, [], 8)).toBeNull();
  });
  test('maximised: above the window in the bar\'s band when it fits', () => {
    const max = place('0xa', [win({ fullscreen: 1, at: [0, 36], size: [2560, 1404] })], [scr], look);
    const t = tagSpot(max, 3, size, [], 8);
    expect(t.edge).toBe('top');
    expect(t.y).toBeGreaterThanOrEqual(0);
    expect(t.y + t.h).toBeLessThanOrEqual(max.win.y);
  });
  test('other windows on the shown workspace are obstacles, in the monitor\'s pixels', () => {
    const o = others('0xa', [win(), win({ address: '0xb', at: [1937, 900], size: [100, 100] }), win({ address: '0xc', workspace: { id: 3, name: '3' } })], [dp], 'DP-3');
    expect(o).toEqual([{ x: 17, y: 900, w: 100, h: 100 }]);
  });
});

describe('the notch and the pill, from their own files', () => {
  const screen = { w: 2560, h: 1440 };
  test('the notch is centred on its screen from island.json', () => {
    expect(notchRect({ screens: { 'DP-3': { w: 149, h: 34, top: 0, notch: true } } }, 'DP-3', screen)).toEqual({ x: 1206, y: 0, w: 149, h: 34 });
    expect(notchRect({ screens: {} }, 'DP-3', screen)).toBeNull();
  });
  test('the pill where it says it sits; until it says, a guess under the notch that is never cut out of the ring', () => {
    const notch = { x: 1206, y: 0, w: 149, h: 34 };
    expect(pillRect({ monitor: 'DP-3', x: 1000, y: 40, w: 560, h: 64 }, 'DP-3', notch, screen)).toEqual({ x: 1000, y: 40, w: 560, h: 64, seated: true });
    const guess = pillRect(null, 'DP-3', notch, screen);
    expect(guess.seated).toBe(false);
    expect(guess.y).toBe(34);
    expect(pillRect({ monitor: 'eDP-1', x: 0, y: 0, w: 10, h: 10 }, 'DP-3', notch, screen).seated).toBe(false);
  });
  test('the pill is told the ring\'s top line and where the tag is', () => {
    const b = place('0xa', [win()], [dp], look);
    const w = pillWish('ticker', 1, b, 3, null, null, { tag: { monitor: 'DP-3', x: 35, y: 20, w: 140, h: 22, edge: 'top' } });
    expect(w.target.top).toBe(41.5);
    expect(w.tag).toEqual({ monitor: 'DP-3', x: 35, y: 20, w: 140, h: 22 });
    expect(pillWish('ticker', 1, b, 3).tag).toBeUndefined();
  });
});

describe('the tag is wired as it is drawn', () => {
  const ring = readFileSync(new URL('../../shell/modules/voxtype/VoxTarget.qml', import.meta.url), 'utf8');
  test('hidden for a private field and a shared screen; the app name is plain text in a Label', () => {
    expect(ring).toContain('!DictationLive.hidden && DictationLive.app !== "" && shownKind !== "private"');
    expect(ring).toMatch(/Label \{[^}]*text: DictationLive\.app/);
  });
  test('the power state is kuwai\'s own', () => {
    expect(ring).toContain('property bool battery: Idle.battery');
  });
});

describe('the voice variants', () => {
  test('one at a time, and none where there is no glow (battery, contrast, private, still)', () => {
    const ac = ringLook('listening', { hearing: true });
    expect(VARIANTS).toEqual(['aurora', 'breathe', 'wave', 'ribbon', 'spectrum']);
    expect(variantMix('breathe', ac)).toEqual({ wave: 0, ribbon: 0, spectrum: 0, aurora: 0 });
    expect(variantMix('ribbon', ac)).toEqual({ wave: 0, ribbon: 1, spectrum: 0, aurora: 0 });
    expect(variantMix('spectrum', ac)).toEqual({ wave: 0, ribbon: 0, spectrum: 1, aurora: 0 });
    for (const seen of [{ hearing: true, battery: true }, { hearing: true, contrast: true }, { hearing: true, still: true }]) {
      expect(variantMix('ribbon', ringLook('listening', seen)).ribbon).toBe(0);
      expect(variantMix('aurora', ringLook('listening', seen))).toEqual({ wave: 0, ribbon: 0, spectrum: 0, aurora: 0 });
    }
    expect(variantMix('aurora', ringLook('writing', { hearing: false }))).toEqual({ wave: 0, ribbon: 0, spectrum: 0, aurora: 0 });
    expect(variantMix('spectrum', ringLook('private', { hearing: true })).spectrum).toBe(0);
  });
  test('the spectrum drifts only while you speak', () => {
    expect(drift(0.2, 0, 1000)).toBe(0.2);
    expect(drift(0.2, 1, 1000)).toBeCloseTo(0.2 + DRIFT_PER_S, 5);
    expect(drift(0.95, 1, 1000)).toBeCloseTo((0.95 + DRIFT_PER_S) % 1, 5);
  });
  test('the ribbon runs under the pill: its edge and its centre, the bottom middle until the pill says', () => {
    const b = { monitor: 'DP-3', x: 100, y: 100, w: 1000, h: 600 };
    expect(ribbonPlace(b, null)).toEqual({ dx: 0, top: false });
    expect(ribbonPlace(b, { monitor: 'DP-3', x: 500, y: 60, w: 400, h: 48 })).toEqual({ dx: 100, top: true });
    expect(ribbonPlace(b, { monitor: 'DP-3', x: 200, y: 680, w: 200, h: 48 })).toEqual({ dx: -300, top: false });
    expect(ribbonPlace(b, { monitor: 'eDP-1', x: 500, y: 60, w: 400, h: 48 })).toEqual({ dx: 0, top: false });
  });
});

describe('aurora, the default look', () => {
  const ring = readFileSync(new URL('../../shell/modules/voxtype/VoxTarget.qml', import.meta.url), 'utf8');
  test('it is the default: the waveform with the glow under it, shading with the voice, and no drift', () => {
    expect(ring).toContain('property string variant: "aurora"');
    const m = variantMix('aurora', ringLook('listening', { hearing: true }));
    expect(m).toEqual({ wave: 1, ribbon: 0, spectrum: 0, aurora: 1 });
    expect(ring).toMatch(/if \(root\.mix\.spectrum\) root\.drift/);
  });
  test('a command keeps its sweep and its slower breath under aurora', () => {
    const c = ringLook('command', { hearing: true });
    expect(c.sweep).toBe(true);
    expect(variantMix('aurora', c).aurora).toBe(1);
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
  test('the take\'s window off-screen (another workspace, hidden): away too, and the pill has no window to sit on', () => {
    const w = pillWish('ticker', 1, null, 3, null, null, null, { away: true });
    expect(w.away).toBe(true);
    expect(w.target).toBeNull();
  });
  test('the pill\'s monitor follows the take\'s window, else the one you are on', () => {
    const live = readFileSync(new URL('../../shell/services/DictationLive.qml', import.meta.url), 'utf8');
    const host = readFileSync(new URL('../../shell/modules/voxtype/VoxtypeHost.qml', import.meta.url), 'utf8');
    const target = readFileSync(new URL('../../shell/modules/voxtype/VoxTarget.qml', import.meta.url), 'utf8');
    expect(live).toContain('readonly property string takeScreen: seatScreen !== "" && Screens.present(seatScreen) ? seatScreen : Screens.focusedName || screen');
    expect(target).toContain('DictationLive.seatScreen = on && b ? b.monitor : "";');
    expect(host).toContain('? DictationLive.takeScreen : ""');
  });
  test('a panel that takes the keyboard says so before it has it (the fork reads it at the field\'s activation)', () => {
    const owner = readFileSync(new URL('../../shell/services/KeyOwner.qml', import.meta.url), 'utf8');
    expect(owner).toContain('blockWrites: true');
  });
});

describe('the island says where it ends', () => {
  const bar = surface("shell/modules/island/IslandBar.qml");
  const target = readFileSync(new URL('../../shell/modules/voxtype/VoxTarget.qml', import.meta.url), 'utf8');
  test('its target height (grown, peeking, a panel) while it shows, published per screen', () => {
    expect(bar).toContain('readonly property real reach: (showBar ? outNow : panelHere || grown || bannerHere || peekHere || deviceHere) ? Math.round(top + targetH) : 0');
    expect(bar).toContain('onReachChanged: Island.setReach(screenName, reach)');
  });
  test('VoxTarget hands it to the pill, and looks again when focus moves mid-take', () => {
    expect(target).toContain('{ under: VoxRing.under(Island.reaches, Theme.s2), away: on && address !== "", at: takeAt, kind: seatKind, field: seatKind === "field" ? field : null, wait: waiting, kuu: kuu }');
    expect(target).toMatch(/monitorremoved\|activewindowv2\)\//);
  });
});

describe('where the pill sits: above the field, on the seam, or under the island', () => {
  const tiled = place('0xa', [win({ at: [1937, 48], size: [2400, 1300] })], [dp], look);
  const max = place('0xa', [win({ fullscreen: 1, at: [1920, 36], size: [2560, 1404] })], [dp], look);
  const full = place('0xa', [win({ fullscreen: 2, at: [1920, 0], size: [2560, 1440] })], [dp], look);
  const pill = { h: 44, gap: 8 };
  test('a browser\'s chat box the accessibility tree knows: its box, in the monitor\'s pixels', () => {
    const f = fieldBox(tiled, { address: '0xa', x: 600, y: 700, w: 900, h: 60, frame: { w: 2400, h: 1300 } }, 'firefox', 0);
    expect(f).toEqual({ x: 617, y: 748, w: 900, h: 60, from: 'field' });
    expect(pillSeat(tiled, f, pill)).toBe('field');
  });
  test('a toolkit that draws its own shadow: the frame\'s margins come off', () => {
    const f = fieldBox(tiled, { address: '0xa', x: 640, y: 740, w: 900, h: 60, frame: { w: 2480, h: 1380 } }, 'org.gnome.TextEditor', 0);
    expect(f).toMatchObject({ x: 617, y: 748 });
  });
  test('another window\'s box, a frame smaller than the window, or no box: none from the tree', () => {
    expect(fieldBox(tiled, { address: '0xb', x: 10, y: 10, w: 90, h: 30 }, 'firefox', 0)).toBeNull();
    expect(fieldBox(tiled, { address: '0xa', x: 10, y: 10, w: 90, h: 30, frame: { w: 800, h: 600 } }, 'firefox', 0)).toBeNull();
    expect(fieldBox(tiled, { address: '0xa', x: 5000, y: 10, w: 90, h: 30 }, 'firefox', 0)).toBeNull();
    expect(fieldBox(tiled, null, 'firefox', 0)).toBeNull();
    expect(fieldBox(full, { address: '0xa', x: 10, y: 10, w: 90, h: 30 }, 'firefox', 0)).toBeNull();
  });
  test('T3 Code shows no tree: its composer, at the window\'s bottom, growing with the words in it', () => {
    const app = COMPOSERS['com.t3tools.T3Code'];
    const one = fieldBox(tiled, null, 'com.t3tools.T3Code', 0);
    expect(one).toMatchObject({ w: app.w, h: app.h, from: 'app' });
    expect(one.y + one.h).toBe(tiled.win.y + tiled.win.h - app.bottom);
    expect(one.x + one.w / 2).toBeCloseTo(tiled.win.x + tiled.win.w / 2, 0);
    const perLine = Math.floor((app.w - app.pad) / app.charW);
    expect(fieldBox(tiled, null, 'com.t3tools.T3Code', perLine * app.base).h).toBe(app.h);
    const four = fieldBox(tiled, null, 'com.t3tools.T3Code', perLine * 3 + 1);
    expect(four.h).toBe(app.h + app.line * 2);
    expect(four.y).toBe(one.y - app.line * 2);
    expect(fieldBox(tiled, null, 'com.t3tools.T3Code', 1e6).h).toBe(app.h + app.grow);
    const narrow = place('0xa', [win({ at: [1937, 48], size: [700, 1300] })], [dp], look);
    expect(fieldBox(narrow, null, 'com.t3tools.T3Code', perLine * 3).h).toBeGreaterThan(app.h + app.line * 2);
    expect(pillSeat(tiled, one, pill)).toBe('field');
    expect(pillSeat(max, fieldBox(max, null, 'com.t3tools.T3Code', 0), pill)).toBe('field');
  });
  test('T3 Code with its tree on (--force-renderer-accessibility): the real box, grown upward as the take adds lines', () => {
    const app = COMPOSERS['com.t3tools.T3Code'];
    const seen = { address: '0xa', x: 740, y: 1100, w: 918, h: 146, frame: { w: 2400, h: 1300 } };
    const start = fieldBox(tiled, seen, 'com.t3tools.T3Code', 0);
    expect(start).toMatchObject({ y: tiled.win.y + 1100, h: 146, from: 'field' });
    const perLine = Math.floor((918 - app.pad) / app.charW);
    const three = fieldBox(tiled, seen, 'com.t3tools.T3Code', perLine * 3);
    expect(three.y).toBe(start.y - app.line * 2);
    expect(three.y + three.h).toBe(start.y + start.h);
    expect(fieldBox(tiled, seen, 'firefox', perLine * 3).y).toBe(start.y);
  });
  test('a terminal: no field, the bottom seam; a field filling most of the window: the seam', () => {
    expect(fieldBox(tiled, null, 'kitty', 0)).toBeNull();
    expect(pillSeat(tiled, null, pill)).toBe('seam');
    expect(pillSeat(max, null, pill)).toBe('seam');
    const editor = fieldBox(tiled, { address: '0xa', x: 0, y: 40, w: 2400, h: 1200 }, 'org.gnome.TextEditor', 0);
    expect(pillSeat(tiled, editor, pill)).toBe('seam');
  });
  test('a field at the very top, no room above it: the seam', () => {
    const top = fieldBox(tiled, { address: '0xa', x: 600, y: 20, w: 900, h: 40 }, 'firefox', 0);
    expect(pillSeat(tiled, top, pill)).toBe('seam');
    const low = fieldBox(tiled, { address: '0xa', x: 600, y: 80, w: 900, h: 40 }, 'firefox', 0);
    expect(pillSeat(tiled, low, pill)).toBe('field');
  });
  test('fullscreen, or the window not visible (another workspace): under the island', () => {
    expect(pillSeat(full, fieldBox(full, null, 'com.t3tools.T3Code', 0), pill)).toBe('island');
    expect(pillSeat(null, null, pill)).toBe('island');
  });
  test('the pill waits for the field only where the tree may give one, and only so long', () => {
    expect(fieldWait(tiled, null, 'firefox', 0)).toBe(true);
    expect(fieldWait(tiled, null, 'firefox', FIELD_WAIT_MS)).toBe(false);
    expect(fieldWait(tiled, { address: '0xa' }, 'firefox', 0)).toBe(false);
    expect(fieldWait(tiled, { address: '0xb' }, 'firefox', 0)).toBe(true);
    for (const cls of ['kitty', 'com.mitchellh.ghostty', 'Alacritty', 'foot', 'org.wezfurlong.wezterm', 'com.t3tools.T3Code']) expect(fieldWait(tiled, null, cls, 0)).toBe(false);
    expect(fieldWait(full, null, 'firefox', 0)).toBe(false);
    expect(TERMINAL.test('kitty')).toBe(true);
    expect(TERMINAL.test('firefox')).toBe(false);
  });
  test('the seat holds for the take while the window and its field stay; the composer growing keeps it', () => {
    const a = fieldBox(tiled, null, 'com.t3tools.T3Code', 0), b = fieldBox(tiled, null, 'com.t3tools.T3Code', 600);
    expect(seatKey(tiled, a)).toBe(seatKey(tiled, b));
    expect(seatKey(tiled, null)).not.toBe(seatKey(tiled, a));
    expect(seatKey(max, a)).not.toBe(seatKey(tiled, a));
    expect(seatKey(null, a)).toBe('');
  });
  test('the wish says the seat, the field, the wait and when the take began', () => {
    const f = fieldBox(tiled, null, 'com.t3tools.T3Code', 0);
    const w = pillWish('ticker', 1, tiled, 3, null, null, null, { kind: 'field', field: f, wait: false, at: 42 });
    expect(w.seat).toBe('field');
    expect(w.at).toBe(42);
    expect('wait' in w).toBe(false);
    expect(w.target.field).toEqual({ x: f.x, y: f.y, w: f.w, h: f.h });
    const s = pillWish('ticker', 1, tiled, 3, null, null, null, { kind: 'seam', wait: true });
    expect(s).toMatchObject({ seat: 'seam', wait: true });
    expect('field' in s.target).toBe(false);
    expect('seat' in pillWish('ticker', 1, tiled, 3)).toBe(false);
  });
});

describe('the words are never read out twice', () => {
  test('the ring\'s caption: never while the words are in the field, whatever the style', () => {
    for (const style of ['island', 'field', 'words', 'ticker', 'status', 'fancy']) expect(captionWanted(style, true)).toBe(false);
  });
  test('the island: no dictated words while they are in the field, in any phase of a take', () => {
    for (const phase of [...LIVE, 'writing', 'delivered', 'clipboard'])
      expect(words({ phase, inField: true, open: true, text: 'so the idea is', final: 'So the idea is.' })).toEqual({ mode: '', text: '' });
    expect(words({ phase: 'listening', inField: false, open: true, text: 'so the idea is' }).text).toContain('so the idea is');
  });
});

describe('the edge-glow target style', () => {
  const kind = (style, phase, priv) => targetKind(style, phase, tone(phase), !!priv);
  test('target styles are ring, edge-glow and off; edge-glow adds a failed flash while off stays silent', () => {
    expect(TARGET_STYLES).toEqual(['ring', 'edge-glow', 'off']);
    expect(kind('ring', 'failed')).toBe('');
    for (const p of ['failed', 'untyped', 'silent', 'send-failed', 'stopped', 'do-failed']) {
      expect(kind('edge-glow', p)).toBe('failed');
      expect(kind('edge-glow', p, true)).toBe('');
      expect(kind('off', p)).toBe('');
    }
    for (const p of ['listening', 'writing', 'delivered', 'do-listening']) {
      expect(kind('edge-glow', p)).toBe(kind('ring', p));
      expect(kind('off', p)).toBe('');
    }
    expect(RING_TONE.failed).toBe('bad');
  });
  test('the frame is the window and its border, with the room outside each side up to the screen, the bar and the next window', () => {
    const lk = { border: 2, rounding: 18 };
    const free = place('0xa', [win({ at: [2320, 300], size: [1200, 700] })], [dp], look);
    expect(edgeFrame(free, [], lk)).toEqual({ x: 398, y: 298, w: 1204, h: 704, radius: 20, border: 2, room: { l: 398, t: 262, r: 958, b: 438 }, spill: 262, inner: EDGE_VEIL });
    const tiled = place('0xa', [win({ at: [1937, 48], size: [1260, 1380] })], [dp], look);
    const f = edgeFrame(tiled, [{ x: 1287, y: 48, w: 1256, h: 1380 }], lk);
    expect(f.room).toEqual({ l: 15, t: 10, r: 6, b: 10 });
    expect(f.spill).toBe(0);
    expect(f.inner).toBe(EDGE_VEIL);
    const under = edgeFrame(free, [{ x: 0, y: 0, w: 2560, h: 1440 }], lk);
    expect(under.room).toEqual(edgeFrame(free, [], lk).room);
    const max = place('0xa', [win({ fullscreen: 1, at: [1920, 36], size: [2560, 1404] })], [dp], look);
    const m = edgeFrame(max, [], lk);
    expect(m.room).toEqual({ l: 0, t: 0, r: 0, b: 0 });
    expect(m.spill).toBe(0);
    expect(m.inner).toBe(EDGE_VEIL);
    const even = edgeFrame(place('0xa', [win({ at: [1920 + EDGE_SPILL_MIN + 2, 36 + EDGE_SPILL_MIN + 2], size: [2560 - 2 * EDGE_SPILL_MIN - 4, 1404 - 2 * EDGE_SPILL_MIN - 4] })], [dp], look), [], lk);
    expect(even.spill).toBe(EDGE_SPILL_MIN);
    const full = place('0xa', [win({ fullscreen: 2, at: [1920, 0], size: [2560, 1440] })], [dp], look);
    expect(edgeFrame(full, [{ x: 10, y: 10, w: 100, h: 100 }], lk)).toMatchObject({ x: 0, y: 0, w: 2560, h: 1440, radius: 0, border: 0, spill: 0, room: { l: 0, t: 0, r: 0, b: 0 } });
    expect(edgeFrame(null, [], lk)).toBeNull();
  });
  test('the looks: aurora first, then the line and the wave', () => {
    expect(EDGE_STYLES).toEqual(['trace', 'halo', 'aurora']);
    const schema = JSON.parse(readFileSync(new URL('../../shell/config/settings-schema.json', import.meta.url), 'utf8'));
    const e = schema.settings.find(x => x.key === 'dictationEdgeStyle');
    expect([...e.enum].sort()).toEqual([...EDGE_STYLES].sort());
    expect(e.default).toBe('aurora');
  });
  test('AC waves with the voice and sweeps while transcribing; battery only brightens, slower, shorter, no sweep', () => {
    const ac = edgeLook('listening', { hearing: true });
    expect(ac).toMatchObject({ breathes: true, wave: true, sweep: false, reach: EDGE_REACH });
    expect(ac.tickMs).toBeLessThan(BATTERY_TICK_MS);
    expect(edgeLook('writing', {})).toMatchObject({ breathes: false, wave: false, sweep: true });
    expect(edgeLook('command', { hearing: true })).toMatchObject({ wave: true, sweep: true });
    const bat = edgeLook('listening', { hearing: true, battery: true });
    expect(bat).toMatchObject({ breathes: true, wave: false, sweep: false, tickMs: BATTERY_TICK_MS });
    expect(bat.glowMax).toBeLessThan(ac.glowMax);
    expect(bat.reach).toBeLessThan(ac.reach);
    expect(edgeLook('writing', { battery: true }).sweep).toBe(false);
    expect(edgeLook('command', { hearing: true, battery: true }).sweep).toBe(false);
  });
  test('reduced motion, high contrast, private, delivered and failed keep motion off', () => {
    for (const k of ['listening', 'writing', 'command', 'warn']) {
      expect(edgeLook(k, { hearing: true, still: true })).toMatchObject({ breathes: false, wave: false, sweep: false });
      expect(edgeLook(k, { hearing: true, contrast: true })).toMatchObject({ breathes: false, wave: false, sweep: false });
    }
    expect(edgeLook('private', { hearing: true })).toMatchObject({ breathes: false, wave: false, sweep: false });
    expect(edgeLook('private', {}).reach).toBeLessThan(EDGE_REACH);
    expect(edgeLook('done', { hearing: true }).glowRest).toBeGreaterThan(0.8);
    expect(edgeLook('failed', { hearing: true }).glowRest).toBeGreaterThan(0.8);
  });
  test('the wave travels faster with the voice and stays a fraction', () => {
    expect(travel(0, 0, 1000)).toBeCloseTo(0.4);
    expect(travel(0, 1, 500)).toBeCloseTo(0.9);
    expect(travel(0.9, 1, 500)).toBeCloseTo(0.8);
    expect(travel(0.5, 1, 0)).toBe(0.5);
  });
  test('edge glow reuses the target surface, never opens a mic stream or polls hyprctl, and never displays dictated text', () => {
    const target = readFileSync(new URL('../../shell/modules/voxtype/VoxTarget.qml', import.meta.url), 'utf8');
    const edge = readFileSync(new URL('../../shell/modules/voxtype/VoxEdgeGlow.qml', import.meta.url), 'utf8');
    expect(target).toContain('property string targetStyle: Settings.dictationTarget');
    expect(target).toContain('VoxEdgeGlow {');
    expect(target).toContain('mask: Region {}');
    expect(target).toContain('WlrLayershell.keyboardFocus: WlrKeyboardFocus.None');
    expect((target.match(/PwNodePeakMonitor/g) || []).length).toBe(1);
    expect(edge).toContain('voxedge.frag.qsb');
    expect((edge.match(/^\s*Strip \{/gm) || []).length).toBe(4);
    expect(edge).not.toMatch(/\bTimer\b|FrameAnimation/);
    expect(edge).toContain('readonly property bool wordless: true');
    expect(edge).not.toMatch(/Animation\.Infinite|hyprctl|PwNodePeakMonitor|voxText|DictationLive\.final|\bLabel\b|\bText\b/);
    expect(edge).not.toMatch(/Theme\.(red|orange|green|accent)\b/);
  });
});

test('the pill is told the notch surface it should match, whole or not at all', () => {
  const s = { fill: '#101010', ink: '#FFFFFF', edge: '#26ffffff' };
  expect(skin(s)).toEqual({ fill: '#101010', ink: '#ffffff', edge: '#26ffffff' });
  for (const bad of [null, {}, { ...s, ink: 'white' }, { ...s, edge: '#12345' }]) expect(skin(bad)).toBe(null);
  expect(pillWish('ticker', 1, null, 3, null, null, { skin: s }).skin.fill).toBe('#101010');
  expect('skin' in pillWish('ticker', 1, null, 3, null, null, { skin: {} })).toBe(false);
});
