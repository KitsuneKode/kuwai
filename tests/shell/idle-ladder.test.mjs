import { expect, test } from 'bun:test';
import { readFileSync } from 'node:fs';
import { functions } from '../helpers/qml.mjs';
import { ladder, afterText, fadeLead, longIdle, lockStill, lockDimAt, caffeineUntil, caffeineRead, caffeineOver, screensStep, caffeineWrite, caffeineSpan, caffeineHoldsUnlocked, caffeineAfterLock, stayStep } from '../../shell/services/idleLadder.mjs';

const read = p => readFileSync(new URL('../../' + p, import.meta.url), 'utf8');
const schema = JSON.parse(read('shell/config/settings-schema.json'));
const def = k => schema.settings.find(e => e.key === k).default;
const defaults = battery => ({
  battery,
  dim: def(battery ? 'idleDimBattery' : 'idleDimAc'),
  off: def(battery ? 'idleOffBattery' : 'idleOffAc'),
  lock: def(battery ? 'idleLockBattery' : 'idleLockAc'),
  sleep: def(battery ? 'idleSleepBattery' : 'idleSleepAc'),
  saverMins: def('screensaverMins'),
  saverWhen: def('screensaverWhen'),
  saverBattery: def('screensaverBattery'),
  lockSaverMins: def('lockSaverMins'),
  caffeine: false,
  awake: false,
  watching: false,
  awakeLock: def('idleAwakeLockMins') * 60,
});

const unlockedAt = (l, t) => {
  if (l.lock && t >= l.lock) return 'locked';
  if (l.lockAnyway && t >= l.lockAnyway) return 'locked';
  if (l.fade && t >= l.fade) return 'fading';
  if (l.anywayFade && t >= l.anywayFade) return 'fading';
  if (l.off && t >= l.off) return 'off';
  if (l.dim && t >= l.dim) return 'dimmed';
  if (l.saver && t >= l.saver) return 'saver';
  return 'active';
};
const lockedAt = (l, t) => (l.lockedOff && t >= l.lockedOff ? 'off' : l.lockSaver && t >= l.lockSaver ? 'resting' : 'lock');
const walk = (l, until, at) => {
  const seen = [];
  for (let t = 0; t <= until; t++) { const s = at(l, t); if (seen[seen.length - 1] !== s) seen.push(s); }
  return seen;
};

test('the default ladder: dim, fade, lock; on the lock the saver, then the screens off', () => {
  const ac = ladder(defaults(false));
  expect(walk(ac, 7200, unlockedAt)).toEqual(['active', 'dimmed', 'fading', 'locked']);
  expect(walk(ac, 7200, lockedAt)).toEqual(['lock', 'resting', 'off']);
  expect(ac.fade).toBe(ac.lock - fadeLead);
  const bat = ladder(defaults(true));
  expect(walk(bat, 7200, unlockedAt)).toEqual(['active', 'dimmed', 'fading', 'locked']);
  expect(walk(bat, 7200, lockedAt)).toEqual(['lock', 'off']);
  expect(bat.lock).toBeLessThan(bat.sleep);
});

test('the chart in docs/IDLE.md is the defaults', () => {
  expect(ladder(defaults(false))).toMatchObject({ saver: 0, dim: 180, fade: 285, lock: 300, off: 0, lockSaver: 300, lockedOff: 1200, sleep: 0, lockAnyway: 3600, anywayFade: 3585 });
  expect(ladder(defaults(true))).toMatchObject({ saver: 0, dim: 60, fade: 165, lock: 180, off: 0, lockSaver: 0, lockedOff: 120, sleep: 900, look: 'still' });
  const doc = read('docs/IDLE.md');
  for (const line of ['3:00', '4:45', '5:00', '1:00', '2:45', '3:00', '20:00', '2:00', '15:00', '1:00:00']) expect(doc).toContain(line);
});

