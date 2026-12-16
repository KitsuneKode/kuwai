import { describe, expect, test } from 'bun:test';
import { readFileSync } from 'node:fs';
import { CLOSED, hoverStep } from '../../shell/modules/island/hoverCard.mjs';
import { surface } from "../helpers/surfaces.mjs";

const read = p => readFileSync(new URL(p, import.meta.url), 'utf8');

function machine() {
  const m = {
    state: CLOSED, opening: false, grace: false, at: { pill: '', card: false, out: false },
    send(event, kind) {
      const r = hoverStep(m.state, event, { ...m.at, out: m.at.out || m.state.kept !== '' || m.state.pinned !== '' }, kind);
      m.state = r.state;
      if (r.open === 'restart') m.opening = true; else if (r.open === 'stop') m.opening = false;
      if (r.grace === 'restart') m.grace = true; else if (r.grace === 'stop') m.grace = false;
      return m;
    },
    pill(kind) { m.at = { ...m.at, pill: kind }; return m.send('pill'); },
    card(on) { m.at = { ...m.at, card: on }; return m.send('card'); },
    opened() { if (!m.opening) return m; m.opening = false; return m.send('opened'); },
    graceEnds() { if (!m.grace) return m; m.grace = false; return m.send('grace'); },
    get shown() { return m.state.pinned || m.state.kept; },
  };
  return m;
}

describe('a capsule hover card (owner report 2026-12-03: "inconsistent")', () => {
  test('it opens after one hover intent, not before', () => {
    const m = machine().pill('sys');
    expect(m.shown).toBe('');
    expect(m.opening).toBe(true);
    m.opened();
    expect(m.shown).toBe('sys');
  });

  test('passing over a capsule without stopping opens nothing', () => {
    const m = machine().pill('sys').pill('');
    expect(m.opening).toBe(false);
    m.opened();
    expect(m.shown).toBe('');
  });

  test('from one capsule to the next before it opens: the wait starts again on the new one', () => {
    const m = machine().pill('agents').pill('sys');
    expect(m.opening).toBe(true);
    m.opened();
    expect(m.shown).toBe('sys');
  });

  test('once open, the next capsule takes over at once', () => {
    const m = machine().pill('agents').opened().pill('').pill('sys');
    expect(m.shown).toBe('sys');
    expect(m.grace).toBe(false);
    expect(m.opening).toBe(false);
  });

  test('from the capsule onto its card and around inside it, it stays', () => {
    const m = machine().pill('sys').opened().pill('');
    expect(m.grace).toBe(true);
    m.card(true);
    expect(m.grace).toBe(false);
    m.card(true).card(true).graceEnds();
    expect(m.shown).toBe('sys');
  });

  test('the card arriving under the pointer before the capsule says it left still holds it', () => {
    const m = machine().pill('sys').opened().card(true).pill('');
    expect(m.grace).toBe(false);
    expect(m.shown).toBe('sys');
  });

  test('out and back within the grace time keeps it, with no second wait', () => {
    const m = machine().pill('sys').opened().pill('');
    expect(m.grace).toBe(true);
    m.pill('sys');
    expect(m.grace).toBe(false);
    expect(m.opening).toBe(false);
    expect(m.shown).toBe('sys');
  });

  test('off both, it closes when the grace time ends', () => {
    const m = machine().pill('sys').opened().pill('').card(true).card(false);
    expect(m.grace).toBe(true);
    m.graceEnds();
    expect(m.shown).toBe('');
  });

  test('a grace timer that ends with the pointer back on it never closes it (missed events)', () => {
    const m = machine().pill('sys').opened().pill('');
    m.at = { ...m.at, card: true };
    m.graceEnds();
    expect(m.shown).toBe('sys');
  });

  test('a stale "on the card" never holds it open: leaving the capsule with the card gone starts the grace', () => {
    const m = machine().pill('agents').opened();
    m.at = { pill: 'agents', card: false, out: true };
    m.pill('');
    expect(m.grace).toBe(true);
    m.graceEnds();
    expect(m.shown).toBe('');
  });

  test('back on a capsule while its card is still fading out, it comes back at once', () => {
    const m = machine().pill('sys').opened().pill('').graceEnds();
    m.at = { pill: '', card: false, out: true };
    m.pill('sys');
    expect(m.shown).toBe('sys');
  });

  test('pinned (a click), it ignores the pointer until closed or clicked again', () => {
    const m = machine().send('pin', 'min');
    expect(m.shown).toBe('min');
    m.pill('min').pill('');
    expect(m.grace).toBe(false);
    m.graceEnds();
    expect(m.shown).toBe('min');
    m.send('pin', 'min');
    expect(m.shown).toBe('');
  });

  test('closing (Esc, a click away, the island leaving rest) stops both timers from any state', () => {
    for (const m of [machine().pill('sys'), machine().pill('sys').opened().pill(''), machine().send('pin', 'min')]) {
      m.send('close');
      expect(m.shown).toBe('');
      expect(m.opening).toBe(false);
      expect(m.grace).toBe(false);
    }
  });

  test('random walks never leave a card open with the pointer off both and no timer to close it', () => {
    let seed = 7;
    const rnd = n => { seed = (seed * 1103515245 + 12345) % 2147483648; return seed % n; };
    for (let walk = 0; walk < 400; walk++) {
      const m = machine();
      let shut = false;
      for (let i = 0; i < 40; i++) {
        const r = rnd(7);
        const before = m.at.pill;
        if (r === 0) m.pill(['', 'sys', 'agents', 'min'][rnd(4)]);
        else if (r === 1) m.card(rnd(2) === 1 && m.shown !== '');
        else if (r === 2) m.opened();
        else if (r === 3) m.graceEnds();
        else if (r === 4 && rnd(8) === 0) { m.send('close'); shut = true; }
        else if (r === 5 && rnd(8) === 0) { m.send('pin', 'min'); shut = true; }
        else m.pill('');
        if (m.at.pill !== before) shut = false;
        if (m.state.pinned === '' && m.state.kept !== '' && m.at.pill === '' && !m.at.card) expect(m.grace).toBe(true);
        if (!shut && m.at.pill !== '' && m.shown === '') expect(m.opening).toBe(true);
      }
    }
  });
});

