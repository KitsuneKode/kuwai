import { dark } from '../helpers/theme.mjs';
import { describe, expect, test } from 'bun:test';
import { readFileSync } from 'node:fs';
import {
  AC_TICK_MS, COMMAND_POLE, CREST_MS, EDGE_TAP_PX, EDGE_VEIL, FLOW_MAX_MS, ISLAND_GROUND, SEMANTIC_GAP,
  calm, clearHue, contrastRatio, dictationPalette, edgeArc, edgeLength, edgeRound, edgeSource, edgeTints,
  flowStep, hueGap, oklch, oklchHex, pushed, rgbOf,
} from '../../shell/modules/voxtype/voxRing.mjs';

const read = p => readFileSync(new URL('../../shell/' + p, import.meta.url), 'utf8');
const roles = dark();
const named = k => '#' + ['r', 'g', 'b'].map(c => Math.round(roles[k][c] * 255).toString(16).padStart(2, '0')).join('');
const semantic = { done: named('green'), warn: named('yellow'), bad: named('red') };
const semanticHues = Object.values(semantic).map(c => oklch(c).h);
const sweep = Array.from({ length: 72 }, (_, i) => oklchHex(0.68, 0.16, i * 5));
const themes = ['#0a84ff', '#66c7ff', '#ff375f', '#30d158', '#ff9f0a', '#bf5af2', '#e5c07b', '#7aa2f7', '#d97757', '#88c0d0', '#8e8e93', '#ffffff', '#000000', '#1a1a1a'];