test('only presenting suppresses the lock and saver together', () => {
  const owner = { ...defaults(false), lock: 300, caffeine: true, presentation: true, saverWhen: 'caffeine' };
  const l = ladder(owner);
  expect([l.dim, l.fade, l.lock, l.lockAnyway, l.anywayFade, l.off, l.sleep]).toEqual([0, 0, 0, 0, 0, 0, 0]);
  expect(walk(l, 3600, unlockedAt)).toEqual(['active']);
  expect(ladder({ ...owner, battery: true, sleep: 900 }).sleep).toBe(0);
});

test('sleep and display holds never cancel the configured lock', () => {
  for (const battery of [false, true]) {
    const normal = defaults(battery);
    const awake = ladder({ ...normal, caffeine: true });
    expect(awake).toMatchObject({ lock: normal.lock, dim: normal.dim, lockedOff: normal.off, sleep: 0 });
    const lit = ladder({ ...normal, caffeine: true, displays: true });
    expect(lit).toMatchObject({ lock: normal.lock, dim: 0, lockedOff: normal.off, sleep: 0 });
    expect(ladder({ ...normal, lock: 0, displays: true }).off).toBe(0);
    expect(ladder({ ...normal, working: true })).toMatchObject({ dim: normal.dim, lock: normal.lock, sleep: 0 });
  }
});

test('never turn a charging-only hold or invalid state into an indefinite one', () => {
  const now = 1000;
  expect(caffeineRead('{"on":true,"until":0}', now, false, 'charging').on).toBe(false);
  expect(caffeineRead('{"on":true,"until":0,"span":"until"}', now, false, 'charging').on).toBe(true);
  for (const until of [null, -4, 'broken', caffeineUntil('charging', now)])
    expect(caffeineRead(JSON.stringify({ on: true, until }), now, true).on).toBe(false);
  expect(caffeineUntil('bad', now)).toBe(now + 3600000);
});

const caffeineService = (over = {}) => {
  const writes = [], durable = [];
  const svc = functions('shell/services/Caffeine.qml', ['startOn', 'start', 'begin', 'stop', 'save', 'expire', 'stay', 'present', 'afterLock'], {
    Settings: { loaded: false, caffeineMode: 'login', caffeinePersist: true, caffeineFor: 'charging' },
    Ladder: { caffeineUntil, caffeineOver, caffeineRead, caffeineWrite, caffeineSpan, caffeineHoldsUnlocked, stayStep },
    UPower: { onBattery: true }, Saver: { locked: false },
    loaded: false, runtimeReady: true, fresh: false, persistedReady: true,
    runtimeText: 'off', persistedText: '{"on":true,"until":0}', adopt: {},
    mode: 'off', until: 0, jobs: { cancel() {} },
    get on() { return this.mode !== 'off'; },
    get holdsUnlocked() { return caffeineHoldsUnlocked(this.mode); },
    state: { setText: s => writes.push(JSON.parse(s)) },
    savedState: { setText: s => { const v = JSON.parse(s); writes.push(v); durable.push(v); } },
    ...over,
  });
  return { svc, writes, durable };
};

test('Caffeine waits for all three inputs; runtime off beats saved on and login', () => {
  const { svc, writes } = caffeineService();
  svc.startOn();
  expect(writes).toEqual([]);
  svc.Settings.loaded = true;
  svc.startOn();
  expect(svc.on).toBe(false);
  svc.start('charging');
  expect(svc.on).toBe(false);
  svc.UPower.onBattery = false;
  svc.start('charging');
  expect(writes.at(-1)).toMatchObject({ on: true, until: -1 });
  svc.UPower.onBattery = true;
  svc.expire();
  expect(writes.at(-1).on).toBe(false);
  svc.start('', true);
  expect(svc.mode).toBe('presentation');
  expect(svc.until).toBeGreaterThan(Date.now());
  expect(writes.slice(-2).map(w => [w.on, w.mode])).toEqual([[true, 'presentation'], [false, 'off']]);
});

