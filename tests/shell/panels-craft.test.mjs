import { describe, expect, test } from 'bun:test';
import { readFileSync } from 'node:fs';
import { surface } from "../helpers/surfaces.mjs";

const read = f => readFileSync(new URL('../../shell/' + f, import.meta.url), 'utf8');
const NUM_RADIUS = /\bradius:\s*(?:[5-9]|\d{2,})(?:\.\d+)?\b(?!\s*[*/+-])/;

const audited = [
  'modules/island/SettingsPanel.qml',
  'modules/notifications/NotificationsView.qml',
  'modules/notifications/CenterGroup.qml',
  'modules/notifications/CenterRow.qml',
  'modules/notifications/RowChip.qml',
  'modules/notifications/TodayRow.qml',
  'modules/island/LauncherPanel.qml',
  'modules/island/UsagePanel.qml',
  'modules/island/SpendView.qml',
  'modules/island/AgentsPanel.qml',
];

describe('audited panels share tokens and theme accent', () => {
  for (const f of audited) {
    test(`${f}: no hardcoded pixel radii above 4 and no stray Theme.blue`, () => {
      const src = surface(f);
      expect(src).not.toMatch(NUM_RADIUS);
      expect(src).not.toContain('Theme.blue');
      expect(src).not.toContain('Theme.blueFill');
    });
  }
});

describe('Settings panel craft', () => {
  const s = surface('modules/island/SettingsPanel.qml');

  test('concentric sidebar and search result geometry with accent selection chrome', () => {
    expect(s).toContain('SearchField {');
    const field = read('components/ui/SearchField.qml');
    expect(field).toContain('color: Theme.wash(input.activeFocus ? 2 : 1)');
    expect(field).toContain('border.color: input.activeFocus ? Theme.edge(3) : Theme.edge(0)');
    expect(field).toContain('cursorDelegate: SpringCaret {}');
    expect(s).toContain('fill: Qt.alpha(Theme.accent, 0.22)');
    expect(s).toContain('edge: Qt.alpha(Theme.accent, 0.38)');
    expect(s).toContain('width: Theme.sp(24); height: Theme.sp(24); radius: Theme.r1');
    expect(s).toContain('width: Theme.sp(22); height: Theme.sp(22); radius: Theme.r1');
    expect(s).toContain('kind: active ? "primary" : "quiet"');
  });

  test('sidebar and content flickables end clear of the panel foot (gap below plus bottom margin) and keep holdOpen', () => {
    const clears = [...s.matchAll(/height: parent\.height - y - Theme\.(s\d)\n\s*bottomMargin: Theme\.(s\d)/g)].map(m => [m[1], m[2]].sort().join('+'));
    expect(clears).toEqual(['s2+s5', 's2+s5']);
    expect(s).toContain('readonly property bool holdOpen: true');
  });
});