describe('OKLCH round trip', () => {
  test('a colour comes back as itself', () => {
    for (const hex of ['#0a84ff', '#ff453a', '#30d158', '#ffd60a', '#808080', '#000000', '#ffffff']) {
      const c = oklch(hex);
      expect(oklchHex(c.L, c.C, c.h)).toBe(hex);
    }
  });
  test('out-of-gamut chroma is pulled in, keeping lightness and hue', () => {
    const out = oklchHex(0.8, 0.4, 255);
    expect(out).toMatch(/^#[0-9a-f]{6}$/);
    expect(oklch(out).L).toBeCloseTo(0.8, 2);
    expect(hueGap(oklch(out).h, 255)).toBeLessThan(2);
  });
  test('QML colours (r, g, b in 0..1) and #aarrggbb read like hex', () => {
    expect(rgbOf({ r: 1, g: 0.5, b: 0 })).toEqual([1, 0.5, 0]);
    expect(rgbOf('#f5ffffff')).toEqual([1, 1, 1]);
    expect(rgbOf('nonsense')).toEqual([0, 0, 0]);
  });
});

describe('the dictation palette follows the theme accent', () => {
  test('a different accent gives a different listening colour; no fixed pink', () => {
    const blue = dictationPalette('#0a84ff', semantic), green = dictationPalette('#30d158', semantic);
    expect(blue.listening).not.toBe(green.listening);
    for (const a of themes) expect(dictationPalette(a, semantic).listening).not.toBe('#ff7a98');
    expect(hueGap(oklch(blue.listening).h, oklch('#0a84ff').h)).toBeLessThan(4);
  });
  test('every colour is #rrggbb, and listening and command read at 4.5:1 or more on the island, for any accent', () => {
    for (const a of [...themes, ...sweep]) {
      const p = dictationPalette(a, semantic);
      for (const k of ['listening', 'writing', 'private', 'done', 'warn', 'bad']) expect(p[k]).toMatch(/^#[0-9a-f]{6}$/);
      for (const k of ['listening', 'writing', 'done', 'warn', 'bad']) expect(contrastRatio(p[k], ISLAND_GROUND)).toBeGreaterThanOrEqual(4.5);
    }
  });
  test('luminous, never muddy or garish: lightness and chroma stay in a band', () => {
    for (const a of [...themes, ...sweep]) {
      const p = dictationPalette(a, semantic);
      for (const k of ['listening', 'writing']) {
        const c = oklch(p[k]);
        expect(c.L).toBeGreaterThanOrEqual(0.75);
        expect(c.L).toBeLessThanOrEqual(0.9);
        expect(c.C).toBeGreaterThan(0.04);
        expect(c.C).toBeLessThanOrEqual(0.155);
      }
    }
  });
  test('done, warn and bad stay the system green, yellow and red, and the take never wears their hue', () => {
    for (const a of [...themes, ...sweep]) {
      const p = dictationPalette(a, semantic);
      expect([p.done, p.warn, p.bad]).toEqual([semantic.done, semantic.warn, semantic.bad]);
      for (const k of ['listening', 'writing']) for (const h of semanticHues) expect(hueGap(oklch(p[k]).h, h)).toBeGreaterThanOrEqual(SEMANTIC_GAP - 1);
    }
  });
  test('a command is a distinct analogous hue, never the dictation one', () => {
    for (const a of [...themes, ...sweep]) {
      const p = dictationPalette(a, semantic);
      expect(hueGap(oklch(p.listening).h, oklch(p.writing).h)).toBeGreaterThanOrEqual(30);
    }
  });
  test('a private field is a calm, muted neutral', () => {
    for (const a of themes) expect(oklch(dictationPalette(a, semantic).private).C).toBeLessThan(0.025);
  });
  test('a grey accent gets a cool silver, not a random hue', () => {
    const p = dictationPalette('#8e8e93', semantic);
    expect(oklch(p.listening).C).toBeGreaterThan(0.04);
    expect(hueGap(oklch(p.listening).h, 250)).toBeLessThan(8);
  });
  test('clearHue pushes out of a semantic hue and keeps its direction', () => {
    expect(clearHue(30, [28], 26)).toBeCloseTo(54, 6);
    expect(clearHue(20, [28], 26)).toBeCloseTo(2, 6);
    expect(clearHue(200, [28], 26)).toBe(200);
    expect(clearHue(100, [95, 140], 26, 1)).toBeCloseTo(166, 6);
  });
});

describe('three stops for the glow', () => {
  test('the primary is the take colour on a dark theme; the companion is analogous; the peak is luminous', () => {
    for (const a of themes) {
      const base = dictationPalette(a, semantic).listening;
      const t = edgeTints(base, 'listening', false);
      expect(t.tint).toBe(oklchHex(oklch(base).L, oklch(base).C, oklch(base).h));
      const turn = hueGap(oklch(t.tint).h, oklch(t.tint2).h);
      if (oklch(base).C > 0.05) {
        expect(turn).toBeGreaterThan(15);
        expect(turn).toBeLessThan(45);
      }
      expect(oklch(t.tint3).L).toBeGreaterThan(oklch(t.tint).L);
    }
  });
  test('the companion turns toward violet, away from the warm signal hues', () => {
    const blue = edgeTints(dictationPalette('#0a84ff', semantic).listening, 'listening', false);
    const h1 = oklch(blue.tint).h, h2 = oklch(blue.tint2).h;
    expect(hueGap(h2, COMMAND_POLE)).toBeLessThan(hueGap(h1, COMMAND_POLE));
  });
  test('a light theme deepens all three so they read on a pale window', () => {
    for (const a of themes) {
      const base = dictationPalette(a, semantic).listening;
      const t = edgeTints(base, 'listening', true);
      for (const k of ['tint', 'tint2', 'tint3']) expect(oklch(t[k]).L).toBeLessThanOrEqual(0.62);
      expect(contrastRatio(t.tint, '#ffffff')).toBeGreaterThanOrEqual(3);
    }
  });
  test('private is neutral in all three stops, light or dark', () => {
    for (const light of [false, true]) {
      const t = edgeTints(dictationPalette('#ff375f', semantic).private, 'private', light);
      for (const k of ['tint', 'tint2', 'tint3']) expect(oklch(t[k]).C).toBeLessThan(0.025);
    }
  });
});

describe('arc length round the rounded window', () => {
  const w = 1200, h = 700, rv = edgeRound(20, w, h);
  const per = edgeLength(w, h, rv);
  const walk = n => {
    const pts = [];
    const cx = w / 2 - rv, cy = h / 2 - rv;
    const segs = [
      [-cx, -h / 2, cx, -h / 2], null, [w / 2, -cy, w / 2, cy], null,
      [cx, h / 2, -cx, h / 2], null, [-w / 2, cy, -w / 2, -cy], null,
    ];
    const corners = [[cx, -cy, -Math.PI / 2], [cx, cy, 0], [-cx, cy, Math.PI / 2], [-cx, -cy, Math.PI]];
    let k = 0;
    for (let s = 0; s < 8; s++) {
      for (let i = 0; i < n; i++) {
        const f = i / n;
        if (segs[s]) { const [x0, y0, x1, y1] = segs[s]; pts.push([x0 + (x1 - x0) * f, y0 + (y1 - y0) * f]); }
        else { const [ox, oy, a0] = corners[k]; const a = a0 + f * Math.PI / 2; pts.push([ox + rv * Math.cos(a), oy + rv * Math.sin(a)]); }
      }
      if (!segs[s]) k++;
    }
    return pts;
  };
  test('the round under the veil is at least the veil, never more than half the short side', () => {
    expect(edgeRound(20, w, h)).toBe(EDGE_VEIL);
    expect(edgeRound(48, w, h)).toBe(48);
    expect(edgeRound(0, 40, 30)).toBe(15);
  });
  test('the loop length is the rounded rectangle\'s perimeter', () => {
    expect(per).toBeCloseTo(2 * (w + h) - 8 * rv + 2 * Math.PI * rv, 6);
  });
  test('walking the border at a constant speed, u rises at that speed: no stretching at corners or sides', () => {
    const pts = walk(400);
    let total = 0, worst = 0;
    for (let i = 1; i < pts.length; i++) {
      const [ax, ay] = pts[i - 1], [bx, by] = pts[i];
      const step = Math.hypot(bx - ax, by - ay);
      let du = edgeArc(bx, by, w, h, rv) - edgeArc(ax, ay, w, h, rv);
      if (du < -per / 2) du += per;
      total += du;
      worst = Math.max(worst, Math.abs(du - step));
    }
    expect(worst).toBeLessThan(0.05);
    expect(total).toBeCloseTo(per - Math.hypot(pts[0][0] - pts[pts.length - 1][0], pts[0][1] - pts[pts.length - 1][1]), 1);
  });
  test('it starts at the top centre and runs clockwise, a quarter per side', () => {
    const q = per / 4;
    expect(edgeArc(0, -h / 2, w, h, rv)).toBeCloseTo(0, 6);
    expect(edgeArc(w / 2, 0, w, h, rv)).toBeCloseTo(q, 6);
    expect(edgeArc(0, h / 2, w, h, rv)).toBeCloseTo(2 * q, 6);
    expect(edgeArc(-w / 2, 0, w, h, rv)).toBeCloseTo(3 * q, 6);
  });
  test('across the veil it changes smoothly: no flip on a corner\'s diagonal', () => {
    for (let d = 0; d <= EDGE_VEIL; d += 2) {
      const a = edgeArc(w / 2 - rv + rv * Math.cos(-Math.PI / 4 - 0.001) * (1 - d / rv), -(h / 2 - rv) + rv * Math.sin(-Math.PI / 4 - 0.001) * (1 - d / rv), w, h, rv);
      const b = edgeArc(w / 2 - rv + rv * Math.cos(-Math.PI / 4 + 0.001) * (1 - d / rv), -(h / 2 - rv) + rv * Math.sin(-Math.PI / 4 + 0.001) * (1 - d / rv), w, h, rv);
      expect(Math.abs(a - b)).toBeLessThan(0.1);
    }
  });
  test('the voice enters where the pill sits: the bottom middle by default, its centre on the top edge, clamped to the straight', () => {
    expect(edgeSource({ dx: 0, top: false }, w, h, rv)).toBeCloseTo(per / 2, 6);
    expect(edgeSource(null, w, h, rv)).toBeCloseTo(per / 2, 6);
    expect(edgeSource({ dx: 100, top: true }, w, h, rv)).toBeCloseTo(100, 6);
    expect(edgeSource({ dx: -100, top: true }, w, h, rv)).toBeCloseTo(per - 100, 6);
    expect(edgeSource({ dx: 5000, top: false }, w, h, rv)).toBeCloseTo(per / 2 - (w / 2 - rv), 6);
  });
  test('the shader walks the loop with the same formula', () => {
    const frag = read('shaders/voxedge.frag');
    expect(frag).toContain('float run = m.x <= c.x ? m.x');
    expect(frag).toContain(': m.y <= c.y ? c.x + QUARTER_TURN * rv + (c.y - m.y)');
    expect(frag).toContain(': c.x + rv * atan(m.x - c.x, max(m.y - c.y, 0.0001));');
    expect(frag).toContain('if (p.y < 0.0) return p.x >= 0.0 ? run : 4.0 * q - run;');
    expect(frag).toContain('return p.x >= 0.0 ? 2.0 * q - run : 2.0 * q + run;');
    expect(frag).toContain('float per = 4.0 * (hs.x + hs.y - 2.0 * rv + QUARTER_TURN * rv);');
    expect(frag).not.toContain('atan(n.x, -n.y)');
  });
  test('every wave fits a whole number of cycles round the loop, so nothing seams', () => {
    const frag = read('shaders/voxedge.frag');
    expect(frag).toContain('return max(1.0, floor(per / wavelength + 0.5));');
    const waves = [...frag.matchAll(/sin\(TAU \* \(t \* (\w+)\(per, [\d.]+\)/g)];
    expect(waves.length).toBeGreaterThanOrEqual(5);
    for (const m of waves) expect(m[1]).toBe('cycles');
    expect(frag).toContain('float g = t * cycles(per, 1100.0) - orbit;');
    expect(frag).not.toMatch(/\d*\.\d*[1-9]\d* \* phase|phase \*/);
  });
});

describe('the flow moves every frame, and only while there is something to move', () => {
  test('the level glides toward the voice: quick up, slower down, and rests at exactly zero', () => {
    let f = calm();
    for (let t = 0; t < 120; t += 8) f = flowStep(f, 1, 8);
    expect(f.level).toBeGreaterThan(0.9);
    const top = f.level;
    f = flowStep(f, 0, 16);
    expect(f.level).toBeGreaterThan(top * 0.85);
    for (let t = 0; t < 3000; t += 16) f = flowStep(f, 0, 16);
    expect(f.level).toBe(0);
    expect(f.crest).toBe(0);
  });
  test('a sudden syllable sets a crest that fades over a few hundred ms', () => {
    let f = flowStep(calm(), 0.8, 8);
    expect(f.crest).toBeGreaterThan(0.9);
    const c0 = f.crest;
    for (let t = 0; t < CREST_MS; t += 8) f = flowStep(f, f.level, 8);
    expect(f.crest).toBeLessThan(c0 * 0.5);
    expect(f.crest).toBeGreaterThan(0);
  });
  test('the phase and the colour orbit stay fractions, faster with the voice', () => {
    let quiet = calm(), loud = calm();
    for (let t = 0; t < 2000; t += 16) { quiet = flowStep(quiet, 0, 16); loud = flowStep({ ...loud, level: 1 }, 1, 16); }
    for (const f of [quiet, loud]) for (const k of ['phase', 'orbit']) { expect(f[k]).toBeGreaterThanOrEqual(0); expect(f[k]).toBeLessThan(1); }
    expect(flowStep({ ...calm(), level: 1 }, 1, 16).phase).toBeGreaterThan(flowStep(calm(), 0, 16).phase);
  });
  test('a stalled frame never jumps', () => {
    const f = flowStep(calm(), 1, 5000);
    expect(f.phase).toBeCloseTo(flowStep(calm(), 1, FLOW_MAX_MS).phase, 9);
  });
  test('the history glides between samples and starts over when one is pushed', () => {
    let f = calm();
    f = flowStep(f, 0.5, AC_TICK_MS / 2, { tickMs: AC_TICK_MS });
    expect(f.glide).toBeCloseTo(0.5, 6);
    f = flowStep(f, 0.5, AC_TICK_MS, { tickMs: AC_TICK_MS });
    expect(f.glide).toBe(1);
    expect(pushed(f)).toMatchObject({ glide: 0, age: 0, level: f.level, phase: f.phase });
  });
  test('the writing sweep runs only while it is asked for', () => {
    expect(flowStep(calm(), 0, 16, { sweepMs: 1300, sweeping: true }).sweep).toBeCloseTo(16 / 1300, 6);
    expect(flowStep({ ...calm(), sweep: 0.4 }, 0, 16, { sweepMs: 1300 }).sweep).toBe(0);
  });
});

describe('wired as it is drawn', () => {
  const target = read('modules/voxtype/VoxTarget.qml');
  const edge = read('modules/voxtype/VoxEdgeGlow.qml');
  const frag = read('shaders/voxedge.frag');
  test('one frame clock, on only while the mic is heard or the words are being written, never under reduced motion or on battery', () => {
    expect((target.match(/FrameAnimation \{/g) || []).length).toBe(1);
    expect(target).toContain('running: (root.hearing || root.edgeSweep) && !root.still && root.edgeGlow && !root.battery');
    expect(target).toContain('onRunningChanged: root.flow = VoxRing.calm()');
    expect(target).not.toMatch(/writeSweepTick/);
  });
  test('the voice is sampled at 25 Hz and every sample feeds the edge history', () => {
    expect(AC_TICK_MS).toBeLessThanOrEqual(40);
    expect(AC_TICK_MS).toBeGreaterThanOrEqual(33);
    expect(target).toContain('const everyTick = root.edgeGlow && root.edgePaint.wave;');
    expect(target).toContain('if (everyTick) root.flow = VoxRing.pushed(root.flow);');
  });
  test('the colours come from the theme palette as three stops', () => {
    expect(target).toContain('readonly property var tints: VoxRing.edgeTints(Theme.dictationGlow[VoxRing.RING_TONE[shownKind]], shownKind, light)');
    expect(target).not.toMatch(/Theme\.(textPrimary|inkOnLight)\b.*tint/);
    expect(target).not.toMatch(/companionHue|hslHue/);
  });
  test('every uniform the shader reads is a property of the strip', () => {
    const block = frag.match(/uniform buf \{([\s\S]*?)\};/)[1];
    const names = [...block.matchAll(/^\s*\w+\s+(\w+);/gm)].map(m => m[1]).filter(n => !n.startsWith('qt_'));
    expect(names.length).toBeGreaterThan(20);
    for (const n of names) expect(edge).toMatch(new RegExp('property \\w+ ' + n + ':'));
  });
  test('the three looks keep their ids; aurora is the default', () => {
    expect(frag).toContain('if (style > 1.5) {');
    expect(frag).toContain('} else if (style < 0.5) {');
    expect(read('modules/voxtype/voxRing.mjs')).toContain("export const EDGE_STYLES = ['trace', 'halo', 'aurora'];");
  });
  test('the glow hugs the window: a veil inside, spill outside only with even room', () => {
    expect(frag).toContain('if (d > spill + 1.5 || inner > veil) {');
    expect(edge).toContain('readonly property real outer: (framed ? Math.min(paint.reach, frame.spill) : 0) + 2');
    expect(frag).not.toMatch(/room|inward/);
    expect(EDGE_TAP_PX).toBeGreaterThan(0);
  });
});
