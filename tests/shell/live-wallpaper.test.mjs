import { expect, test } from 'bun:test';
import { readFileSync } from 'node:fs';
import { functions } from '../helpers/qml.mjs';

const read = p => readFileSync(new URL('../../' + p, import.meta.url), 'utf8');

function saver() {
  const scope = {
    screensOff: false,
    outputOff: {},
    dpmsProbe: { running: false, again: false },
  };
  return functions('shell/services/Saver.qml', ['isOutputOff', 'applyMonitors', 'handleHyprEvent', 'probeDpms'], scope);
}

test('compositor dpmsStatus drives per-output and all-screens off state', () => {
  const s = saver();
  expect(s.applyMonitors(JSON.stringify([
    { name: 'eDP-1', dpmsStatus: true, disabled: false },
    { name: 'DP-3', dpmsStatus: false, disabled: false },
  ]))).toBe(true);
  expect(s.screensOff).toBe(false);
  expect(s.isOutputOff('eDP-1')).toBe(false);
  expect(s.isOutputOff('DP-3')).toBe(true);

  expect(s.applyMonitors(JSON.stringify([
    { name: 'eDP-1', dpmsStatus: false, disabled: false },
    { name: 'DP-3', dpmsStatus: false, disabled: false },
  ]))).toBe(true);
  expect(s.screensOff).toBe(true);
  expect(s.isOutputOff('eDP-1')).toBe(true);
  expect(s.isOutputOff('DP-3')).toBe(true);

  expect(s.applyMonitors(JSON.stringify([
    { name: 'eDP-1', dpmsStatus: true, disabled: false },
    { name: 'DP-3', dpmsStatus: true, disabled: false },
  ]))).toBe(true);
  expect(s.screensOff).toBe(false);
  expect(s.isOutputOff('DP-3')).toBe(false);
});

test('Hyprland dpms and monitor events update output state and trigger compositor probe', () => {
  const s = saver();
  s.handleHyprEvent('dpms', 'DP-3,0');
  expect(s.isOutputOff('DP-3')).toBe(true);
  expect(s.dpmsProbe.running).toBe(true);
  s.handleHyprEvent('monitoraddedv2', '2,DP-3,desc');
  expect(s.dpmsProbe.again).toBe(true);
  s.dpmsProbe.running = false;
  s.dpmsProbe.again = false;
  s.handleHyprEvent('dpms', 'DP-3,1');
  expect(s.isOutputOff('DP-3')).toBe(false);
  expect(s.dpmsProbe.running).toBe(true);
});

test('Idle dispatches DPMS and queries the compositor instead of guessing Saver.screensOff', () => {
  const idle = read('shell/services/Idle.qml');
  expect(idle).not.toMatch(/Saver\.screensOff\s*=\s*off/);
  expect(idle).toMatch(/Saver\.probeDpms\(\)/);
});

function liveSlot(overrides = {}) {
  const qml = read('shell/modules/wallpaper/LiveWallpaper.qml');
  const showExpr = qml.match(/readonly property bool showStill: (.*)/)[1];
  const wantExpr = qml.match(/readonly property string want: (.*)/)[1];
  const rootProps = { video: '/loop.mp4', viaMpv: true, obscured: false, batteryOk: true, ...overrides.root };
  const slotObj = {
    modelData: { name: 'DP-3' },
    video: rootProps.video,
    hasVideo: !!rootProps.video,
    slotObscured: false,
    shouldPlay: true,
    released: false,
    sent: 'play /loop.mp4',
    frozenPath: '',
    ...overrides.slot,
  };
  const scope = {
    ...rootProps,
    hasVideo: slotObj.hasVideo,
    root: rootProps,
    LiveWallState: { ready: true, viaMpv: rootProps.viaMpv, ...overrides.LiveWallState },
    WallFx: { liveHeld: false, ...overrides.WallFx },
    ctl: { video: '/loop.mp4', running: false, again: false, wanted: '', command: [], ...overrides.ctl },
    slot: slotObj,
  };
  scope.shouldPlay = scope.slot.shouldPlay;
  scope.frozenPath = scope.slot.frozenPath;
  scope.slot.want = new Function('s', `with(s){return ${wantExpr}}`)(scope);
  scope.slot.showStill = new Function('s', `with(s){return ${showExpr}}`)(scope);
  functions('shell/modules/wallpaper/LiveWallpaper.qml', ['parseFrozen'], scope);
  return scope;
}

test('a paused or cover-released live wallpaper shows its frozen frame until playback resumes', () => {
  const playing = liveSlot({ slot: { frozenPath: '/run/frozen-DP-3.jpg', shouldPlay: true, released: false, sent: 'play /loop.mp4' } });
  expect(playing.slot.want).toBe('play');
  expect(playing.slot.showStill).toBe(false);

  const paused = liveSlot({ slot: { frozenPath: '/run/frozen-DP-3.jpg', shouldPlay: false, released: false, sent: 'pause /loop.mp4' } });
  expect(paused.slot.want).toBe('pause');
  expect(paused.slot.showStill).toBe(true);

  const released = liveSlot({ slot: { frozenPath: '/run/frozen-DP-3.jpg', shouldPlay: false, released: true, sent: 'stop' } });
  expect(released.slot.want).toBe('stop');
  expect(released.slot.showStill).toBe(true);

  const resuming = liveSlot({ slot: { frozenPath: '/run/frozen-DP-3.jpg', shouldPlay: true, released: false, sent: 'stop' } });
  expect(resuming.slot.want).toBe('play');
  expect(resuming.slot.showStill).toBe(true);

  const obscured = liveSlot({ slot: { frozenPath: '/run/frozen-DP-3.jpg', slotObscured: true, shouldPlay: false, released: true, sent: 'stop' } });
  expect(obscured.slot.showStill).toBe(false);
});

