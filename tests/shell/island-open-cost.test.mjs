import { describe, expect, test } from 'bun:test';
import { readFileSync } from 'node:fs';
import * as PanelSize from "../../shell/modules/island/panelSize.mjs";
import { functions } from '../helpers/qml.mjs';
import { surface } from "../helpers/surfaces.mjs";

const read = p => readFileSync(new URL('../../' + p, import.meta.url), 'utf8');
const launcher = surface('shell/modules/island/LauncherPanel.qml');
const island = read('shell/services/Island.qml');
const bar = surface("shell/modules/island/IslandBar.qml");
const theme = read('shell/config/Theme.qml');

const tierOf = name => {
  const m = theme.match(new RegExp(`readonly property var ${name}: (?:Feel\\.tuned)?\\(\\{ stiffness: ([\\d.]+), damping: ([\\d.]+)`));
  if (!m) throw new Error(name);
  return { stiffness: Number(m[1]), damping: Number(m[2]) };
};

describe('opening the launcher forks nothing: its session probes are cached on Island', () => {
  test('the launcher starts no probe of its own and reads the cached ones', () => {
    expect(launcher).not.toMatch(/Process \{\s*running: true/);
    expect(launcher).not.toContain('command -v qalc');
    expect(launcher).not.toContain('"/kuwai-ext", "providers"');
    expect(launcher).toContain('readonly property var have: Island.launcherHave');
    expect(launcher).toContain('readonly property bool hasQalc: Island.launcherHasQalc');
    expect(launcher).toContain('readonly property var providers: Island.launcherProviders');
    expect(launcher).toContain('Component.onCompleted: Island.ensureLauncherCaps()');
  });

  test('Island probes once, after the open has settled, with kuwai-ext as an argument, never at boot', () => {
    expect(island).toMatch(/Timer \{ id: launcherCapsSoon; interval: Theme\.settleMs;/);
    expect(island).toMatch(/"\$1" providers 2>\/dev\/null; true', "sh", Paths\.bin \+ "\/kuwai-ext"\]/);
    const probe = island.slice(island.indexOf('id: launcherCapsProbe'), island.indexOf('function takeLauncherCaps'));
    expect(probe).not.toContain('running: true');
  });

  function caps(over = {}) {
    let restarts = 0;
    const s = functions('shell/services/Island.qml', ['ensureLauncherCaps', 'takeLauncherCaps'], {
      Theme: { launcherCapsMs: 600000 }, launcherCapsAt: 0, launcherHave: {}, launcherHasQalc: false, launcherProviders: [],
      launcherCapsSoon: { restart: () => restarts++ }, ...over,
    });
    s.restarts = () => restarts;
    return s;
  }

  test('a second open inside ten minutes reuses the probe; an old one is refreshed', () => {
    const s = caps();
    s.ensureLauncherCaps();
    s.ensureLauncherCaps();
    s.ensureLauncherCaps();
    expect(s.restarts()).toBe(1);
    s.launcherCapsAt = Date.now() - 600001;
    s.ensureLauncherCaps();
    expect(s.restarts()).toBe(2);
  });

  test('the one probe fills all three answers', () => {
    const s = caps();
    s.takeLauncherCaps('claude\ncodex\nt3\n\x1ey\n\x1e[{"name":"web","prefix":"w"}]\n');
    expect(s.launcherHave).toEqual({ claude: true, codex: true, t3: true });
    expect(s.launcherHasQalc).toBe(true);
    expect(s.launcherProviders).toEqual([{ name: 'web', prefix: 'w' }]);
    s.takeLauncherCaps('\x1e\x1e');
    expect(s.launcherHave).toEqual({});
    expect(s.launcherHasQalc).toBe(false);
    expect(s.launcherProviders).toEqual([]);
    s.launcherProviders = [{ name: 'kept' }];
    s.takeLauncherCaps('\x1ey\n\x1enot json');
    expect(s.launcherProviders).toEqual([{ name: 'kept' }]);
  });

  test('reopening mid-close takes the field back once the panel is enabled again', () => {
    expect(launcher).toMatch(/function reopened\(\) \{[\s\S]*?field\.forceActiveFocus\(\);\n\s*refocusSoon\.restart\(\);\n\s*\}/);
    expect(launcher).toMatch(/Timer \{ id: refocusSoon; interval: 0; onTriggered: if \(Island\.panel === "launcher" && !field\.activeFocus\) field\.forceActiveFocus\(\) \}/);
  });
});

describe('a panel opens at its own size on the first frame', () => {
  const size = (width, height) => ({ width, height });
  function sizes(over = {}) {
    return functions('shell/modules/island/IslandBar.qml', ['knownPanelSize'], {
      PanelSize, panelSizes: {}, Theme: { panelM: 640, sp: n => n }, maxWinW: 1120, maxWinH: 640, Qt: { size }, ...over,
    });
  }

  test('the launcher starts at exactly the size LauncherPanel gives itself', () => {
    expect(sizes().knownPanelSize('launcher')).toEqual(size(640, 466));
    expect(sizes({ Theme: { panelM: 640, sp: n => n * 2 } }).knownPanelSize('launcher')).toEqual(size(640, 468));
    expect(sizes({ maxWinW: 600, maxWinH: 400 }).knownPanelSize('launcher')).toEqual(size(560, 360));
    expect(launcher).toContain('implicitWidth: Theme.panelM');
    expect(launcher).toContain('readonly property int rowH: Theme.sp(50)');
    expect([50, 60, 100, 120].map(PanelSize.launcherRows)).toEqual([7, 5, 3, 3]);
    expect(launcher).toMatch(/readonly property int footH: Theme\.sp\(52\)/);
    expect(PanelSize.launcherHeight(60, 62)).toBe(426);
    expect(PanelSize.launcherHeight(60, 78)).toBe(442);
    expect(PanelSize.fit(442, 420)).toBe(380);
  });

  test('Power wraps its hint at the fitted width before measuring its height', () => {
    const panelSize = size(460, 330);
    expect(sizes({ panelSize }).knownPanelSize('power')).toEqual(size(640, 330));
    expect(sizes({ panelSize, maxWinW: 600 }).knownPanelSize('power')).toEqual(size(560, 330));
    expect(sizes({ panelSizes: { power: size(640, 292) } }).knownPanelSize('power')).toEqual(size(640, 292));
  });

  test('a panel seen before starts at its last size; one never seen keeps the old behaviour', () => {
    const s = sizes({ panelSizes: { settings: size(800, 580), launcher: size(640, 500) } });
    expect(s.knownPanelSize('settings')).toEqual(size(800, 580));
    expect(s.knownPanelSize('launcher')).toEqual(size(640, 500));
    expect(s.knownPanelSize('calendar')).toBe(null);
  });

  test('IslandBar applies it before the panel is chosen, and remembers each panel by name', () => {
    expect(bar).toMatch(/const known = reused \? null : knownPanelSize\(Island\.panel\);\n\s*if \(known\) panelSize = known;\n\s*shownPanel = Island\.panel;/);
    expect(bar).toMatch(/onPanelSizeChanged: if \(panelHere && shownPanel === Island\.panel && [^\n]*\) panelSizes\[shownPanel\] = Qt\.size\(panelSize\.width, panelSize\.height\)/);
  });

  test('a fresh open never builds the panel that was open last time first', () => {
    expect(bar).toContain('active: (win.panelHere && win.shownPanel === Island.panel) || pv.value > 0.01');
  });
});

describe('the island shape never flips between its grow and shrink springs mid-open', () => {
  const PATHS = [
    { name: 'launcher from rest', from: 88, to: 640 },
    { name: 'launcher height from rest', from: 34, to: 466 },
    { name: 'settings to launcher', from: 800, to: 640 },
    { name: 'power to launcher', from: 300, to: 466 },
  ];
  for (const keyed of [false, true]) {
    const grow = tierOf(keyed ? 'surfaceKeyIn' : 'surfaceIn'), shrink = tierOf(keyed ? 'surfaceKeyOut' : 'surfaceOut');
    for (const path of PATHS) {
      test(`${path.name}${keyed ? ', from a key' : ''}: at most one hand-over, and no crossing back`, () => {
        const s = functions('shell/components/Spring.qml', ['step', 'settle'], {
          Theme: { reduceMotion: false }, tier: grow, target: path.to, value: path.from, velocity: 0, epsilon: 0.3, settled: false, lastTickMs: 0,
        });
        let flips = 0, crossings = 0, last = null, side = Math.sign(path.to - path.from);
        for (let i = 0; i < 600 && !s.settled; i++) {
          const t = s.target >= s.value ? grow : shrink;
          if (last && t !== last) flips++;
          last = t;
          s.tier = t;
          s.step(1 / 60);
          const now = Math.sign(path.to - s.value);
          if (now !== 0 && now !== side) { crossings++; side = now; }
        }
        expect(s.settled).toBe(true);
        expect(flips).toBeLessThanOrEqual(1);
        expect(crossings).toBeLessThanOrEqual(1);
      });
    }
  }
  test('the bar still picks the tier from where the shape is against where it is going', () => {
    expect(bar).toContain('Spring { id: sw; monotonic: win.atRestTarget; tier: win.targetW >= sw.value ? win.grow : win.shrink; epsilon: 0.3; target: win.targetW; Component.onCompleted: settle() }');
    expect(bar).toContain('Spring { id: sh; monotonic: win.atRestTarget; tier: win.targetH >= sh.value ? win.grow : win.shrink; epsilon: 0.3; target: win.targetH; Component.onCompleted: settle() }');
  });
});

describe('the shared controls build only what they show', () => {
  test('a button builds one face, a notice only the buttons it has, an icon one glyph', () => {
    const button = read('shell/components/ui/Button.qml');
    expect(button).toContain('sourceComponent: b.kind === "quiet" ? quietFace : raisedFace');
    expect(button.match(/^    RaisedButton \{/m)).toBeNull();
    const notice = read('shell/components/ui/Notice.qml');
    expect(notice).toContain('active: n.hasMore');
    expect(notice).toContain('active: n.action !== ""');
    expect(read('shell/components/Icon.qml').match(/^    Loader \{/gm).length).toBe(1);
    expect(read('shell/components/Icon.qml').match(/IconGlyph \{/g).length).toBe(1);
  });

  test('a resting mark builds the one face it has, and marks with nothing to say are not built', () => {
    const mark = read('shell/components/RestMark.qml');
    for (const type of ['StatRing', 'Icon', 'IconImage', 'Shape']) expect(mark).not.toMatch(new RegExp(`^        ${type} \\{`, 'm'));
    const marks = read('shell/modules/island/SysMarks.qml');
    expect(marks).not.toMatch(/^    RestMark \{/m);
    expect(marks.match(/^        sourceComponent: RestMark \{/gm).length).toBe(5);
  });
});

describe('a panel builds a view the first time it is shown', () => {
  test('Later loads when wanted and never unloads', () => {
    const later = read('shell/components/Later.qml');
    expect(later).toContain('active: false');
    expect(later).toContain('onWantedChanged: if (wanted) active = true');
    expect(later).not.toContain('active = false');
  });

  test('Software Update opens on its list alone', () => {
    const updates = read('shell/modules/island/UpdatesPanel.qml');
    for (const view of ['pkgs', 'review', 'run']) expect(updates).toContain(`wanted: up.view === "${view}"`);
    for (const type of ['PackagesView', 'UpdatesReview', 'UpdatesRun']) expect(updates).not.toMatch(new RegExp(`^    ${type} \\{`, 'm'));
  });

  test('Notifications and Controls build their own page, not each other\'s; the old center keeps all three', () => {
    const center = read('shell/modules/notifications/CenterContent.qml');
    expect(center).toContain('wanted: !content.center.inIsland || content.center.tab === of');
    for (const type of ['NotificationsView', 'SoundView', 'DisplayView']) expect(center).toContain(`sourceComponent: ${type} {`);
  });

  test('Controls opens without the lists behind its chevrons', () => {
    const controls = read('shell/modules/notifications/DisplayView.qml');
    for (const want of ['view.wifiOpen', 'view.btOpen', 'view.module === "vpn"', 'view.module === "printers"', 'view.module === "caffeine"']) expect(controls).toContain(`wanted: ${want}\n`);
    for (const type of ['WifiList', 'BluetoothDevices', 'SettingsGroup']) expect(controls).toMatch(new RegExp(`sourceComponent: ${type} \\{`));
  });

  test('an agent row that asks nothing builds no answer', () => {
    const agents = read('shell/modules/island/AgentsPanel.qml');
    expect(agents).toContain('wanted: !!row.ownShown || row.kittyAsks || !!row.t3Req || (!!st && !!st.done)');
    expect(agents).toContain('sourceComponent: AskAnswer {');
  });
});
