import { describe, expect, test } from 'bun:test';
import { readFileSync } from 'node:fs';
import { reveal, restIn, exitScale, fitIn } from '../../shell/modules/island/islandMorph.mjs';
import { exitReveal } from '../../shell/modules/island/panelSwipe.mjs';
import { surface } from "../helpers/surfaces.mjs";

const read = p => readFileSync(new URL(p, import.meta.url), 'utf8');
const theme = read('../../shell/config/Theme.qml');
const bar = surface("shell/modules/island/IslandBar.qml");
const body = read('../../shell/modules/island/IslandBody.qml');
const rest = surface('shell/modules/island/IslandRest.qml');

function tier(name) {
  const m = theme.match(new RegExp(`property var ${name}: (?:Feel\\.tuned)?\\(\\{ stiffness: ([\\d.]+), damping: ([\\d.]+) \\}[,)]`));
  if (!m) throw new Error(`no ${name} in Theme.qml`);
  return { stiffness: +m[1], damping: +m[2] };
}

function spring(value, target, epsilon, t) {
  return {
    value, target, velocity: 0, settled: false,
    step(dt) {
      let x = this.value, v = this.velocity, left = Math.min(dt, 0.05);
      while (left > 0) {
        const h = Math.min(left, 0.002);
        v += (-t.stiffness * (x - this.target) - t.damping * v) * h;
        x += v * h;
        left -= h;
      }
      if (Math.abs(x - this.target) < epsilon && Math.abs(v) < epsilon * 20) { this.value = this.target; this.velocity = 0; this.settled = true; }
      else { this.value = x; this.velocity = v; }
    },
  };
}

const REST = { w: 88, h: 34 };
const PATHS = [
  { name: 'calendar panel', w: 324, h: 564, panel: true },
  { name: 'power panel', w: 560, h: 235, panel: true },
  { name: 'glance', w: 370, h: 52 },
  { name: 'everything (hover full)', w: 722, h: 148 },
  { name: 'device or alarm card', w: 460, h: 84 },
  { name: 'notification peek', w: 460, h: 76 },
];

function collapse(path, t, hz, keyed) {
  const v = spring(1, 0, 0.001, t), sw = spring(path.w, REST.w, 0.3, t), sh = spring(path.h, REST.h, 0.3, t);
  const frames = [];
  for (let i = 0; i < hz * 2 && !(v.settled && sw.settled && sh.settled); i++) {
    for (const s of [v, sw, sh]) s.step(1 / hz);
    const k = keyed ? v.value : path.panel ? exitReveal(v.value) : reveal(v.value, false);
    const scale = exitScale(sw.value, sh.value, path.w, path.h);
    const restOp = restIn(keyed ? v.value * 2 : v.value) * Math.max(0, Math.min(1, (sh.value / REST.h - 0.5) / 0.4));
    frames.push({ out: k, scale, restOp, shapeW: sw.value, shapeH: sh.value });
  }
  return frames;
}

