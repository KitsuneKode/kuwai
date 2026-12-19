import { expect, test } from 'bun:test';
import { readFileSync } from 'node:fs';
import { functions } from '../helpers/qml.mjs';
import * as Hold from '../../shell/services/mediaHold.mjs';

const read = p => readFileSync(new URL('../../' + p, import.meta.url), 'utf8');

function saver() {
  const scope = {
    screensOff: false,
    outputOff: {},
    blankedOutputs: {},
    dpmsProbe: { running: false, again: false },
    Hold,
    mediaKeyAt: 0,
    mediaKeys: 0,
    mediaKey() { this.mediaKeys++; },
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

test('blanked outputs pause live wallpaper and shaders only on the blanked screen', () => {
  const s = saver();
  s.blankedOutputs = { 'eDP-1': true };
  expect(s.isOutputOff('eDP-1')).toBe(true);
  expect(s.isOutputOff('DP-3')).toBe(false);
  s.blankedOutputs = {};
  expect(s.isOutputOff('eDP-1')).toBe(false);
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

test('the media binds\' event is noted and announced, and changes nothing else', () => {
  const s = saver();
  s.handleHyprEvent('custom', 'kuwai-media');
  expect(s.mediaKeyAt).toBeGreaterThan(0);
  expect(s.mediaKeys).toBe(1);
  expect(s.dpmsProbe.running).toBe(false);
  s.handleHyprEvent('custom', 'reaperkey:Super + Q');
  expect(s.mediaKeys).toBe(1);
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

test('interactive pond takes its frame rate from Settings.pondFps at start and when it changes', () => {
  const qml = read('shell/modules/wallpaper/LiveWallpaper.qml');
  expect(qml).toMatch(/readonly property int pondFps: Settings\.pondFps/);
  expect(qml).toMatch(/onPondFpsChanged: if \(pondProc\.running\) pondProc\.write\("fps " \+ pondFps \+ "\\n"\)/);
  expect(qml).toMatch(/onStarted: \{[^}]*write\("fps " \+ slot\.pondFps \+ "\\n"\)/);
  const schema = JSON.parse(read('shell/config/settings-schema.json'));
  const entry = schema.settings.find(e => e.key === 'pondFps');
  expect(entry.default).toBe(30);
  expect(entry.enum).toEqual([30, 60]);
});

test('interactive pond deep-cover sleep gates on still readiness, avoids uncover-before-exit crash backoff, and retries cleanly after genuine crash', () => {
  const qml = read('shell/modules/wallpaper/LiveWallpaper.qml');
  const expr = (re) => qml.match(re)[1];
  const block = (re) => qml.match(re)[1];
  const stillExpr = expr(/id: pondStillLoader\s+active: (.*)/);
  const eligExpr = expr(/readonly property bool pondEligible: (.*)/);
  const wantedExpr = expr(/readonly property bool pondWanted: (.*)/);
  const wantExpr = expr(/readonly property bool wantInteractive: (.*)/);
  const onEligibleBody = block(/onPondEligibleChanged:\s*if \(!pondEligible\) \{([\s\S]*?)\n            \}/);
  const onWantedBody = block(/onPondWantedChanged:\s*if \(!pondWanted\) \{([\s\S]*?)\n            \}/);
  const onRetryBody = block(/id: pondRetry;[^}]*onTriggered:\s*\{([^}]*)\}/);

  const makePond = (overrides = {}) => {
    const queued = [];
    let retryRunning = false, retryStarts = 0, sleepStopStarts = 0, sleepStopStops = 0;
    const state = {
      interactive: true,
      slotObscured: false,
      pondPaused: true,
      pondStarted: true,
      pondReady: true,
      pondSleeping: false,
      pondStopping: false,
      pondStillReady: false,
      interactiveFailed: false,
      ...overrides,
    };
    const scope = {
      Theme: { reduceMotion: false },
      batteryOk: true,
      WallFx: { liveHeld: false },
      pondProc: { running: true },
      pondRetry: { restart() { retryRunning = true; retryStarts++; }, stop() { retryRunning = false; } },
      pondSleep: { stop() {} },
      pondSleepStop: { restart() { sleepStopStarts++; }, stop() { sleepStopStops++; } },
      Qt: { callLater(fn) { queued.push(fn); } },
    };
    const evalExpr = (e) => new Function('s', `with(s){return ${e}}`)(scope);
    let prevElig = null, prevWanted = null, prevWant = null;
    const runBody = (b) => new Function('s', `with(s){${b}}`)(scope);
    const reconcile = () => {
      for (let guard = 0; guard < 8; guard++) {
        const curElig = evalExpr(eligExpr);
        const curWanted = evalExpr(wantedExpr);
        const curWant = evalExpr(wantExpr);
        let changed = false;
        if (prevElig !== null && curElig !== prevElig) {
          prevElig = curElig; changed = true;
          if (!curElig) runBody(onEligibleBody);
        } else prevElig = curElig;
        if (prevWanted !== null && curWanted !== prevWanted) {
          prevWanted = curWanted; changed = true;
          if (!curWanted) runBody(onWantedBody);
        } else prevWanted = curWanted;
        if (prevWant !== null && curWant !== prevWant) {
          prevWant = curWant; changed = true;
          scope.syncPondProc();
        } else prevWant = curWant;
        if (!changed) return;
      }
      throw new Error('QML binding loop detected');
    };
    for (const k of Object.keys(state)) {
      Object.defineProperty(scope, k, {
        get: () => state[k],
        set: (v) => { state[k] = v; reconcile(); },
        enumerable: true,
      });
    }
    Object.defineProperty(scope, 'pondEligible', { get: () => evalExpr(eligExpr), enumerable: true });
    Object.defineProperty(scope, 'pondWanted', { get: () => evalExpr(wantedExpr), enumerable: true });
    Object.defineProperty(scope, 'wantInteractive', { get: () => evalExpr(wantExpr), enumerable: true });
    scope.slot = scope;
    const fns = functions('shell/modules/wallpaper/LiveWallpaper.qml', ['syncPondProc', 'beginPondSleep', 'finishPondSleep', 'handlePondExited'], scope);
    for (const n of ['syncPondProc', 'beginPondSleep', 'finishPondSleep', 'handlePondExited']) scope[n] = fns[n];
    reconcile();
    return {
      scope,
      fns,
      queued,
      fireRetry: () => { retryRunning = false; runBody(onRetryBody); reconcile(); },
      state: () => ({ retryRunning, retryStarts, sleepStopStarts, sleepStopStops, stillActive: evalExpr(stillExpr) }),
    };
  };

  const p1 = makePond();
  expect(p1.scope.wantInteractive).toBe(true);
  expect(p1.state().stillActive).toBe(false);
  p1.fns.beginPondSleep();
  expect(p1.scope.pondSleeping).toBe(true);
  expect(p1.scope.pondStopping).toBe(false);
  expect(p1.state().sleepStopStarts).toBe(1);
  expect(p1.state().stillActive).toBe(true);

  p1.scope.pondStillReady = true;
  p1.fns.finishPondSleep();
  expect(p1.scope.pondStopping).toBe(true);
  expect(p1.scope.pondProc.running).toBe(false);
  expect(p1.scope.wantInteractive).toBe(false);
  expect(p1.state().stillActive).toBe(true);

  p1.scope.pondPaused = false;
  expect(p1.scope.wantInteractive).toBe(true);
  p1.fns.handlePondExited();
  expect(p1.scope.interactiveFailed).toBe(false);
  expect(p1.state().retryStarts).toBe(0);
  expect(p1.queued.length).toBe(1);
  p1.queued[0]();
  expect(p1.scope.pondProc.running).toBe(true);

  const p2 = makePond({ pondPaused: false, pondStopping: false });
  p2.scope.pondProc.running = false;
  p2.fns.handlePondExited();
  expect(p2.scope.interactiveFailed).toBe(true);
  expect(p2.state().retryRunning).toBe(true);
  expect(p2.state().retryStarts).toBe(1);
  expect(p2.scope.pondProc.running).toBe(false);
  p2.fireRetry();
  expect(p2.scope.interactiveFailed).toBe(false);
  expect(p2.scope.wantInteractive).toBe(true);
  expect(p2.scope.pondProc.running).toBe(true);

  const p3 = makePond({ pondPaused: false, pondStopping: false });
  p3.scope.pondProc.running = false;
  p3.fns.handlePondExited();
  expect(p3.state().retryRunning).toBe(true);
  p3.scope.interactive = false;
  expect(p3.scope.interactiveFailed).toBe(false);
  expect(p3.state().retryRunning).toBe(false);
});

test('an open island panel pauses the live wallpaper on its screen and keeps the frame', () => {
  const qml = read('shell/modules/wallpaper/LiveWallpaper.qml');
  const glass = qml.match(/readonly property bool glassUp: (.*)/)[1];
  const up = (panel, screen) => new Function('s', `with(s){return ${glass}}`)({ Island: { panel, screen }, slot: { modelData: { name: 'DP-3' } } });
  expect(up('', '')).toBe(false);
  expect(up('settings', 'DP-3')).toBe(true);
  expect(up('settings', 'eDP-1')).toBe(false);
  expect(qml).toMatch(/readonly property bool shouldPlay: [^\n]*!glassUp/);
  expect(qml).toMatch(/readonly property bool pondPaused: covered \|\| glassUp/);
  expect(qml).toMatch(/running: slot\.hasVideo && [^\n]*!slot\.glassUp/);
  expect(qml).toMatch(/readonly property bool shaderRunning: [^\n]*!glassUp[^\n]*!Theme\.reduceMotion/);
});

test('the shader wallpaper draws at half size, only while it is not obscured, from a known shader', () => {
  const qml = read('shell/modules/wallpaper/LiveWallpaper.qml');
  expect(qml).toMatch(/active: slot\.shaderMode && !slot\.slotObscured/);
  expect(qml).toMatch(/readonly property string shaderName: !shaderMode \? "" : selection\.path === "tide" \? "tide" : "rain"/);
  expect(qml).toMatch(/width: shaderWin\.half\.width/);
  expect(qml).toMatch(/hideSource: true/);
  expect(qml).toMatch(/readonly property bool hasVideo: [^\n]*!shaderMode/);
});

test('idle entry recovers a missed display-off event and activity rechecks sleeping screens', () => {
  const ui = read('shell/modules/screensaver/Screensaver.qml');
  const body = ui.match(/onIsIdleChanged: \{([\s\S]*?)\n        \}/)[1];
  const idle = new Function('isIdle', 'Saver', 'root', 'mediaHold', body);
  const visible = new Function('Saver', 'root', 'Idle', 'with (root) { return ' +
    ui.match(/readonly property bool showing: ([^\n]+\n\s+&& [^\n]+)/)[1] + '; }');
  const root = { idleShown: false, forced: false, held: false, allowed: true,
    dismissed: false, fullscreenAnywhere: false };
  const s = saver();
  const hold = { release() {}, woke() {} };
  idle(true, s, root, hold);
  expect(s.dpmsProbe.running).toBe(true);
  s.applyMonitors(JSON.stringify([{ name: 'eDP-1', dpmsStatus: false }]));
  s.dpmsProbe.running = false;
  expect(visible(s, root, {})).toBe(false);
  idle(false, s, root, hold);
  expect(s.dpmsProbe.running).toBe(true);
  s.applyMonitors(JSON.stringify([{ name: 'eDP-1', dpmsStatus: true }]));
  s.dpmsProbe.running = false;
  expect(visible(s, root, {})).toBe(false);
  idle(true, s, root, hold);
  expect(visible(s, root, {})).toBe(true);
  s.dpmsProbe.running = false;
  idle(false, s, root, hold);
  expect(s.dpmsProbe.running).toBe(false);
});
