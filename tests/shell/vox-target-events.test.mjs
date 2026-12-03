import { describe, expect, test } from 'bun:test';
import { readFileSync } from 'node:fs';
import * as VoxRing from '../../shell/modules/voxtype/voxRing.mjs';

const read = p => readFileSync(new URL('../../shell/' + p, import.meta.url), 'utf8');

describe('the take window is followed through Hyprland events, not hyprctl', () => {
  const target = read('modules/voxtype/VoxTarget.qml');
  test('no hyprctl and no process in VoxTarget', () => {
    expect(target).not.toMatch(/hyprctl/);
    expect(target).not.toMatch(/\bProcess\s*\{/);
  });
  test('a move asks Hyprland over its socket, and reads the windows and screens it already has', () => {
    expect(target).toContain('Hyprland.refreshToplevels();');
    expect(target).toContain('Hyprland.refreshMonitors();');
    expect(target).toContain('read(address, VoxRing.ipcObjects(Hyprland.toplevels.values), VoxRing.ipcObjects(Hyprland.monitors.values));');
    expect(target).toContain('function onLastIpcObjectChanged() { settleRead.restart(); }');
  });
  test('nothing listens while no take is on', () => {
    expect(target).toMatch(/target: Hyprland\n\s*enabled: root\.on/);
    expect(target).toMatch(/target: root\.targetTop\n\s*enabled: root\.on/);
    expect(target).toContain('if (!on || !address) return;');
  });
  test('rounding and border come from Theme, read once per config load', () => {
    expect(target).toContain('readonly property int border: Theme.hyprBorder');
    expect(target).toContain('readonly property int rounding: Theme.hyprRounding');
    const theme = read('config/Theme.qml');
    expect(theme).toContain('hyprctl getoption decoration:rounding -j');
    expect(theme).toContain('hyprctl getoption general:border_size -j');
    expect(theme).toContain('if (event.name === "configreloaded" && !stillProbe.running) stillProbe.running = true;');
  });
});

describe('ipcObjects', () => {
  test('keeps only what Hyprland has reported', () => {
    const a = { address: '0xa' }, m = { name: 'DP-3' };
    expect(VoxRing.ipcObjects([{ lastIpcObject: a }, { lastIpcObject: undefined }, null, { lastIpcObject: m }])).toEqual([a, m]);
    expect(VoxRing.ipcObjects(null)).toEqual([]);
    expect(VoxRing.ipcObjects([{ lastIpcObject: 'x' }])).toEqual([]);
  });
  test('places the ring from them as it did from hyprctl', () => {
    const clients = VoxRing.ipcObjects([{ lastIpcObject: { address: '0xa', monitor: 0, mapped: true, hidden: false, at: [100, 100], size: [800, 600], fullscreen: 0, focusHistoryID: 0, workspace: { name: '1' } } }]);
    const monitors = VoxRing.ipcObjects([{ lastIpcObject: { id: 0, name: 'DP-3', x: 0, y: 0, width: 2560, height: 1440, scale: 1, reserved: [0, 0, 0, 0], activeWorkspace: { name: '1' } } }]);
    const box = VoxRing.place('0xa', clients, monitors, { border: 2, gap: 3, stroke: 3, rounding: 18 });
    expect(box && box.monitor).toBe('DP-3');
    expect(box && box.inside).toBe(false);
  });
});
