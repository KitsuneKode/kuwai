import { describe, expect, test } from 'bun:test';
import { readFileSync } from 'node:fs';
import { MODES, pick, revealMs, shaderEased, sweepAngle } from '../../shell/services/wallTransition.mjs';
import { surface } from "../helpers/surfaces.mjs";

const read = p => readFileSync(new URL('../../' + p, import.meta.url), 'utf8');
const fx = read('shell/services/WallFx.qml');
const schema = JSON.parse(read('shell/config/settings-schema.json'));
const settings = surface('shell/modules/island/SettingsPanel.qml');
const themePanel = surface('shell/modules/island/ThemePanel.qml');

describe('which transition a change plays', () => {
  test('auto: a theme plays the reeds, a wallpaper the light sweep', () => {
    expect(pick('auto', 'theme', false)).toBe('fluted');
    expect(pick('auto', 'wallpaper', false)).toBe('sweep');
    expect(pick('auto', 'theme', true)).toBe('fluted');
  });

  test('auto: a wallpaper whose subject map is ready plays its subject', () => {
    expect(pick('auto', 'wallpaper', true)).toBe('subject');
  });

  test('an explicit choice always wins', () => {
    for (const mode of MODES) {
      expect(pick(mode, 'theme', true)).toBe(mode);
      expect(pick(mode, 'wallpaper', false)).toBe(mode);
    }
  });

  test('every mode the settings offer is in the schema and the picker', () => {
    const entry = schema.settings ? schema.settings.find(s => s.key === 'wallTransition') : JSON.stringify(schema);
    const text = JSON.stringify(entry);
    for (const mode of ['sweep', 'fluted']) {
      expect(text).toContain(`"${mode}"`);
      expect(settings).toContain(`{ id: "${mode}", label:`);
    }
  });
});

describe('the sweep follows the sun', () => {
  test('from the left in the morning, from the notch at noon, from the right at dusk', () => {
    expect(Math.cos(sweepAngle(7))).toBeGreaterThan(0.5);
    expect(Math.abs(sweepAngle(12) - Math.PI / 2)).toBeLessThan(1e-9);
    expect(Math.cos(sweepAngle(17))).toBeLessThan(-0.5);
    expect(Math.sin(sweepAngle(3))).toBeGreaterThan(0);
    expect(sweepAngle(2)).toBe(sweepAngle(5));
    expect(sweepAngle(20)).toBe(sweepAngle(23));
  });
});

describe('timing', () => {
  const ms = { glass: 1100, cut: 1400, sweep: 1000, fluted: 1200 };
  test('each mode runs its own token, the shader-eased ones linearly', () => {
    expect(revealMs('glass', ms)).toBe(1100);
    expect(revealMs('shards', ms)).toBe(1400);
    expect(revealMs('subject', ms)).toBe(1400);
    expect(revealMs('sweep', ms)).toBe(1000);
    expect(revealMs('fluted', ms)).toBe(1200);
    expect(shaderEased('sweep')).toBe(true);
    expect(shaderEased('fluted')).toBe(true);
    expect(shaderEased('shards')).toBe(false);
  });
});

describe('WallFx wiring', () => {
  test('sweep and fluted each have a layer that shows only while they play', () => {
    expect(fx).toContain('fragmentShader: Qt.resolvedUrl("../shaders/wall_sweep.frag.qsb")');
    expect(fx).toContain('fragmentShader: Qt.resolvedUrl("../shaders/wall_fluted.frag.qsb")');
    expect(fx).toMatch(/visible: w\.playing && root\.mode === "sweep"/);
    expect(fx).toMatch(/visible: w\.playing && root\.mode === "fluted"/);
    expect(fx).toMatch(/visible: w\.playing && !WallMode\.shaderEased\(root\.mode\)/);
  });

  test('the pictures carry mip levels for the frost', () => {
    expect((fx.match(/mipmap: true/g) || []).length).toBeGreaterThanOrEqual(2);
  });

  test('a queued change keeps its kind, and a theme apply says it is one', () => {
    expect(fx).toMatch(/why: why \|\| ""/);
    expect(fx).toMatch(/root\.play\(q\.path, q\.start, q\.live, q\.targets, q\.guard, q\.why\)/);
    expect(themePanel).toMatch(/WallFx\.play\([^\n]*"theme"\);/);
  });

  test('reduced motion still skips the layer entirely', () => {
    expect(fx).toMatch(/mapLookup\.running \|\| Theme\.reduceMotion\) \{ if \(start\) start\(\); return; \}/);
  });
});

describe('the new shaders', () => {
  for (const name of ['wall_sweep', 'wall_fluted']) {
    const src = read(`shell/shaders/${name}.frag`);
    test(`${name} binds like wallreveal and is exact at both ends`, () => {
      expect(src).toMatch(/layout\(binding = 1\) uniform sampler2D before;/);
      expect(src).toMatch(/layout\(binding = 2\) uniform sampler2D after;/);
      expect(src).toMatch(/vec4 cropA;\n\s+vec4 cropB;/);
      expect(src).toContain('float env = max(0.0, sin(PI * t));');
      expect(src).not.toMatch(/\/\/|\/\*/);
    });
  }
});