describe('Notifications list craft', () => {
  const view = read('modules/notifications/NotificationsView.qml');
  const group = read('modules/notifications/CenterGroup.qml');
  const row = read('modules/notifications/CenterRow.qml');
  const chip = read('modules/notifications/RowChip.qml');
  const today = read('modules/notifications/TodayRow.qml');

  test('row plates, stack peeks, TodayRow and gliding highlight share Theme.r3 geometry', () => {
    expect(row).toContain('radius: Theme.r3');
    expect(group).toContain('radius: Theme.r3');
    expect(today).toContain('radius: Theme.r3');
    expect(view).toMatch(/FluidHighlight\s*\{\s*parent: list\.contentItem\s*radius: Theme\.r3/);
  });

  test('filter chips, selected row rim, inline reply and primary action chip use Theme.accent', () => {
    expect(view).toContain('color: on ? Qt.alpha(Theme.accent, 0.22) : chipArea.containsMouse ? Theme.wash(2) : "transparent"');
    expect(view).toContain('border.color: on ? Qt.alpha(Theme.accent, 0.42) : chipArea.containsMouse ? Theme.edge(1) : "transparent"');
    expect(view).toContain('bottomMargin: Theme.s2');
    expect(row).toContain('Qt.alpha(Theme.accent, 0.45)');
    expect(row).toContain('width: parent.width; height: Theme.sp(34); radius: Theme.r2');
    expect(row).toContain('border.width: 1; border.color: replyField.activeFocus ? Qt.alpha(Theme.accent, 0.55) : Theme.edge(1)');
    expect(row).toContain('cursorDelegate: SpringCaret { color: Theme.accent }');
    expect(chip).toContain('Theme.accentFill');
    expect(chip).toContain('Theme.inkOnFill(Theme.accentFill)');
    expect(today).toContain('color: todayArea.containsMouse ? Theme.tileHover : Theme.card');
  });
});

describe('Launcher panel craft', () => {
  const l = read('modules/island/LauncherPanel.qml');

  test('search input, match highlight, rows and dock tiles use Theme.accent and concentric radii', () => {
    expect(l).toContain('Theme.accentText');
    expect(l).toContain('selectionColor: Qt.alpha(Theme.accent, 0.45)');
    expect(l).toContain('cursorDelegate: SpringCaret { color: Theme.accent }');
    expect(l).toContain('fill: Qt.alpha(Theme.accent, 0.18)');
    expect(l).toContain('edge: Qt.alpha(Theme.accent, 0.36)');
    expect(l).toContain('anchors.fill: parent; radius: Theme.r1\n                        color: Theme.pill\n                        border.width: 1\n                        border.color: Theme.edge(1)');
    expect(l).toContain('color: tile.chosen ? Qt.alpha(Theme.accent, 0.18) : Theme.wash(2)');
  });

  test('footer clears the bottom island grabber and preserves Island.noteKey()', () => {
    expect(l).toContain('readonly property int footH: Theme.sp(52)');
    expect(l).toContain('bottom: parent.bottom; bottomMargin: Theme.s5');
    expect(l).toContain('bottomMargin: Theme.s2');
    expect(l).toContain('Island.noteKey();');
  });
});

describe('Usage, Spend and Agents craft', () => {
  const u = read('modules/island/UsagePanel.qml');
  const sv = read('modules/island/SpendView.qml');
  const a = read('modules/island/AgentsPanel.qml');

  test('Usage tabs and card logo wells use concentric Theme.r2 and accent selection; bottom clears grabber', () => {
    expect(u).toContain('implicitHeight: col.implicitHeight + (usage.inStrip ? Theme.s2 + Theme.s5 : Theme.s4 + Theme.s5)');
    expect(u).toContain('color: on ? Qt.alpha(Theme.accent, 0.22) : tbArea.containsMouse ? Theme.wash(1) : "transparent"');
    expect(u).toContain('width: Theme.sp(28); height: width; radius: Theme.r2');
    expect(u).toContain('bottomMargin: Theme.s2');
    expect(u).toContain('Island.noteKey();');
  });

  test('SpendView matches card skeleton radius, accent active controls and scroll clearance', () => {
    expect(sv).toContain('Skeleton { width: parent.width; height: Theme.sp(96); radius: Theme.r3 }');
    expect(sv).toContain('bottomMargin: Theme.s2');
    expect(sv).toContain('tone: sv.showSourceNote ? Theme.accentText : Theme.textTertiary');
    expect(sv).toContain('color: chart.activeFocus ? Qt.alpha(Theme.accent, 0.16) : Theme.wash(1)');
    expect(sv.match(/Island\.noteKey\(\);/g)).toHaveLength(4);
  });

  test('Agents clears bottom grabber, rims hover/keyboard highlight and hover dismiss button', () => {
    expect(a).toContain('implicitHeight: col.implicitHeight + (ap.inStrip ? Theme.s2 + Theme.s5 : Theme.s4 + Theme.s5)');
    expect(a).toContain('readonly property real room: Theme.panelMaxH - (ap.inStrip ? Theme.sp(34) : 0) - col.y - Theme.s5');
    expect(a).toContain('edge: ap.keyboard ? Qt.alpha(Theme.accent, 0.45) : Theme.edge(1)');
    expect(a).toContain('width: Theme.sp(22); height: width; radius: Theme.r1');
    expect(a).toContain('border.color: xHover.hovered ? Theme.edge(2) : Theme.edge(1)');
    expect(a).toContain('Island.noteKey();');
  });
});
