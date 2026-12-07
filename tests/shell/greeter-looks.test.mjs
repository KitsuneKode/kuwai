import { describe, expect, test } from 'bun:test';
import { readFileSync } from 'node:fs';
import { LOOKS, coverCrop, frost, look, nextSlot } from '../../shell/modules/lock/greeterLook.mjs';

const read = p => readFileSync(new URL('../../' + p, import.meta.url), 'utf8');
const view = read('shell/modules/lock/GreeterView.qml');
const greeter = read('shell/greeter.qml');
const scenes = JSON.parse(read('tests/ui/scenes.json')).scenes;

describe('the login look', () => {
  test('breath unless caustic is asked for', () => {
    expect(look(undefined)).toBe('breath');
    expect(look('')).toBe('breath');
    expect(look('portal')).toBe('breath');
    expect(look(' Caustic ')).toBe('caustic');
    expect(LOOKS).toEqual(['breath', 'caustic']);
  });

  test('the frost is light at rest and whole while asking', () => {
    expect(frost(0.4, 0)).toBeCloseTo(0.4, 9);
    expect(frost(0.4, 1)).toBe(1);
    expect(frost(0.4, 1.2)).toBe(1);
    expect(frost(0.4, -0.1)).toBeCloseTo(0.4, 9);
  });

  test('keystrokes take the four ripple slots in turn', () => {
    let slot = 3;
    const seen = [];
    for (let i = 0; i < 6; i++) { slot = nextSlot(slot); seen.push(slot); }
    expect(seen).toEqual([0, 1, 2, 3, 0, 1]);
  });

  test('a picture is cropped centred the way it fills the screen', () => {
    expect(coverCrop(1920, 1080, 1920, 1080)).toEqual({ x: 0, y: 0, z: 1, w: 1 });
    const wide = coverCrop(3840, 1080, 1920, 1080);
    expect(wide.z).toBeCloseTo(0.5, 9);
    expect(wide.x).toBeCloseTo(0.25, 9);
    const tall = coverCrop(1080, 1920, 1920, 1080);
    expect(tall.y + tall.w / 2).toBeCloseTo(0.5, 9);
    expect(coverCrop(0, 0, 1920, 1080)).toEqual({ x: 0, y: 0, z: 1, w: 1 });
  });
});

describe('GreeterView wiring', () => {
  test('breath draws the picture and the login evaporation; the round portal is gone', () => {
    expect((view.match(/greeter_breath\.frag\.qsb/g) || []).length).toBe(2);
    expect(view).not.toContain('portal.frag.qsb');
    expect(view).not.toContain('MultiEffect');
    expect(view).toMatch(/property real mode: 1\n\s+property real motion: view\.move/);
  });

  test('caustic is an option beside it, half-res, resting after a minute alone', () => {
    expect(view).toContain('greeter_caustic.frag.qsb');
    expect(view).toMatch(/visible: view\.caustic && breath\.visible/);
    expect(view).toMatch(/id: veil\n\s+width: Math\.ceil\(parent\.width \/ 2\)\n\s+height: Math\.ceil\(parent\.height \/ 2\)\n\s+scale: 2/);
    expect(view).not.toMatch(/layer\.textureSize/);
    expect(view).toMatch(/running: veil\.visible && view\.awake && !view\.preview && !Theme\.reduceMotion/);
    expect(view).toMatch(/interval: Theme\.greetCausticIdleMs/);
    expect(view).toMatch(/Keys\.onPressed: e => \{ view\.wake\(\);/);
    expect(greeter).toMatch(/readonly property string look: Quickshell\.env\("KUWAI_GREETER_LOOK"\) \|\| "breath"/);
  });

  test('ripples only run on a real key, never in a preview or under reduced motion', () => {
    expect(view).toMatch(/function ripple\(\) \{\n\s+if \(preview \|\| Theme\.reduceMotion\) return;/);
    expect(view).toMatch(/view\.ripple\(\); \} \}/);
    for (const id of ['rippleA', 'rippleB', 'rippleC', 'rippleD'])
      expect(view).toMatch(new RegExp(`NumberAnimation \\{ id: ${id}; target: view; property: "age\\d"; to: 1; duration: Theme\\.greetRippleMs`));
  });

  test('the rehearsal pictures the caustic look at rest and asking', () => {
    const ids = scenes.map(s => s.id);
    expect(ids).toContain('greeter/caustic');
    expect(ids).toContain('greeter/caustic-asking');
  });
});

describe('the greeter shaders', () => {
  const breath = read('shell/shaders/greeter_breath.frag');
  const caustic = read('shell/shaders/greeter_caustic.frag');
  test('breath takes the ripple ages as one vec4 and has no comments', () => {
    expect(breath).toMatch(/vec4 keyAge;/);
    expect(breath).toMatch(/uniform sampler2D sharp;/);
    expect(breath).toMatch(/uniform sampler2D soft;/);
    expect(breath).not.toMatch(/\/\/|\/\*/);
  });

  test('caustic focuses light by the inverse Jacobian of four waves', () => {
    expect((caustic.match(/h \+?= wave\(/g) || []).length).toBe(4);
    expect(caustic).toMatch(/float det = jxx \* jyy - jxy \* jxy;/);
    expect(caustic).not.toMatch(/\/\/|\/\*/);
  });
});
