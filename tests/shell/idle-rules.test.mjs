import { expect, test } from 'bun:test';
import { readFileSync } from 'node:fs';
import { ladder } from '../../shell/services/idleLadder.mjs';
import { addRule, allowActive, cleanApp, filterHolds, fullscreenHold, holdLines, hintMax, matchesApp, nextStep, removeRule, ruleLength, ruleMax, suggestions } from '../../shell/services/idleRules.mjs';

const read = p => readFileSync(new URL('../../' + p, import.meta.url), 'utf8');
const schema = JSON.parse(read('shell/config/settings-schema.json'));
const entry = k => schema.settings.find(e => e.key === k);
const win = (cls, workspace, fullscreen = false) => ({ cls, workspace, fullscreen });

test('rules match app names and window classes case-insensitively, by the last part of a reverse-DNS id too', () => {
  expect(matchesApp(['Firefox'], 'firefox')).toBe(true);
  expect(matchesApp(['firefox'], 'org.mozilla.firefox')).toBe(true);
  expect(matchesApp(['org.mozilla.firefox'], 'Firefox')).toBe(true);
  expect(matchesApp(['org.mozilla.firefox'], 'org.mozilla.firefox')).toBe(true);
  expect(matchesApp(['  MPV  '], 'mpv.desktop')).toBe(true);
  expect(matchesApp(['fire'], 'firefox')).toBe(false);
  expect(matchesApp(['org.kde.app'], 'org.gnome.app')).toBe(false);
  expect(matchesApp([], 'firefox')).toBe(false);
  expect(matchesApp(['firefox'], '')).toBe(false);
  expect(matchesApp(null, 'firefox')).toBe(false);
});

test('adding trims, strips control characters, dedups regardless of case and stops at the schema limit', () => {
  expect(addRule([], '  Steam \n')).toEqual(['Steam']);
  expect(addRule(['Steam'], 'steam')).toBeNull();
  expect(addRule(['Steam'], '   ')).toBeNull();
  expect(addRule(['a'], 'b\x00c')).toEqual(['a', 'b c']);
  expect(cleanApp('x'.repeat(500)).length).toBe(ruleLength);
  const full = Array.from({ length: ruleMax }, (_, i) => 'app' + i);
  expect(addRule(full, 'one more')).toBeNull();
  expect(removeRule(['Steam', 'mpv'], 'STEAM')).toEqual(['mpv']);
  for (const key of ['idleAllowApps', 'idleDenyApps']) {
    const e = entry(key);
    expect([e.type, e.default, e.items, e.section, e.maxItems, e.maxLength]).toEqual(['array', [], 'string', 'power', ruleMax, ruleLength]);
  }
});

test('a denied app\'s D-Bus hold never holds the screen; the others still do', () => {
  const holds = [{ app: 'Firefox', reason: 'Playing video' }, { app: 'org.chromium.Chromium', reason: 'WebRTC' }];
  expect(filterHolds(holds, [])).toEqual(holds);
  expect(filterHolds(holds, ['chromium'])).toEqual([holds[0]]);
  expect(filterHolds(holds, ['FIREFOX', 'chromium'])).toEqual([]);
  expect(filterHolds(null, ['x'])).toEqual([]);
});

test('an allowlisted app holds only while it is on a workspace a monitor shows', () => {
  const windows = [win('Steam', 3), win('org.mozilla.firefox', 1), win('kitty', 1)];
  expect(allowActive(windows, [1, 2], ['firefox', 'steam'])).toEqual(['org.mozilla.firefox']);
  expect(allowActive(windows, [3], ['firefox', 'steam'])).toEqual(['Steam']);
  expect(allowActive(windows, [1], [])).toEqual([]);
  expect(allowActive([win('mpv', 1), win('mpv', 1)], [1], ['mpv'])).toEqual(['mpv']);
});

test('fullscreen holds unless every fullscreen window on the shown workspace is denied', () => {
  const workspaces = [{ id: 1, hasFullscreen: true }, { id: 2, hasFullscreen: false }];
  expect(fullscreenHold({ workspaces, shown: [2], windows: [], deny: [] })).toEqual({ held: false, apps: [] });
  expect(fullscreenHold({ workspaces, shown: [1], windows: [], deny: [] })).toEqual({ held: true, apps: [] });
  expect(fullscreenHold({ workspaces, shown: [1], windows: [], deny: ['grafana'] }).held).toBe(true);
  const dash = [win('grafana', 1, true)];
  expect(fullscreenHold({ workspaces, shown: [1], windows: dash, deny: [] })).toEqual({ held: true, apps: ['grafana'] });
  expect(fullscreenHold({ workspaces, shown: [1], windows: dash, deny: ['Grafana'] })).toEqual({ held: false, apps: [] });
  const two = [{ id: 1, hasFullscreen: true }, { id: 4, hasFullscreen: true }];
  expect(fullscreenHold({ workspaces: two, shown: [1, 4], windows: [win('grafana', 1, true), win('mpv', 4, true)], deny: ['grafana'] }))
    .toEqual({ held: true, apps: ['mpv'] });
});