test('one mode at a time: stay toggles, stay off ends only stay, present lasts an hour by default', () => {
  const { svc } = caffeineService();
  svc.Settings.loaded = true;
  svc.UPower.onBattery = false;
  svc.startOn();
  svc.stay('toggle');
  expect([svc.mode, svc.until]).toEqual(['stay', 0]);
  svc.stay('');
  expect(svc.mode).toBe('off');
  svc.start('until');
  expect(svc.mode).toBe('normal');
  svc.stay('off');
  expect(svc.mode).toBe('normal');
  svc.stay('on');
  expect([svc.mode, svc.until]).toEqual(['stay', 0]);
  svc.stay('1h');
  expect(svc.mode).toBe('stay');
  expect(svc.until).toBeGreaterThan(Date.now());
  svc.present('');
  expect(svc.mode).toBe('presentation');
  expect(svc.until).toBeGreaterThan(Date.now());
  svc.stay('off');
  expect(svc.mode).toBe('presentation');
  svc.present('until');
  expect([svc.mode, svc.until]).toEqual(['presentation', 0]);
  svc.stay('toggle');
  expect(svc.mode).toBe('stay');
  expect(stayStep('later', 'off').op).toBe('none');
  expect(stayStep('charging', 'off')).toEqual({ op: 'start', span: 'charging' });
});

test('a lock ends stay awake and a presentation, never normal Caffeine, and neither starts while locked', () => {
  const { svc } = caffeineService();
  svc.Settings.loaded = true;
  svc.UPower.onBattery = false;
  svc.startOn();
  for (const [start, after] of [[() => svc.stay('on'), 'off'], [() => svc.present('hour'), 'off'], [() => svc.start('until'), 'normal']]) {
    svc.Saver.locked = false;
    start();
    svc.Saver.locked = true;
    svc.afterLock();
    expect(svc.mode).toBe(after);
    svc.stop();
  }
  svc.Saver.locked = true;
  svc.stay('on');
  svc.present('hour');
  expect(svc.mode).toBe('off');
  for (const m of ['off', 'normal', 'stay', 'presentation']) expect(caffeineAfterLock(m)).toBe(m === 'stay' || m === 'presentation' ? 'off' : m);
});

test('stay awake survives a shell restart, never a new login, and never comes back onto a lock', () => {
  const now = 1_800_000_000_000;
  const stay = caffeineWrite('stay', 0);
  expect(JSON.parse(stay)).toEqual({ on: true, mode: 'stay', until: 0, span: 'until' });
  expect(JSON.parse(caffeineWrite('stay', 0, true))).toMatchObject({ on: false, mode: 'off' });
  expect(JSON.parse(caffeineWrite('presentation', now + 1000, true))).toMatchObject({ on: false, mode: 'off' });
  expect(JSON.parse(caffeineWrite('normal', 0, true))).toMatchObject({ on: true, mode: 'normal' });
  expect(caffeineRead(stay, now, false)).toEqual({ on: true, until: 0, mode: 'stay' });
  expect(caffeineRead(caffeineWrite('presentation', now + 1000), now, false)).toEqual({ on: true, until: now + 1000, mode: 'presentation' });
  expect(caffeineRead(stay, now, false, 'until', true)).toEqual({ on: false, until: 0, mode: 'off' });
  const { svc, durable } = caffeineService({ runtimeText: stay });
  svc.Settings.loaded = true;
  svc.UPower.onBattery = false;
  svc.startOn();
  expect(svc.mode).toBe('stay');
  expect(durable.every(d => d.mode !== 'stay' && d.mode !== 'presentation')).toBe(true);
  const locked = caffeineService({ runtimeText: stay, Saver: { locked: true } });
  locked.svc.Settings.loaded = true;
  locked.svc.UPower.onBattery = false;
  locked.svc.startOn();
  expect(locked.svc.mode).toBe('off');
  const login = caffeineService({ fresh: true, persistedText: stay });
  login.svc.Settings.loaded = true;
  login.svc.Settings.caffeineMode = 'manual';
  login.svc.UPower.onBattery = false;
  login.svc.startOn();
  expect(login.svc.mode).toBe('off');
});

