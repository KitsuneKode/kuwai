import { expect, test } from 'bun:test';
import { existsSync, readFileSync } from 'node:fs';
import { DRAWN, cards, cost, isDrawnOn, stepOf, toClear } from '../../shell/services/drawnWalls.mjs';
import { functions } from '../helpers/qml.mjs';

const file = p => new URL('../../' + p, import.meta.url);
const read = p => readFileSync(file(p), 'utf8');

test('every drawn wallpaper has its shader, a still preview and a line about it', () => {
  expect(DRAWN.map(w => w.name)).toEqual(['Rain', 'Tide']);
  for (const card of cards('/shell/assets/livewall')) {
    expect(card.path).toBe('');
    expect(card.about.length).toBeGreaterThan(20);
    expect(card.thumb).toBe('/shell/assets/livewall/' + card.drawn + '.jpg');
    expect(existsSync(file('shell/assets/livewall/' + card.drawn + '.jpg'))).toBe(true);
    expect(existsSync(file('shell/shaders/wall_' + card.drawn + '.frag.qsb'))).toBe(true);
  }
});

test('the cost is said for battery off, battery allowed and Reduce Motion', () => {
  expect(cost(false, false)).toContain('Stops behind windows, on battery and on the lock screen');
  expect(cost(true, false)).toContain('also on battery');
  expect(cost(true, false)).not.toContain('Stops behind windows, on battery');
  expect(cost(false, true)).toBe('It stays still because Reduce Motion is on.');
});

test('a card is in use only for its own drawing', () => {
  expect(isDrawnOn({ mode: 'shader', path: 'rain' }, 'rain')).toBe(true);
  expect(isDrawnOn({ mode: 'shader', path: 'tide' }, 'rain')).toBe(false);
  expect(isDrawnOn({ mode: 'video', path: 'rain' }, 'rain')).toBe(false);
  expect(isDrawnOn(undefined, 'rain')).toBe(false);
});

test('a new picture ends a video and leaves rain on the screens that have it', () => {
  const on = { 'eDP-1': { mode: 'shader', path: 'rain' }, 'DP-3': { mode: 'video', path: '/a.mp4' } };
  expect(toClear(['eDP-1', 'DP-3'], name => on[name])).toEqual(['DP-3']);
});

test('turning a drawn wallpaper off never asks for a shader without a name', () => {
  const layer = read('shell/modules/wallpaper/LiveWallpaper.qml');
  expect(layer).toContain('shaderWin.drawn === "" ? "" : Qt.resolvedUrl("../../shaders/wall_" + shaderWin.drawn + ".frag.qsb")');
  const slot = { shaderName: 'tide' };
  const win = functions('shell/modules/wallpaper/LiveWallpaper.qml', ['keepName'], { slot, drawn: '' });
  win.keepName();
  expect(win.drawn).toBe('tide');
  slot.shaderName = '';
  win.keepName();
  expect(win.drawn).toBe('tide');
  slot.shaderName = 'rain';
  win.keepName();
  expect(win.drawn).toBe('rain');
});

test('rain takes twenty steps a second and the slow sea fifteen', () => {
  expect(DRAWN.map(w => Math.round(1000 / stepOf(w.drawn)))).toEqual([20, 15]);
  expect(stepOf('')).toBe(stepOf('rain'));
});

test('a drawn wallpaper sends one solid frame a step and never a blank one', () => {
  const layer = read('shell/modules/wallpaper/LiveWallpaper.qml');
  const win = layer.slice(layer.indexOf('id: shaderWin'));
  expect(win).toContain('interval: Drawn.stepOf(shaderWin.drawn)');
  expect(win).toContain('surfaceFormat { opaque: true }');
  expect(win).toContain('visible: hasStill');
  expect(win).toContain('retainWhileLoading: true');
  expect(win).not.toContain('ShaderEffectSource');
  expect(win).not.toContain('shaderStill.source = ""');
});
