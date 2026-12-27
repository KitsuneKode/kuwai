import { expect, test } from 'bun:test';
import { readFileSync } from 'node:fs';
import { functions } from '../helpers/qml.mjs';
import { surface } from "../helpers/surfaces.mjs";

const read = path => readFileSync(new URL('../../' + path, import.meta.url), 'utf8');
const bar = surface("shell/modules/island/IslandBar.qml");
const island = read('shell/services/Island.qml');
const theme = surface('shell/modules/island/ThemePanel.qml');
const updates = read('shell/modules/island/UpdatesPanel.qml');

function rootKeyHandler(source) {
  const m = source.match(/\n(\s*)Keys\.onPressed: (\w+) => \{\n\s*([^\n]+)/);
  return m ? m[3].trim() : '';
}

test('Island counts every key a panel takes, so the idle fold can see keys that never bubble up', () => {
  const s = functions('shell/services/Island.qml', ['noteKey'], { keySeq: 0 });
  s.noteKey();
  s.noteKey();
  expect(s.keySeq).toBe(2);
  expect(island).toMatch(/property int keySeq: 0/);
});

test('the idle wait only restarts a wait already running: a key never starts it past a hold or the pointer', () => {
  let restarts = 0;
  const idle = { running: false, restart() { restarts++; this.running = true; } };
  const s = functions('shell/modules/island/IslandBar.qml', ['touchIdle'], { idle });
  s.touchIdle();
  expect(restarts).toBe(0);
  expect(idle.running).toBe(false);
  idle.running = true;
  s.touchIdle();
  expect(restarts).toBe(1);
});

test('nothing in the island bar restarts the idle timer unguarded (Timer.restart() runs even when its binding says stop)', () => {
  const bare = bar.split('\n').filter(l => /idle\.restart\(\)/.test(l) && !/function touchIdle\(\) \{ if \(idle\.running\) idle\.restart\(\); \}/.test(l));
  expect(bare).toEqual([]);
});

test('the idle timer re-checks its own conditions before it closes the panel', () => {
  expect(bar).toMatch(/onTriggered: if \(win\.panelHere && !win\.hovered && !win\.panelHolds\) Island\.close\(\)/);
});

test('keys a panel takes, keys that bubble to the scope, Escape and panel swaps all restart the wait', () => {
  expect(bar).toMatch(/function onKeySeqChanged\(\) \{ win\.touchIdle\(\); \}/);
  expect(bar).toContain('Keys.forwardTo: [panelScope.keys]');
  expect(bar).toMatch(/intercept: event => \{\n\s*Island\.noteKey\(\);\n\s*if \(panelSheet\.key\(event\)\) return true;\n\s*if \(event\.key !== Qt\.Key_Escape\) return false;\n\s*Island\.back\(\);/);
  expect(read("shell/components/PanelKeys.qml")).toContain("(intercept && intercept(e)) || handle(e)");
  expect(bar).toMatch(/onShownPanelChanged: \{ pullGesture\.reset\(\); touchIdle\(\); fitPanel = ""; Qt\.callLater\(settleFit\); \}/);
});

test('a panel reporting no size yet never collapses the island (the held size stays)', () => {
  expect(bar).toMatch(/when: win\.panelHere && !!panelLoader\.item && panelLoader\.item\.implicitHeight > 0 && panelLoader\.item\.implicitWidth > 0;/);
});

function focusChain() {
  const panelLoader = { parent: null, visible: true, focus: true };
  const panel = { parent: panelLoader, visible: true, focus: true, name: 'panel' };
  const list = { parent: panel, visible: false, focus: false, name: 'list' };
  const row = { parent: list, visible: false, focus: true, name: 'row' };
  return { panelLoader, panel, list, row };
}

function dropper(chain, over = {}) {
  const keyUse = { item: chain.row };
  const scope = {
    keyUse,
    panelLoader: chain.panelLoader,
    Qt: { TabFocusReason: 1 },
    panelScope: { visible: true, keys: { path: { nearest: () => over.next || null } } },
    win: { panelHere: true },
    ...over,
  };
  const s = functions('shell/modules/island/IslandBar.qml', ['inPanel', 'dropHiddenFocus'], scope);
  scope.win.inPanel = s.inPanel;
  for (const it of [chain.row, chain.list, chain.panel]) {
    let focus = it.focus;
    Object.defineProperty(it, 'focus', {
      get: () => focus,
      set: v => { focus = v; if (!v && keyUse.item === it) keyUse.item = it.parent; },
    });
  }
  return { s, keyUse };
}

test('a hidden control that still holds the keyboard gives it back to its panel', () => {
  const chain = focusChain();
  const { s, keyUse } = dropper(chain);
  s.dropHiddenFocus();
  expect(chain.row.focus).toBe(false);
  expect(keyUse.item).toBe(chain.panel);
});

test('a hidden control hands the keyboard to the nearest control still shown', () => {
  const chain = focusChain();
  let took = null;
  const next = { name: 'next', forceActiveFocus: reason => { took = reason; } };
  const { s, keyUse } = dropper(chain, { next });
  s.dropHiddenFocus();
  expect(took).toBe(1);
  expect(keyUse.item).toBe(chain.row);
});

test('hidden focus is left alone while the panel closes or when it is not inside the panel', () => {
  for (const over of [{ win: { panelHere: false } }, { panelScope: { visible: false } }]) {
    const chain = focusChain();
    const { s, keyUse } = dropper(chain, over);
    s.dropHiddenFocus();
    expect(keyUse.item).toBe(chain.row);
    expect(chain.row.focus).toBe(true);
  }
  const chain = focusChain();
  chain.list.parent = null;
  const { s, keyUse } = dropper(chain);
  s.dropHiddenFocus();
  expect(keyUse.item).toBe(chain.row);
});

test('the island watches the focused item hiding (and a hidden item taking focus)', () => {
  expect(bar).toMatch(/function onVisibleChanged\(\) \{ if \(keyUse\.item && !keyUse\.item\.visible\) Qt\.callLater\(win\.dropHiddenFocus\); \}/);
  expect(bar).toMatch(/onItemChanged: \{ win\.touchIdle\(\); if \(item && !item\.visible\) Qt\.callLater\(win\.dropHiddenFocus\); \}/);
});

test('every panel that answers keys itself counts them, or holds open', () => {
  const noted = ['Agents', 'Cleanup', 'Commands', 'Keys', 'Launcher', 'Power', 'Switcher', 'System', 'Usage', 'Theme', 'Updates'];
  for (const name of noted) {
    const src = read(`shell/modules/island/${name}Panel.qml`);
    expect(`${name}: ${rootKeyHandler(src)}`).toBe(`${name}: Island.noteKey();`);
  }
  for (const name of ['Settings', 'Read', 'Meeting', 'Theme']) {
    expect(read(`shell/modules/island/${name}Panel.qml`)).toMatch(/readonly property bool holdOpen: true/);
  }
});

test('Updates holds open while there is something to read or something running', () => {
  const expr = updates.match(/readonly property bool holdOpen: ([^\n]+)\n/)[1];
  const hold = s => new Function('s', `with (s) { return ${expr}; }`)({ Updates: { running: false, pendingStart: null }, view: 'list', phase: 'empty', ...s });
  expect(hold({})).toBe(false);
  expect(hold({ phase: 'loading' })).toBe(false);
  expect(hold({ phase: 'content' })).toBe(true);
  for (const view of ['review', 'pkgs', 'run']) expect(hold({ view })).toBe(true);
  expect(hold({ Updates: { running: true, pendingStart: null } })).toBe(true);
  expect(hold({ Updates: { running: false, pendingStart: { args: [] } } })).toBe(true);
});

test('Updates leaves its height to the island spring, and its package rows count keys', () => {
  expect(updates).not.toMatch(/Behavior on implicitHeight/);
  expect(updates).toMatch(/Keys\.onPressed: e => \{\n\s*Island\.noteKey\(\);\n\s*aurMenu\.handleKey\(e\);/);
  expect(updates).toMatch(/Keys\.onPressed: e => \{\n\s*Island\.noteKey\(\);\n\s*fpMenu\.handleKey\(e\);/);
});

test('Themes: leaving the search really takes the keyboard off it (forceActiveFocus on the picker alone did nothing)', () => {
  const searchInput = { focus: true };
  let forced = 0;
  const s = functions('shell/modules/island/ThemePanel.qml', ['toGrid'], { searchInput, picker: { forceActiveFocus() { forced++; } } });
  s.toGrid();
  expect(searchInput.focus).toBe(false);
  expect(forced).toBe(1);
  expect(theme).toMatch(/else \{ Island\.popLayer\("themes-filter"\); filterPicking = false; if \(searchInput\.activeFocus\) toGrid\(\); \}/);
  expect(theme).toMatch(/Keys\.onEscapePressed: \{ Island\.noteKey\(\); if \(searchInput\.text\) \{ searchInput\.clear\(\); searchInput\.textEdited\(\); \} else Island\.back\(\); \}/);
  expect(theme).not.toMatch(/searchQuery = ""; picker\.forceActiveFocus\(\)/);
});

test('Themes: Escape in the filter clears the text first, then closes the filter', () => {
  const s = functions('shell/modules/island/ThemePanel.qml', ['filterBack'], { searchQuery: 'nor', searchOpen: true, current: 3, filterPicking: true });
  expect(s.filterBack()).toBe(true);
  expect(s.searchQuery).toBe('');
  expect(s.searchOpen).toBe(true);
  expect(s.current).toBe(0);
  expect(s.filterBack()).toBe(false);
  expect(s.searchOpen).toBe(false);
});

test('Themes: arrows in the filter keep the keyboard there, and the first Down highlights the first card (K5)', () => {
  const positioned = [];
  const scope = { items: [{}, {}, {}], current: 0, touched: false, filterPicking: false, grid: { positionViewAtIndex: i => positioned.push(i) }, GridView: { Contain: 'contain' } };
  const s = functions('shell/modules/island/ThemePanel.qml', ['filterStep'], scope);
  s.filterStep(-1);
  expect(s.filterPicking).toBe(false);
  s.filterStep(1);
  expect(s.current).toBe(0);
  expect(s.filterPicking).toBe(true);
  s.filterStep(1);
  s.filterStep(1);
  s.filterStep(1);
  expect(s.current).toBe(2);
  s.filterStep(-1); s.filterStep(-1);
  expect(s.current).toBe(0);
  s.filterStep(-1);
  expect(s.filterPicking).toBe(false);
  expect(theme).toMatch(/Keys\.onDownPressed: \{ Island\.noteKey\(\); picker\.filterStep\(1\); \}/);
  expect(theme).toMatch(/Keys\.onReturnPressed: event => \{ Island\.noteKey\(\); if \(!event\.isAutoRepeat\) picker\.apply\(picker\.current\); \}/);
  expect(theme).toMatch(/FocusRing \{ focusOf: grid; cursor: picker\.filterPicking && card\.on;/);
});

test('Themes: hovering a card only tints it; a click selects, a double click or Apply applies', () => {
  const area = theme.slice(theme.indexOf('id: cardArea'), theme.indexOf('Accessible.onPressAction: picker.apply(card.index)'));
  expect(area).not.toMatch(/onPositionChanged|onEntered|containsMouse/);
  expect(area).toMatch(/onClicked: \{ picker\.touched = true; picker\.current = card\.index; picker\.toGrid\(\); \}/);
  expect(area).toMatch(/onDoubleClicked: \{ picker\.touched = true; picker\.current = card\.index; if \(!card\.modelData\.pond \|\| card\.modelData\.path\) picker\.apply\(card\.index\); \}/);
  expect(theme).toMatch(/border\.width: card\.on \? 2 : cardArea\.containsMouse \? 1 : 0/);
  expect(theme).toMatch(/onClicked: picker\.apply\(picker\.current\)/);
  expect(theme).not.toMatch(/pointerMoved|hoverAt/);
});

test('Themes: favouriting keeps the selection on the same theme after the favourites re-sort', () => {
  const later = [];
  const positioned = [];
  const scope = {
    mode: 'themes', current: 1, touched: false, favs: [], favsOnly: false, said() {},
    items: [{ name: 'a' }, { name: 'b' }, { name: 'c' }],
    Settings: { set(_, v) { scope.favs = v; scope.items = [{ name: 'b' }, { name: 'a' }, { name: 'c' }]; } },
    Qt: { callLater: fn => later.push(fn) },
    grid: { positionViewAtIndex: (i) => positioned.push(i) },
    GridView: { Contain: 'contain' },
  };
  const s = functions('shell/modules/island/ThemePanel.qml', ['toggleFav', 'reselect'], scope);
  scope.picker = s;
  s.toggleFav(1);
  later.forEach(fn => fn());
  expect(s.current).toBe(0);
  expect(s.items[s.current].name).toBe('b');
  expect(s.touched).toBe(true);
  expect(positioned).toEqual([0]);
});

test('Themes: a fresh listing keeps a hand-picked card in view without recentring, and a new tab starts from the one in use', () => {
  expect(theme).toMatch(/keep \? GridView\.Contain : GridView\.Center/);
  expect(theme).toMatch(/onModeChanged: \{ touched = false;/);
  expect(theme).toMatch(/if \(picker\.mode === "saver" && !picker\.touched\) picker\.current/);
});

test('Themes: opening the packs never shrinks the panel below the gallery while the catalogue loads', () => {
  expect(theme).toMatch(/implicitHeight: showPacks && packLoader\.item \? Math\.max\(wholeH, packLoader\.y \+ packLoader\.item\.implicitHeight \+ Theme\.s4\) : wholeH\n\s*readonly property real wholeH: Math\.max\(galleryH, /);
});