test('stay awake and a presentation hold every unlocked step; normal displays still turn the screens off once locked', () => {
  for (const battery of [false, true]) {
    const normal = defaults(battery);
    for (const flag of [{ holdsUnlocked: true }, { presentation: true }]) {
      const l = ladder({ ...normal, caffeine: true, ...flag });
      expect([l.saver, l.dim, l.fade, l.lock, l.anywayFade, l.lockAnyway, l.off, l.sleep]).toEqual([0, 0, 0, 0, 0, 0, 0, 0]);
      expect(walk(l, 6 * 3600, unlockedAt)).toEqual(['active']);
    }
    const lit = ladder({ ...normal, caffeine: true, displays: true, lock: 0 });
    expect([lit.dim, lit.off]).toEqual([0, 0]);
    expect(lit.lockedOff).toBe(normal.off);
    expect(walk(lit, 7200, lockedAt)).toContain('off');
  }
  const idle = read('shell/services/Idle.qml');
  expect(idle).toMatch(/readonly property int lockDimAfter: Ladder\.lockDimAt\(/);
  expect(idle).toMatch(/holdsUnlocked: Caffeine\.holdsUnlocked/);
  const caf = read('shell/services/Caffeine.qml');
  expect(caf).toMatch(/running: root\.loaded && root\.holdsUnlocked && root\.swept/);
  expect(caf).toContain('notificationsHeld: presenting');
  expect(read('shell/services/Notifs.qml')).toMatch(/Caffeine\.presenting/);
  expect(read('shell/modules/Shortcuts.qml')).toMatch(/name: "caffeine-stay"[^\n]*Caffeine\.toggleStay\(\)/);
  expect(caffeineSpan('1h', 'until')).toBe('hour');
  expect(caffeineSpan('weird', 'until')).toBe('until');
});

test('Caffeine never touches the lock screen: once locked by hand its saver and screens off still come', () => {
  const l = ladder({ ...defaults(false), caffeine: true });
  expect(walk(l, 7200, lockedAt)).toEqual(['lock', 'resting', 'off']);
});

test('other holds keep the screen as it is, but the lock still comes after a long time away, faded first', () => {
  const l = ladder({ ...defaults(false), awake: true });
  expect([l.dim, l.fade, l.lock, l.off, l.sleep]).toEqual([0, 0, 0, 0, 0]);
  expect(l.lockAnyway).toBe(3600);
  expect(l.anywayFade).toBe(3600 - fadeLead);
  expect(walk(l, 7200, unlockedAt)).toEqual(['active', 'fading', 'locked']);
  expect(ladder({ ...defaults(false), lock: 7200, awakeLock: 1800, awake: true }).lockAnyway).toBe(7200);
});

test('a call, a share or a film playing is someone there: no lock anyway', () => {
  const l = ladder({ ...defaults(false), awake: true, watching: true });
  expect([l.lock, l.lockAnyway, l.anywayFade]).toEqual([0, 0, 0]);
  expect(walk(l, 6 * 3600, unlockedAt)).toEqual(['active']);
});

test('with Lock set to Never it never locks; the screens go off instead', () => {
  const l = ladder({ ...defaults(false), lock: 0 });
  expect([l.lock, l.fade, l.lockAnyway]).toEqual([0, 0, 0]);
  expect(l.off).toBe(def('idleOffAc'));
  expect(walk(l, 7200, unlockedAt)).toEqual(['active', 'dimmed', 'off']);
  expect(ladder({ ...defaults(false), lock: 0, awake: true }).lockAnyway).toBe(0);
});

test('a lock too soon to fade comes straight', () => {
  const l = ladder({ ...defaults(false), dim: 0, lock: 20 });
  expect(l.fade).toBe(0);
  expect(walk(l, 60, unlockedAt)).toEqual(['active', 'locked']);
});

test('the saver over the lock comes only before the screens go off, and never when the saver is off', () => {
  expect(ladder({ ...defaults(false), off: 300 }).lockSaver).toBe(0);
  expect(ladder({ ...defaults(false), off: 0 }).lockSaver).toBe(300);
  expect(ladder({ ...defaults(false), lockSaverMins: 0 }).lockSaver).toBe(0);
  expect(ladder({ ...defaults(false), saverWhen: 'off' }).lockSaver).toBe(0);
  expect(ladder({ ...defaults(true), off: 1200, saverBattery: 'off' }).lockSaver).toBe(0);
  expect(ladder({ ...defaults(true), off: 1200 }).lockSaver).toBe(300);
});

test('"Always" brings a saver before the dim and under Caffeine; "With Caffeine" only under Caffeine', () => {
  for (const lock of [0, 60, 180, 300]) for (const dim of [0, 30, 120]) for (const mins of [1, 3, 10]) {
    const l = ladder({ ...defaults(false), saverWhen: 'always', lock, dim, saverMins: mins });
    if (l.fade) expect(l.saver).toBeLessThan(l.fade);
    if (dim) expect(l.saver).toBeLessThanOrEqual(dim);
    expect(l.saver).toBeGreaterThanOrEqual(1);
  }
  expect(ladder({ ...defaults(false), saverWhen: 'caffeine' }).saver).toBe(0);
  expect(ladder({ ...defaults(false), saverWhen: 'caffeine', caffeine: true }).saver).toBe(120);
  expect(ladder({ ...defaults(false), saverWhen: 'always', caffeine: true }).saver).toBe(120);
  expect(ladder({ ...defaults(false), saverWhen: 'always', caffeine: true, saverMins: 10 }).saver).toBe(180);
  expect(ladder({ ...defaults(false), saverWhen: 'always', caffeine: true, awake: true }).saver).toBe(0);
  expect(ladder({ ...defaults(false), saverWhen: 'caffeine', caffeine: true, awake: true }).saver).toBe(0);
  expect(ladder({ ...defaults(false), saverWhen: 'caffeine', awake: true }).saver).toBe(0);
  expect(ladder({ ...defaults(false), saverWhen: 'caffeine', caffeine: true, saverMins: 10 }).saver).toBe(180);
});

test('on battery the saver is the still look, or none', () => {
  expect(ladder(defaults(true)).look).toBe('still');
  expect(ladder({ ...defaults(true), saverBattery: 'same' }).look).toBe('same');
  expect(ladder({ ...defaults(true), saverWhen: 'always', saverBattery: 'off' }).saver).toBe(0);
  expect(ladder({ ...defaults(false), saverWhen: 'always', saverBattery: 'off' }).saver).toBeGreaterThan(0);
  expect(ladder(defaults(false)).look).toBe('same');
});

test('the saver over the lock is a still: a koi pond film has its own, anything else the wallpaper', () => {
  const dir = '/h/.local/share/kuwai-data/screensavers';
  expect(lockStill('still', '', dir, '/w/photo #1?.jpg')).toBe('file:///w/photo%20%231%3F.jpg');
  expect(lockStill('night', '70-koipond-natural-7.mp4', dir, '/w/a.jpg')).toBe('file://' + dir + '/70-koipond-natural-7.jpg');
  expect(lockStill('night', 'smoke-soft.mp4', dir, '/w/a.jpg')).toBe('file:///w/a.jpg');
  expect(lockStill('dusk', '70-koipond-natural-7.mp4', dir, '/w/a.jpg')).toBe('file:///w/a.jpg');
  expect(lockStill('still', '', dir, '')).toBe('');
});

test('the wait reads as hours, minutes and seconds', () => {
  expect(afterText(180)).toBe('3 min');
  expect(afterText(270)).toBe('4 min 30 s');
  expect(afterText(30)).toBe('30 s');
  expect(afterText(3600)).toBe('1 h');
  expect(afterText(5400)).toBe('1 h 30 min');
});

test('after an hour on the saver it goes to a clock on black, when nothing else ends it first', () => {
  expect(longIdle(60, 180, 0, 0)).toEqual({ at: 3600, action: 'clock' });
  expect(longIdle(0, 180, 0, 0)).toEqual({ at: 0, action: 'none' });
  expect(longIdle(60, 180, 0, 600)).toEqual({ at: 420, action: 'screens' });
  expect(longIdle(60, 180, 300, 0)).toEqual({ at: 120, action: 'none' });
  expect(longIdle(60, 120, 3600, 0)).toEqual({ at: 3480, action: 'none' });
});

test('Caffeine lasts an hour, until turned off, or while charging, and never past its end', () => {
  const now = 1_800_000_000_000;
  expect(caffeineUntil('hour', now)).toBe(now + 3600_000);
  expect(caffeineUntil('until', now)).toBe(0);
  expect(caffeineUntil('charging', now)).toBe(-1);
  expect(caffeineOver(now + 1000, now, false)).toBe(false);
  expect(caffeineOver(now, now, false)).toBe(true);
  expect(caffeineOver(0, now, true)).toBe(false);
  expect(caffeineOver(-1, now, false)).toBe(false);
  expect(caffeineOver(-1, now, true)).toBe(true);
});

test('a restart reads Caffeine back, and one that ran out while the shell was down stays off', () => {
  const now = 1_800_000_000_000;
  const off = { on: false, until: 0, mode: 'off' };
  expect(caffeineRead('on\n', now, false)).toEqual({ on: true, until: 0, mode: 'normal' });
  expect(caffeineRead('off\n', now, false)).toEqual(off);
  expect(caffeineRead('', now, false)).toEqual(off);
  expect(caffeineRead(JSON.stringify({ on: true, until: now + 60_000 }), now, false)).toEqual({ on: true, until: now + 60_000, mode: 'normal' });
  expect(caffeineRead(JSON.stringify({ on: true, until: now - 1 }), now, false)).toEqual(off);
  expect(caffeineRead(JSON.stringify({ on: true, until: -1 }), now, true)).toEqual(off);
  expect(caffeineRead(JSON.stringify({ on: true, until: -1 }), now, false)).toEqual({ on: true, until: -1, mode: 'normal' });
  expect(caffeineRead('{not json', now, false)).toEqual(off);
});

test('Idle runs the ladder; the saver, the lock and Caffeine read it', () => {
  const idle = read('shell/services/Idle.qml');
  expect(idle).toMatch(/Ladder\.ladder\(\{/);
  for (const step of ['dim', 'fade', 'lock', 'lockAnyway', 'anywayFade', 'off', 'sleep', 'lockSaver', 'lockedOff']) expect(idle).toContain('root.steps.' + step);
  expect(idle).toMatch(/id: lockWarn[\s\S]*?respectInhibitors: true/);
  expect(idle).toMatch(/id: anywayWarn[\s\S]*?respectInhibitors: false/);
  expect(idle).toMatch(/id: lockRest\n\s*wanted: root\.enabled && Saver\.locked[\s\S]*?respectInhibitors: false/);
  expect(idle).toMatch(/id: lockedOff\n\s*wanted: root\.enabled && Saver\.locked[\s\S]*?respectInhibitors: false/);
  expect(idle).toMatch(/caffeine: Caffeine\.on/);
  expect(idle).not.toMatch(/"fade", "start"/);
  const lock = read('shell/modules/lock/Lock.qml');
  expect(lock).toMatch(/root\.fading = Idle\.fading && !root\.locked/);
  expect(lock).toMatch(/IdleFade \{ fading: root\.fading \}/);
  const view = read('shell/modules/lock/LockView.qml');
  expect(view).toMatch(/property bool resting: !preview && Idle\.lockResting/);
  expect(view).toMatch(/LockRest \{ id: rest;/);
  const rest = read('shell/modules/lock/LockRest.qml');
  expect(rest).toMatch(/property: "zoom"; value: false/);
  expect(rest).toMatch(/Ladder\.lockStill\(/);
  const saver = read('shell/modules/screensaver/Screensaver.qml');
  expect(saver).toMatch(/readonly property bool allowed: Idle\.saverAllowed/);
  expect(saver).toMatch(/IdleStep \{\n\s*id: idle\n\s*wanted: root\.allowed[^\n]*\n\s*after: Idle\.saverAfter/);
  expect(saver).toMatch(/Idle\.saverLook === "still"/);
  expect(saver).not.toMatch(/Dim\.down\(\)/);
  expect(saver).toContain('rm -f "$home/mpv.conf" "$home/ipc"');
  expect(idle).toContain('event.name === "closewindow"');
  expect(idle).toContain('saverAfter > 0 ? saverAfter : Math.max(1, Settings.screensaverMins) * 60');
  const caffeine = read('shell/services/Caffeine.qml');
  expect(caffeine).not.toMatch(/IdleInhibitor/);
  expect(caffeine).toMatch(/Ladder\.caffeineRead/);
});

test('a step whose time changes takes the new time, and nothing waits on a monitor\'s enabled', () => {
  const step = read('shell/services/IdleStep.qml');
  expect(step).toMatch(/enabled: wanted && !rearming/);
  expect(step).toMatch(/onTimeoutChanged: if \(wanted\) \{ rearming = true; rearming = false; \}/);
  const idle = read('shell/services/Idle.qml');
  expect((idle.match(/IdleMonitor \{/g) || []).length).toBe(1);
  expect(idle).toMatch(/IdleMonitor \{\n\s*id: screenTimeIdle/);
  expect(idle).not.toMatch(/readonly property[^\n]*\w+\.enabled && \w+\.isIdle/);
});

test('the saver goes dark without leaving anything running', () => {
  const saver = read('shell/modules/screensaver/Screensaver.qml');
  expect(saver).toMatch(/running: root\.showing && Idle\.saverLongAfter > 0 && !root\.longBlack/);
  expect(saver).toMatch(/wantedFilm: showing && darkened && !longDark \? film : ""/);
  expect(saver).toMatch(/else longBlack = false/);
  const schema2 = schema.settings.find(k => k.key === 'screensaverLongMins');
  expect([schema2.default, schema2.min, schema2.type, schema2.section]).toEqual([60, 0, 'integer', 'saver']);
});

test('screens off: the shell wakes only the screens it turned off; a restart while they are off leaves them off', () => {
  const replay = events => {
    let done = false, wanted = false, off = false;
    const sent = [];
    for (const ev of events) {
      if (ev === 'restart') { done = false; wanted = false; }
      if (ev === 'locked off') wanted = true;
      if (ev === 'input') wanted = false;
      if (ev === 'work starts') wanted = false;
      const step = screensStep(wanted, done);
      if (step === 'off') { done = true; off = true; sent.push('off'); }
      else if (step === 'on') { done = false; off = false; sent.push('on'); }
      if (ev === 'input') off = false;
    }
    return { sent, off };
  };
  expect(replay(['lock', 'locked off', 'input'])).toEqual({ sent: ['off', 'on'], off: false });
  expect(replay(['lock', 'locked off', 'restart', 'lock'])).toEqual({ sent: ['off'], off: true });
  expect(replay(['lock', 'locked off', 'restart', 'lock', 'locked off', 'input'])).toEqual({ sent: ['off', 'off', 'on'], off: false });
  expect(replay(['lock', 'locked off', 'work starts'])).toEqual({ sent: ['off', 'on'], off: false });
});

test('lockDimAt places lock dim between lockSaver and lockedOff, or after longMins when off is disabled', () => {
  expect(lockDimAt(0, 300, 60)).toBe(0);
  expect(lockDimAt(120, 300, 60)).toBe(270);
  expect(lockDimAt(120, 130, 60)).toBe(125);
  expect(lockDimAt(120, 0, 10)).toBe(720);
  expect(lockDimAt(120, 0, 0)).toBe(0);
});