test('quick-add offers shown apps for the allowlist and asking, fullscreen or shown apps for the denylist, minus what is listed', () => {
  const windows = [win('firefox', 1), win('Steam', 2, true), win('kitty', 1), win('quickshell', 1), win('obsidian', 5)];
  const s = suggestions({ windows, shown: [1, 2], holds: [{ app: 'Spotify', reason: 'Playing' }, { app: 'An app', reason: '' }], allow: ['KITTY'], deny: ['steam'] });
  expect(s.allow).toEqual(['firefox', 'Steam']);
  expect(s.deny).toEqual(['Spotify', 'firefox', 'kitty']);
  const many = Array.from({ length: 20 }, (_, i) => win('app' + i, 1));
  expect(suggestions({ windows: many, shown: [1], holds: [], allow: [], deny: [] }).allow.length).toBe(hintMax);
});

test('the status names every hold in plain words', () => {
  expect(holdLines({})).toEqual([]);
  const lines = holdLines({
    caffeine: true, caffeineEnds: 'until 14:30',
    holds: [{ app: 'Firefox', reason: 'Playing video' }, { app: 'zoom', reason: '' }],
    allowApps: ['Steam'], fullscreen: true, fullscreenApps: ['mpv'],
    mic: true, cam: false, sharing: true, dictating: true, stayAwake: true,
  });
  expect(lines.map(l => l.text)).toEqual([
    'Caffeine, until 14:30',
    'Firefox: Playing video',
    'zoom asked to stay awake',
    'Steam is open, on your keep-awake list',
    'Fullscreen: mpv',
    'A call: microphone in use',
    'Sharing the screen',
    'Dictation',
    "The system's stay-awake switch",
  ]);
  expect(holdLines({ fullscreen: true }).map(l => l.text)).toEqual(['A fullscreen window']);
  expect(holdLines({ mic: true, cam: true })[0].text).toBe('A call: microphone and camera in use');
  expect(holdLines({ cam: true })[0].text).toBe('A call: camera in use');
});

test('the next step is the ladder\'s first unheld step', () => {
  const base = { battery: false, dim: 180, off: 1200, lock: 300, sleep: 0, saverMins: 2, saverWhen: 'caffeine', saverBattery: 'still', lockSaverMins: 5, caffeine: false, awake: false, watching: false, awakeLock: 3600 };
  expect(nextStep({ held: false, steps: ladder(base) })).toBe('Next: Dim in 3 min');
  expect(nextStep({ held: false, steps: ladder({ ...base, saverWhen: 'always' }) })).toBe('Next: Screensaver in 2 min');
  expect(nextStep({ held: false, steps: ladder({ ...base, dim: 0 }) })).toBe('Next: Lock in 5 min');
  expect(nextStep({ held: true, steps: ladder({ ...base, awake: true }) })).toBe('Next: Lock anyway in 1 h');
  expect(nextStep({ held: true, steps: ladder({ ...base, caffeine: true, saverWhen: 'off' }) })).toBe('Next: Dim in 3 min');
  expect(nextStep({ held: true, steps: ladder({ ...base, presentation: true }) })).toBe('All idle timers held');
  expect(nextStep({ held: true, steps: ladder({ ...base, caffeine: true }) })).toBe('Next: Screensaver in 2 min');
  expect(nextStep({ held: false, steps: ladder({ ...base, dim: 0, lock: 0, off: 0 }) })).toBe('No idle steps set');
  expect(nextStep({ enabled: false, held: false, steps: ladder(base) })).toBe('Your own setup handles idle');
});

test('Idle wires the rules in: deny filters holds and fullscreen, allow joins awake, the panel shows it live', () => {
  const idle = read('shell/services/Idle.qml');
  expect(idle).toContain('import "idleRules.mjs" as Rules');
  expect(idle).toMatch(/effectiveAppHolds: Rules\.filterHolds\(appHolds, Settings\.idleDenyApps\)/);
  expect(idle).toMatch(/appHeld: effectiveAppHolds\.length > 0/);
  expect(idle).toMatch(/fullscreen: fullscreenHold\.held/);
  expect(idle).toMatch(/deny: Settings\.idleDenyApps \}\)/);
  expect(idle).toMatch(/allowActive\(ruleWindows, shownWorkspaces, Settings\.idleAllowApps\)/);
  expect(idle).toMatch(/awake: [^\n]*\|\| allowHeld \|\|/);
  expect(idle).toMatch(/ruleWindows: rulesOn \|\| fullscreenSpaces\.length > 0 \? windowsNow\(\) : \[\]/);
  const settings = read('shell/config/Settings.qml');
  expect(settings).toContain('readonly property var idleAllowApps: value("idleAllowApps")');
  expect(settings).toContain('readonly property var idleDenyApps: value("idleDenyApps")');
  const panel = read('shell/modules/island/SettingsPanel.qml');
  expect(/id: powerPage\n\s*SettingsPowerPage \{/.test(panel)).toBe(true);
  const power = read('shell/modules/island/SettingsPowerPage.qml');
  expect(power.indexOf('title: "Right now"')).toBeLessThan(power.indexOf('PowerModeGroups'));
  expect(power).toContain('label: Idle.nextText');
  expect(power).toContain('model: Idle.holdLines');
  expect(power).toContain('Idle.removeRule(ruleGroup.key, modelData)');
  expect(power).toContain('onAccepted: ruleGroup.add(text)');
  expect(power).not.toMatch(/Timer \{/);
});