describe('a shape folding home never blinks (owner report 2026-12-03)', () => {
  for (const tierName of ['surfaceOut', 'surfaceKeyOut']) {
    for (const hz of [60, 144]) {
      for (const path of PATHS) {
        test(`${path.name}, ${tierName} at ${hz} Hz: the content fades over several frames, the resting row overlaps it, nothing is sheared`, () => {
          const keyed = path.panel && tierName === 'surfaceKeyOut';
          const frames = collapse(path, tier(tierName), hz, keyed);
          let last = 1;
          const maxDrop = 60 / hz * (tierName === 'surfaceKeyOut' ? 0.45 : 0.35);
          let restArrived = false;
          for (const f of frames) {
            expect(last - f.out).toBeLessThanOrEqual(maxDrop);
            last = f.out;
            if (keyed && f.out >= 0.3) expect(f.restOp).toBe(0);
            if (!restArrived) expect(f.out + f.restOp).toBeGreaterThanOrEqual(0.2);
            if (f.restOp >= 0.95) restArrived = true;
            if (f.out > 0.01) {
              expect(path.w * f.scale).toBeLessThanOrEqual(f.shapeW + 0.5);
              expect(path.h * f.scale).toBeLessThanOrEqual(f.shapeH + 0.5);
            }
          }
          expect(restArrived).toBe(true);
          expect(frames.findIndex(f => f.out < 0.02)).toBeGreaterThanOrEqual(Math.round(hz / 60 * 3));
        });
      }
    }
  }

  test('arriving content still waits until the shape holds it', () => {
    expect(reveal(0.2, true)).toBe(0);
    expect(reveal(0.75, true)).toBe(1);
    expect(fitIn(200, 28, 370, 52).shown).toBe(0);
    expect(fitIn(333, 47, 370, 52).shown).toBe(1);
    expect(fitIn(370, 52, 370, 52).shown).toBe(1);
  });

  test('arriving content is never cut at its sides once it can be read', () => {
    for (let share = 0.55; share <= 1; share += 0.01) {
      const { scale, shown } = fitIn(640 * share, 466 * share, 640, 466);
      if (shown >= 0.9) expect((640 * scale - 640 * share) / 2).toBeLessThan(8);
    }
  });

  test('a shape released already smaller than its content (drag up) starts its exit unscaled', () => {
    const exitH = 120;
    expect(exitScale(560, 120, 560, Math.min(235, exitH))).toBe(1);
    expect(exitScale(560, 60, 560, Math.min(235, exitH))).toBeCloseTo(0.5, 5);
  });

  test('IslandBar uses these for every surface that grows out of the island', () => {
    expect(bar).toMatch(/import "islandMorph\.mjs" as Morph/);
    expect(bar).toMatch(/function reveal\(v, arriving\) \{ return Morph\.reveal\(v, arriving\); \}/);
    expect(bar).toMatch(/opacity: Morph\.restIn\(Math\.max\(m\.value, win\.keyed \? pv\.value \* 2 : pv\.value, mv\.value, bv\.value, nv\.value, dv\.value\)\)/);
    expect(bar).not.toMatch(/exitOpacity/);
    for (const leave of ['win.exitScale(width, height)', 'win.exitScale(Theme.cardW, win.bannerH)', 'win.exitScale(width, win.peekH)', 'win.exitScale(cardW, win.cardH)'])
      expect(bar).toContain(leave);
    for (const mark of ['onBannerHereChanged: if (!bannerHere) markExit()', 'onPeekHereChanged: if (!peekHere) markExit()', 'onDeviceHereChanged: if (!deviceHere) markExit()'])
      expect(bar).toContain(mark);
  });

  test('a panel on its way out takes no input, and is gone once its fade is past seeing (under 5 %)', () => {
    expect(bar).toMatch(/readonly property bool leaving: !win\.panelHere\n\s+enabled: !leaving/);
    expect(bar).toMatch(/visible: win\.panelHere \|\| opacity > 0\.05\n/);
  });

  test('every surface that grows out of the island takes no input once it is leaving', () => {
    for (const [id, on] of [['glanceLoader', 'win.grown'], ['hoverLoader', 'win.grown && win.hoverFull'],
                            ['alertLoader', 'win.bannerHere'], ['peekLoader', 'win.peekHere'], ['deviceLoader', 'win.deviceHere']])
      expect(body).toContain(`id: ${id}\n        enabled: ${on}\n`);
  });

  test('the rehearsal counts a click target only where Qt would deliver to it (enabled all the way down)', () => {
    const walk = read('../ui/rehearse.qml');
    expect(walk).toContain('on: ctx.on !== false && item.enabled');
    expect(walk).toContain('item instanceof MouseArea && here.on &&');
    expect(walk).toContain('h instanceof TapHandler && h.enabled && here.on &&');
  });

  test('a moment leaving hands over to the clock after handoffMs, not after its own exit', () => {
    expect(rest).toMatch(/Timer \{ id: chromeAfterMoment; interval: Theme\.handoffMs;/);
  });
});