describe('the island runs that chart, and nothing in a capsule takes its hover', () => {
  const split = surface("shell/modules/island/IslandSplit.qml");
  const bar = surface("shell/modules/island/IslandBar.qml");
  const marks = read('../../shell/modules/island/SysMarks.qml');
  const mark = read('../../shell/components/RestMark.qml');

  test('IslandSplit keeps no hover state of its own: the chart decides, its two timers only report', () => {
    expect(split).toMatch(/import "hoverCard\.mjs" as HoverCard/);
    expect(split).toMatch(/readonly property string keptHoverKind: hoverMachine\.kept/);
    expect(split).toMatch(/readonly property string pinnedHoverKind: hoverMachine\.pinned/);
    expect(split).toMatch(/onTriggered: split\.hoverEvent\("opened"\)/);
    expect(split).toMatch(/onTriggered: split\.hoverEvent\("grace"\)/);
    expect(split).not.toMatch(/keptHoverKind = /);
  });

  test('"on the card" is read from the card itself, so a card that unloads under the pointer cannot leave it stuck', () => {
    expect(split).toMatch(/readonly property bool cardHovered: !!hoverDetailLoader\.item && hoverDetailLoader\.item\.hovered/);
    expect(split).not.toMatch(/split\.cardHovered = /);
  });

  test('marks inside a capsule only show: the capsule owns the hover, the click and the card', () => {
    for (const id of ['sysMarks', 'updatesMarks'])
      expect(split).toMatch(new RegExp(`id: ${id}\\n\\s+bar: split\\.bar\\n\\s+interactive: false`));
    expect((marks.match(/interactive: sys\.interactive/g) || []).length).toBe((marks.match(/RestMark \{/g) || []).length);
    expect(marks).toMatch(/id: limArea\n\s+anchors\.fill: parent\n\s+enabled: sys\.interactive/);
    expect(mark).toMatch(/enabled: mark\.interactive\n\s+visible: mark\.interactive\n\s+hoverEnabled: true/);
  });

  test('a pointer on a capsule, on its card, or coming up under a capsule neither brings the details out nor folds them', () => {
    expect(bar).toMatch(/readonly property bool onCapsule: onThisScreen && \(win\.split\.hitAt\(splitX, localY, 10\) \|\| win\.split\.cardAt\(splitX, localY\) \|\| \(win\.split\.laneAt\(splitX, 10\) && inZone\(20\)\)\)/);
    expect(split).toMatch(/function cardAt\(x, y\)/);
    expect(split).toMatch(/function laneAt\(x, margin\)/);
  });
});