test('parseFrozen records only the matching screen for the current video', () => {
  const s = liveSlot();
  s.parseFrozen('eDP-1 /run/frozen-eDP-1.jpg\nDP-3 /run/frozen-DP-3.jpg\n');
  expect(s.slot.frozenPath).toBe('/run/frozen-DP-3.jpg');

  const stale = liveSlot({ root: { video: '/new.mp4' }, ctl: { video: '/old.mp4' } });
  stale.parseFrozen('DP-3 /run/frozen-DP-3.jpg\n');
  expect(stale.slot.frozenPath).toBe('');
});

test('interactive pond pauses over stdin when covered instead of respawning on workspace switch', () => {
  const qml = read('shell/modules/wallpaper/LiveWallpaper.qml');
  expect(qml).toMatch(/readonly property bool pondWanted:/);
  expect(qml).toMatch(/readonly property bool pondPaused: covered/);
  expect(qml).toMatch(/readonly property bool wantInteractive: pondWanted && \(pondStarted \|\| !pondPaused\)/);
  expect(qml).toMatch(/stdinEnabled: true/);
  expect(qml).toMatch(/pondProc\.write\(pondPaused \? "pause\\n" : "resume\\n"\)/);
});

test('interactive pond deep-cover sleep gates on still readiness, avoids uncover-before-exit crash backoff, and backs off on genuine crash', () => {
  const qml = read('shell/modules/wallpaper/LiveWallpaper.qml');
  const stillExpr = qml.match(/id: pondStillLoader\s+active: (.*)/)[1];
  const wantExpr = qml.match(/readonly property bool wantInteractive: (.*)/)[1];
  const makePond = (overrides = {}) => {
    const queued = [];
    let retryStarts = 0;
    let sleepStopStarts = 0;
    let sleepStopStops = 0;
    const scope = {
      interactive: true,
      slotObscured: false,
      pondWanted: true,
      pondPaused: true,
      pondStarted: true,
      pondReady: true,
      pondSleeping: false,
      pondStopping: false,
      pondStillReady: false,
      interactiveFailed: false,
      wantInteractive: true,
      pondProc: { running: true },
      pondRetry: { restart() { retryStarts++; } },
      pondSleepStop: { restart() { sleepStopStarts++; }, stop() { sleepStopStops++; } },
      Qt: { callLater(fn) { queued.push(fn); } },
      ...overrides,
    };
    scope.slot = scope;
    const fns = functions('shell/modules/wallpaper/LiveWallpaper.qml', ['beginPondSleep', 'finishPondSleep', 'handlePondExited'], scope);
    return {
      scope,
      fns,
      queued,
      counts: () => ({ retryStarts, sleepStopStarts, sleepStopStops }),
      evalBindings: () => {
        const s = { ...scope, slot: scope };
        const wantInteractive = new Function('s', `with(s){return ${wantExpr}}`)(s);
        s.slot = { ...scope, wantInteractive };
        const stillActive = new Function('s', `with(s){return ${stillExpr}}`)(s);
        return { wantInteractive, stillActive };
      },
    };
  };

  const p1 = makePond();
  expect(p1.evalBindings()).toEqual({ wantInteractive: true, stillActive: false });
  p1.fns.beginPondSleep();
  expect(p1.scope.pondSleeping).toBe(true);
  expect(p1.scope.pondStopping).toBe(false);
  expect(p1.counts().sleepStopStarts).toBe(1);
  expect(p1.evalBindings()).toEqual({ wantInteractive: true, stillActive: true });

  p1.scope.pondStillReady = true;
  p1.fns.finishPondSleep();
  expect(p1.scope.pondStopping).toBe(true);
  expect(p1.scope.pondStarted).toBe(false);
  expect(p1.scope.pondReady).toBe(false);
  expect(p1.evalBindings()).toEqual({ wantInteractive: false, stillActive: true });

  p1.scope.pondPaused = false;
  p1.scope.wantInteractive = true;
  p1.scope.pondProc.running = false;
  p1.fns.handlePondExited();
  expect(p1.scope.interactiveFailed).toBe(false);
  expect(p1.counts().retryStarts).toBe(0);
  expect(p1.queued.length).toBe(1);
  p1.queued[0]();
  expect(p1.scope.pondProc.running).toBe(true);

  const p2 = makePond({ pondPaused: false, pondStopping: false, wantInteractive: true });
  p2.scope.pondProc.running = false;
  p2.fns.handlePondExited();
  expect(p2.scope.interactiveFailed).toBe(true);
  expect(p2.scope.pondStarted).toBe(false);
  expect(p2.counts().retryStarts).toBe(1);
});
