import { test, expect } from 'bun:test';
import { functions } from '../helpers/qml.mjs';
import { readFileSync } from 'node:fs';

const read = f => readFileSync(new URL('../../shell/' + f, import.meta.url), 'utf8');

test('a Control Center tile: a rounded well inside the rounded tile, legible ink on any tone', () => {
  const tile = read('components/ui/ControlTile.qml');
  expect(tile).toContain('radius: Theme.r3');
  expect(tile).toContain('width: Theme.sp(20) + 14; height: width; radius: Theme.r2');
  expect(tile).toContain('color: tile.on ? Theme.inkOnFill(tile.tone) : Theme.textPrimary');
  expect(tile).toContain('border.color: tile.on ? (Theme.contrast ? Theme.chosenEdge : Theme.tint(tile.tone, 0.28)) : Theme.edge(0)');
});

test('the slider track and its focus ring share one Theme radius', () => {
  const slider = read('components/Slider.qml');
  expect(slider).toContain('radius: s.vertical ? 14 : Theme.r3');
  expect(slider).toContain('FocusRing { cornerRadius: track.radius }');
});

test('Controls: no Reduce Motion tile (Settings has it), one place for the power mode, quieter fills', () => {
  const view = read('modules/notifications/DisplayView.qml');
  expect(view).not.toContain('title: "Reduce Motion"');
  expect(read('modules/island/SettingsPanel.qml')).toContain('onToggled: Theme.setReduceMotion(!Theme.reduceMotion)');
  expect(view).not.toContain('Qt.rgba(1, 1, 1, 0.42)');
  expect(view).toContain('fillColor: Qt.alpha(Theme.accent, 0.3)');
  expect(view).toContain('fillColor: Theme.wash(4)');
});

test('Controls tucks its search until it is wanted; the footer clears the grabber', () => {
  const c = read('modules/notifications/CenterContent.qml');
  expect(c).toContain('readonly property bool searchTucked: center.tab === "controls" && search.text === "" && !searchOpen');
  expect(c).toContain('(ctrl && k === Qt.Key_F) || (k === Qt.Key_Slash && !ctrl && content.searchTucked)');
  expect(c).toContain('label: "Search controls"');
  expect(c).toContain('onClicked: content.openSearch()');
  expect(c).toContain('Ui.SearchField {');
  expect(read('components/ui/SearchField.qml')).toContain('selectionColor: Qt.alpha(Theme.accent, 0.45)');
  expect(c).not.toContain('Theme.blue');
  expect(c).toContain('bottomMargin: Theme.s4 }\n        height: Theme.sp(22)');
  expect(c).not.toMatch(/searchBox[\s\S]{0,400}visible:/);
});

test('alert banner: concentric mark, edged Details button, accent for calm notes', () => {
  const b = read('modules/island/AlertBanner.qml');
  expect(b).toContain('width: Theme.sp(38); height: width; radius: Theme.r2');
  expect(b.match(/border\.color: banner\.calm \? Theme\.edge\(2\) : Qt\.alpha\(banner\.tone, 0\.35\)/g)).toHaveLength(2);
  expect(b).toContain('color: banner.calm ? Theme.accentText : Qt.lighter(banner.tone, 1.15)');
  expect(b).not.toContain('Theme.blue');
});

test('disabled sliders and unavailable choices reject requests from assistive actions', () => {
  const moved = [];
  const Change = { details: () => ({ cancelled: false }) };
  const s = { enabled: false, from: 0, to: 1, stepSize: 0.01, value: 0.55,
    changeRequested() {}, moved: value => moved.push(value) };
  const slider = functions('shell/components/Slider.qml', ['request', 'nudge'], { s, Change });
  s.request = slider.request;
  expect(slider.nudge(1)).toBe(false);
  expect(moved).toEqual([]);
  s.enabled = true;
  expect(slider.nudge(1)).toBe(true);
  expect(moved[0]).toBeCloseTo(0.6);
  const seg = { enabled: true, options: [{ id: 'auto' }, { id: 'missing', disabled: true }],
    changeRequested() {}, picked: id => moved.push(id) };
  seg.available = seg.options.filter(o => !o.disabled);
  const control = functions('shell/components/Segmented.qml', ['request'], { seg, Change });
  expect(control.request('missing')).toBe(false);
  expect(control.request('auto')).toBe(true);
  expect(moved.slice(1)).toEqual(['auto']);
});

test('bright green and orange control tiles use dark ink', () => {
  const Qt = { color: c => c, colorEqual: (a, b) => a === b };
  const ink = functions('shell/config/Theme.qml', ['inkOnFill'], { Qt, light: false, contrast: false, yellow: 'yellow', green: 'green', orange: 'orange', inkOnLight: 'dark' });
  for (const tone of ['green', 'orange']) expect(ink.inkOnFill(tone)).toBe('dark');
});
