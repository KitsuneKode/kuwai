import { describe, expect, test } from 'bun:test';
import { readFileSync } from 'node:fs';
import { drawnOn, drawnWith, filmHole, islandLayer, padded, ringAside, voxLayer } from '../../shell/services/stacking.mjs';
import { surface } from "../helpers/surfaces.mjs";

const read = (p) => readFileSync(new URL(`../../shell/${p}`, import.meta.url), 'utf8');

describe('who is drawn where', () => {
  test('a surface showing on a screen is on it until it goes', () => {
    let d = drawnWith({}, 'osd:DP-3', 'DP-3', true);
    expect(drawnOn(d, 'DP-3')).toBe(true);
    expect(drawnOn(d, 'eDP-1')).toBe(false);
    d = drawnWith(d, 'ring', 'DP-3', true);
    d = drawnWith(d, 'osd:DP-3', 'DP-3', false);
    expect(drawnOn(d, 'DP-3')).toBe(true);
    d = drawnWith(d, 'ring', 'DP-3', false);
    expect(drawnOn(d, 'DP-3')).toBe(false);
    expect(d).toEqual({});
  });
  test('a surface moving screens leaves the old one', () => {
    let d = drawnWith({}, 'ring', 'DP-3', true);
    d = drawnWith(d, 'ring', 'eDP-1', true);
    expect(drawnOn(d, 'DP-3')).toBe(false);
    expect(drawnOn(d, 'eDP-1')).toBe(true);
    expect(drawnWith(d, 'ring', 'DP-3', false)).toBe(d);
  });
  test('nothing changes, the same map comes back (no binding churn)', () => {
    const d = drawnWith({}, 'ring', 'DP-3', true);
    expect(drawnWith(d, 'ring', 'DP-3', true)).toBe(d);
    expect(drawnOn(d, '')).toBe(false);
  });
});

describe('the layers: the island over every dictation visual', () => {
  test('a take beside windows: its visuals on Top, the island lifted to Overlay', () => {
    expect(voxLayer(false)).toBe('top');
    expect(islandLayer({ film: false, overFilm: false, vox: true, shelf: false })).toBe('overlay');
  });
  test('at rest the island stays on Top, so a film covers the notch', () => {
    expect(islandLayer({ film: false, overFilm: false, vox: false, shelf: false })).toBe('top');
    expect(islandLayer({ film: true, overFilm: false, vox: false, shelf: false })).toBe('top');
  });
  test('over a fullscreen window the visuals need Overlay and the island keeps its film rules', () => {
    expect(voxLayer(true)).toBe('overlay');
    expect(islandLayer({ film: true, overFilm: false, vox: true, shelf: false })).toBe('top');
    expect(islandLayer({ film: true, overFilm: true, vox: true, shelf: false })).toBe('overlay');
  });
  test('the clipboard shelf grows out of the island: the island stays under it', () => {
    expect(islandLayer({ film: false, overFilm: false, vox: true, shelf: true })).toBe('top');
  });
});

describe('wired in', () => {
  test('the island bar, the ring, the hosted pill and the shelf all report to Island', () => {
    expect(surface("shell/modules/island/IslandBar.qml")).toContain('Stacking.islandLayer({ film: screenFullscreen, overFilm: overFilm, vox: voxBelow');
    const target = read('modules/voxtype/VoxTarget.qml');
    expect(target).toContain('WlrLayershell.layer: Island.voxLayer(slot.modelData)');
    expect(target).toContain('Island.setVoxDrawn("ring"');
    const host = read('modules/voxtype/VoxtypeHost.qml');
    expect(host).toContain('osd.WlrLayershell.layer = Qt.binding(() => Island.voxLayer(scr))');
    expect(host).toContain('osd.osdLayer = Qt.binding(() => Island.voxLayer(scr))');
    expect(host).toContain('Island.setVoxDrawn("osd:"');
    expect(read('modules/clipboard/ClipboardWindow.qml')).toContain('Island.setShelf(n, up)');
  });
  test("the pill's wish is written in order: a burst of island heights never leaves an old one", () => {
    expect(read('modules/voxtype/VoxTarget.qml')).toMatch(/id: wishFile;[^}]*blockWrites: true; atomicWrites: true/);
  });
  test('the edge glow cuts the same gap for the pill as the ring', () => {
    expect(read('modules/voxtype/VoxTarget.qml')).toContain('hole: root.pillHole');
    expect(read('shaders/voxedge.frag')).toContain('vec4 hole;');
  });
});

describe('over a fullscreen window the ring and the island share Overlay: the ring cuts the island out', () => {
  test('the hole is the island frame, centred, from the top of the screen to its bottom edge', () => {
    expect(filmHole(true, 1920, 488, 84)).toEqual({ x: 716, y: 0, w: 488, h: 84 });
  });
  test('no hole when the island is under the film, or not drawn', () => {
    expect(filmHole(false, 1920, 488, 84)).toBe(null);
    expect(filmHole(true, 1920, 0, 84)).toBe(null);
    expect(filmHole(true, 1920, 488, 0)).toBe(null);
  });
  test('the ring keeps the same clearance round the island as round the pill', () => {
    expect(padded({ x: 716, y: 0, w: 488, h: 84 }, 8)).toEqual({ x: 708, y: -8, w: 504, h: 100 });
    expect(padded(null, 8)).toBe(null);
    expect(padded({ x: 0, y: 0, w: 0, h: 10 }, 8)).toBe(null);
  });
  test('the ring steps aside for a panel or the notification centre on its screen', () => {
    expect(ringAside({ panel: true, center: false })).toBe(true);
    expect(ringAside({ panel: false, center: true })).toBe(true);
    expect(ringAside({ panel: false, center: false })).toBe(false);
  });
  test('wired in: the bar publishes its hole, the ring and the edge glow cut it', () => {
    expect(surface("shell/modules/island/IslandBar.qml")).toContain('Stacking.filmHole(overFilm && voxBelow && frame.visible');
    expect(surface("shell/modules/island/IslandBar.qml")).toContain('Island.setFilmHole(screenName, filmHole)');
    const target = read('modules/voxtype/VoxTarget.qml');
    expect(target).toContain('Stacking.padded(Island.filmHoles[box.monitor], Theme.s2)');
    expect(target).toContain('property vector4d hole2: root.islandHole');
    expect(target).toContain('hole2: root.islandHole');
    expect(target).toContain('Notifs.centerOpen && !Island.hostsCenter && Notifs.centerScreen === screenName');
    expect(read('modules/voxtype/VoxEdgeGlow.qml')).toContain('property vector4d hole2: edge.hole2');
    expect(read('shaders/voxring.frag')).toContain('vec4 hole2;');
    expect(read('shaders/voxedge.frag')).toContain('vec4 hole2;');
  });
});
