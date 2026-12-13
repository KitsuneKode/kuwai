import { expect, test } from 'bun:test';
import { functions } from '../helpers/qml.mjs';
import * as DayNight from '../../shell/services/wallDayNight.mjs';

function controller() {
  const played = [], commands = [];
  const fx = functions('shell/services/WallFx.qml', [
    'onSunSchedule', 'onDayNightReady', 'applyVariantResult', 'finishSunApply',
  ], {
    DayNight,
    Settings: { wallDayNight: true },
    Hyde: { present: false },
    Paths: { bin: '/bin' },
    Quickshell: { execDetached(command) { commands.push(command); } },
    sunBlocked: false, phase: '', queued: null, lastBoundary: '',
    pendingSun: null, preparedSun: null, sunComplete: false,
    sunApply: { running: false, set command(value) { commands.push(value); } },
    variantProc: { running: false },
    play(path, start, live, outputs, guard) { played.push({ path, start, outputs, guard }); },
  });
  const schedule = (phase, date) => fx.onSunSchedule(JSON.stringify({ phase, boundary: date + ':' + phase }));
  return { fx, played, commands, schedule };
}

test('a failed lookup retries on the next tick, not immediately', () => {
  const { fx, schedule } = controller();
  schedule('day', '2026-11-28');
  for (const text of ['', 'null', '{}', '{"path":"","outputs":[]}']) {
    fx.variantProc.running = false;
    fx.applyVariantResult(text, fx.lastBoundary);
    fx.onDayNightReady();
    expect(fx.variantProc.running).toBe(false);
    schedule('day', '2026-11-28');
    expect(fx.variantProc.running).toBe(true);
  }
});

test('each successful boundary is requested once, including the first observation', () => {
  const { fx, played, schedule } = controller();
  fx.Settings.wallDayNight = false;
  schedule('day', '2026-11-28');
  expect(fx.variantProc.running).toBe(false);
  fx.Settings.wallDayNight = true;
  schedule('day', '2026-11-28');
  expect(fx.variantProc.command.slice(-5)).toEqual(['variant', 'day', '--fetch', '--boundary', '2026-11-28:day']);
  fx.variantProc.running = false;
  fx.applyVariantResult(JSON.stringify({ path: '/w/sunrise.jpg', outputs: ['DP-3'] }), fx.lastBoundary);
  fx.onDayNightReady();
  expect(played[0].outputs).toEqual(['DP-3']);
  played[0].start();
  fx.sunApply.running = false;
  fx.finishSunApply(0, fx.sunApply.boundary);
  schedule('day', '2026-11-28');
  expect(fx.variantProc.running).toBe(false);
  schedule('night', '2026-11-28');
  expect(fx.variantProc.command.slice(-5)).toEqual(['variant', 'night', '--fetch', '--boundary', '2026-11-28:night']);
});

test('HyDE waits for apply, retries failure and ignores obsolete completion', () => {
  const { fx, schedule, commands } = controller();
  fx.Hyde.present = true;
  const tick = () => schedule('day', '2026-11-28');
  for (let i = 0; i < 2; ++i) {
    tick();
    expect(fx.variantProc.running).toBe(true);
    fx.variantProc.running = false;
    fx.applyVariantResult('{"outputs":[],"perOutput":{"DP-3":"a"}}', fx.lastBoundary);
    fx.onDayNightReady();
    expect(commands[i]).toContain('--wait');
    tick();
    expect(fx.variantProc.running).toBe(false);
    if (i) schedule('night', '2026-11-28');
    fx.sunApply.running = false;
    fx.finishSunApply(i ? 0 : 1, fx.sunApply.boundary);
    fx.onDayNightReady();
  }
  expect(fx.variantProc.boundary).toBe('2026-11-28:night');
  expect(fx.sunComplete).toBe(false);
});

test('busy and blocked states defer the latest boundary and guard the handoff', () => {
  const { fx, commands, played, schedule } = controller();
  fx.phase = 'revealing';
  schedule('night', '2026-11-28');
  expect(fx.variantProc.running).toBe(false);
  fx.sunBlocked = true;
  fx.phase = '';
  schedule('day', '2026-11-29');
  fx.onDayNightReady();
  expect(fx.variantProc.running).toBe(false);
  fx.sunBlocked = false;
  fx.onDayNightReady();
  expect(fx.variantProc.boundary).toBe('2026-11-29:day');
  fx.variantProc.running = false;
  fx.applyVariantResult(JSON.stringify({ path: '/w/sunrise.jpg', outputs: ['DP-3'] }), fx.lastBoundary);
  fx.onDayNightReady();
  expect(played).toHaveLength(1);
  fx.sunBlocked = true;
  expect(played[0].guard()).toBe(false);
  fx.onDayNightReady();
  expect(played).toHaveLength(1);
  fx.sunBlocked = false;
  fx.onDayNightReady();
  expect(played).toHaveLength(2);
  expect(played[1].guard()).toBe(true);
  played[1].start();
  expect(commands[0].slice(-4)).toEqual(['apply-variant', '/w/sunrise.jpg', '--boundary', '2026-11-29:day']);
});

test('a boundary with per-screen pairs plays the shared picture and lets the helper set the rest', () => {
  const { fx, played, commands, schedule } = controller();
  schedule('night', '2026-12-09');
  fx.variantProc.running = false;
  fx.applyVariantResult(JSON.stringify({
    path: '/w/dusk.jpg', outputs: ['eDP-1'], perOutput: { 'DP-3': '/w/acer-night.jpg', 'eDP-1': '/w/dusk.jpg' },
  }), fx.lastBoundary);
  fx.onDayNightReady();
  expect(played[0].path).toBe('/w/dusk.jpg');
  expect(played[0].outputs).toEqual(['eDP-1']);
  played[0].start();
  expect(commands[0].slice(-4)).toEqual(['apply-variant', '/w/dusk.jpg', '--boundary', '2026-12-09:night']);
});

test('only per-screen pairs, no shared picture: the helper applies them without a transition', () => {
  const { fx, played, commands, schedule } = controller();
  schedule('day', '2026-12-10');
  fx.variantProc.running = false;
  fx.applyVariantResult(JSON.stringify({ path: '', outputs: [], perOutput: { 'DP-3': '/w/acer-day.jpg' } }), fx.lastBoundary);
  fx.onDayNightReady();
  expect(played).toHaveLength(0);
  expect(commands[0].slice(-4)).toEqual(['apply-variant', '', '--boundary', '2026-12-10:day']);
  fx.applyVariantResult(JSON.stringify({ path: '', outputs: [], perOutput: {} }), fx.lastBoundary);
  expect(fx.preparedSun).toBe(null);
});
