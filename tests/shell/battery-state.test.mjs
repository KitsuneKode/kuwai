import { test, expect } from 'bun:test';
import * as P from '../../shell/services/power.mjs';

const read = over => P.battery({ present: true, laptop: true, percentage: 0.62, state: 'discharging', onBattery: true, timeToFull: 0, timeToEmpty: 0, ...over });

test('charging is the green battery with a bolt and its number; nothing in the minimal notch', () => {
  const b = read({ state: 'charging', onBattery: false, timeToFull: 2400 });
  expect(b).toMatchObject({ kind: 'charging', glyph: 'battery-charging', plug: false, tone: 'positive', pct: 62, eta: 2400, word: 'Charging' });
  expect(P.shows(b, 'full')).toBe(true);
  expect(P.number(b, 'full')).toBe(true);
  expect(P.shows(b, 'minimal')).toBe(false);
  expect(P.number(b, 'minimal')).toBe(false);
  expect(P.detail(b)).toBe('62% · Charging · full in 40 min');
});

test('100 % plugged in is still the battery, with the plug beside it, white, "Charged"', () => {
  const b = read({ percentage: 1, state: 'full', onBattery: false });
  expect(b).toMatchObject({ kind: 'plugged', glyph: 'battery-full', plug: true, tone: 'ink', pct: 100, word: 'Charged', eta: 0 });
  expect(P.shows(b, 'minimal')).toBe(false);
  expect(P.number(b, 'minimal')).toBe(false);
  expect(P.number(b, 'full')).toBe(true);
});

test('held at a charge limit of 80 % is plugged in, not charging: its level glyph and the plug', () => {
  const b = read({ percentage: 0.8, state: 'pending-charge', onBattery: false });
  expect(b).toMatchObject({ kind: 'plugged', glyph: 'battery-high', plug: true, tone: 'ink', pct: 80, word: 'Plugged in' });
  expect(read({ percentage: 0.4, state: 'pending-charge', onBattery: false }).glyph).toBe('battery-medium');
  expect(P.detail(b)).toBe('80% · Plugged in');
  expect(P.status(b)).toBe('Plugged in');
});

test('a firmware discharging on power to its limit still reads plugged in', () => {
  expect(read({ percentage: 0.83, state: 'discharging', onBattery: false }).kind).toBe('plugged');
});

test('on battery and normal: shown where battery always is, nothing in the minimal notch', () => {
  const b = read({ timeToEmpty: 3 * 3600 + 20 * 60 });
  expect(b).toMatchObject({ kind: 'battery', level: 'normal', glyph: 'battery-high', plug: false, tone: 'ink' });
  expect(P.shows(b, 'full')).toBe(true);
  expect(P.shows(b, 'minimal')).toBe(false);
  expect(P.number(b, 'minimal')).toBe(false);
  expect(P.detail(b)).toBe('62% · On battery · 3 h 20 min left');
  expect(read({ percentage: 0.9 }).glyph).toBe('battery-full');
  expect(read({ percentage: 0.3 }).glyph).toBe('battery-medium');
});

test('low is amber at 20 %, critical is red at 10 %; the moment and the banner say so, not the minimal notch', () => {
  const low = read({ percentage: 0.2 });
  expect(low).toMatchObject({ level: 'low', tone: 'caution', glyph: 'battery-low', word: 'Battery low' });
  expect(P.number(low, 'full')).toBe(true);
  expect(P.shows(low, 'minimal')).toBe(false);
  const crit = read({ percentage: 0.1 });
  expect(crit).toMatchObject({ level: 'critical', tone: 'critical', glyph: 'battery-warning', word: 'Battery very low' });
  expect(read({ percentage: 0.21 }).level).toBe('normal');
  expect(read({ percentage: 0.11 }).level).toBe('low');
});

test('low and critical are about running out: plugged in or charging at 5 % is neither', () => {
  expect(read({ percentage: 0.05, state: 'charging', onBattery: false }).level).toBe('normal');
  expect(read({ percentage: 0.05, state: 'pending-charge', onBattery: false }).tone).toBe('ink');
});

test('an unknown state reads from the adapter: on power plugged in, else on battery', () => {
  expect(read({ state: 'unknown', onBattery: false }).kind).toBe('plugged');
  expect(read({ state: 'unknown', onBattery: true }).kind).toBe('battery');
  expect(read({ state: undefined, onBattery: undefined }).kind).toBe('battery');
});

test('no battery, a battery that disappears, or an unreadable charge shows nothing at all', () => {
  for (const b of [P.battery(null), read({ present: false }), read({ laptop: false }), read({ percentage: NaN }), read({ percentage: -1 })]) {
    expect(b.kind).toBe('none');
    expect(P.shows(b, 'full')).toBe(false);
    expect(P.shows(b, 'minimal')).toBe(false);
    expect(P.detail(b)).toBe('');
  }
});

test('a charge given as 0–100 or 0–1 reads the same, clamped to 100', () => {
  expect(read({ percentage: 62 }).pct).toBe(62);
  expect(read({ percentage: 0.624 }).pct).toBe(62);
  expect(read({ percentage: 104 }).pct).toBe(100);
});

test('durations read as minutes, then hours and minutes', () => {
  expect(P.span(0)).toBe('');
  expect(P.span(59 * 60)).toBe('59 min');
  expect(P.span(3600)).toBe('1 h');
  expect(P.span(3600 + 300)).toBe('1 h 5 min');
});

test('the first reading and a battery leaving show at once; charging never waits', () => {
  const none = P.NO_BATTERY, bat = read({}), plug = read({ state: 'pending-charge', onBattery: false }), chg = read({ state: 'charging', onBattery: false });
  expect(P.settle(null, bat, 0)).toEqual({ shown: bat, pending: null, at: 0 });
  expect(P.settle({ shown: bat }, none, 5).shown).toBe(none);
  expect(P.settle({ shown: none }, bat, 5).shown).toBe(bat);
  expect(P.settle({ shown: bat }, chg, 5).shown).toBe(chg);
  expect(P.holdFor('battery', 'plugged')).toBe(P.SETTLE_MS);
});

test('plugging in: the plug the adapter reports first waits for "charging", so it never flashes', () => {
  const bat = read({}), plug = read({ state: 'discharging', onBattery: false }), chg = read({ state: 'charging', onBattery: false });
  let h = P.settle({ shown: bat }, plug, 1000);
  expect(h.shown).toBe(bat);
  expect(h.pending).toBe(plug);
  h = P.settle(h, chg, 1300);
  expect(h).toEqual({ shown: chg, pending: null, at: 0 });
});

test('a plug held at its limit lands once the wait is over', () => {
  const bat = read({}), plug = read({ state: 'pending-charge', onBattery: false });
  let h = P.settle({ shown: bat }, plug, 1000);
  h = P.settle(h, read({ state: 'pending-charge', onBattery: false, percentage: 0.63 }), 1200);
  expect(h.shown).toBe(bat);
  expect(h.at).toBe(1000);
  h = P.settle(h, h.pending, 1000 + P.SETTLE_MS);
  expect(h.shown.kind).toBe('plugged');
  expect(h.pending).toBe(null);
});

test('flapping between power and battery inside the wait keeps the glyph still', () => {
  const chg = read({ state: 'charging', onBattery: false }), bat = read({});
  let h = { shown: chg, pending: null, at: 0 };
  for (let t = 0; t < 2000; t += 200) {
    h = P.settle(h, t % 400 === 0 ? bat : chg, t);
    expect(h.shown.kind).toBe('charging');
  }
  h = P.settle(h, bat, 3000);
  expect(h.shown.kind).toBe('charging');
  h = P.settle(h, bat, 3000 + P.SETTLE_MS);
  expect(h.shown.kind).toBe('battery');
});

test('the charge moving inside one state updates at once', () => {
  const a = read({ percentage: 0.5 }), b = read({ percentage: 0.49 });
  expect(P.settle({ shown: a }, b, 10).shown.pct).toBe(49);
});

test('plugging in is a card: the charging battery or the upright plug, "Connected", the ring at the charge, the time only when UPower gives one', () => {
  const chg = P.plugCard(read({ state: 'charging', onBattery: false, timeToFull: 2400 }), 'in');
  expect(chg).toEqual({ key: 'power', plug: 'in', done: false, mark: 'battery-charging', turn: 0, title: 'Charging', state: 'Connected', detail: 'Full in 40 min', battery: 0.62 });
  expect(P.plugCard(read({ state: 'charging', onBattery: false, timeToFull: 0 }), 'in').detail).toBe('');
  expect(P.plugCard(read({ percentage: 0.8, state: 'pending-charge', onBattery: false }), 'in')).toMatchObject({ title: 'Plugged in', state: 'Connected', detail: '', mark: 'plug', turn: P.PLUG_TURN, battery: 0.8 });
  expect(P.plugCard(read({ percentage: 1, state: 'full', onBattery: false }), 'in')).toMatchObject({ title: 'Charged', battery: 1 });
});

test('a charge you watched finish is the same card: "Charged" at the full, "Charge limit reached" held below it', () => {
  expect(P.plugCard(read({ percentage: 1, state: 'full', onBattery: false }), 'done')).toMatchObject({ title: 'Charged', done: true, mark: 'battery-full', turn: 0, detail: '' });
  expect(P.plugCard(read({ percentage: 0.8, state: 'pending-charge', onBattery: false }), 'done')).toMatchObject({ title: 'Charge limit reached', mark: 'battery-high', battery: 0.8 });
});

test('unplugging stays a quiet moment: the time left (or "On battery"), the level and its glyph, shorter than the card', () => {
  const out = P.unplugMoment(read({ timeToEmpty: 3 * 3600 + 20 * 60 }));
  expect(out).toMatchObject({ kind: 'power', plug: 'out', glyph: '', label: '3 h 20 min left', value: '62%', mark: 'battery-high', ring: -1 });
  expect(P.unplugMoment(read({})).label).toBe('On battery');
  expect(P.unplugMoment(read({ percentage: 0.15 }))).toMatchObject({ mark: 'battery-low', tone: 'caution' });
  expect(P.PLUG_OUT_MS).toBeLessThan(P.PLUG_CARD_MS);
});

test('the plug turned upright stands straight: Phosphor draws it at 45 degrees', () => {
  expect(Math.abs(P.PLUG_TURN)).toBe(45);
});

test('plug news: nothing on the first reading, at startup or after a reload, whatever the state', () => {
  for (const kind of ['charging', 'plugged', 'battery', 'none']) {
    const r = P.plugNews(null, kind, 0);
    expect(r.fire).toBe('');
    expect(r.watch.pending).toBe('');
  }
  let r = P.plugNews(null, 'none', 0);
  r = P.plugNews(r.watch, 'charging', 100);
  expect(r.fire).toBe('');
  expect(r.watch.told).toBe('in');
});

test('plug news: a change the adapter keeps for the settle wait fires once', () => {
  let r = P.plugNews(null, 'battery', 0);
  r = P.plugNews(r.watch, 'plugged', 1000);
  expect(r.fire).toBe('');
  r = P.plugNews(r.watch, 'charging', 1300);
  expect(r.fire).toBe('');
  expect(r.watch.at).toBe(1000);
  r = P.plugNews(r.watch, 'charging', 1000 + P.SETTLE_MS);
  expect(r.fire).toBe('in');
  r = P.plugNews(r.watch, 'charging', 5000);
  expect(r.fire).toBe('');
  r = P.plugNews(r.watch, 'plugged', 6000);
  expect(r.fire).toBe('');
  r = P.plugNews(r.watch, 'battery', 7000);
  r = P.plugNews(r.watch, 'battery', 7000 + P.SETTLE_MS);
  expect(r.fire).toBe('out');
});

test('plug news: a loose plug flapping inside the wait never fires', () => {
  let r = P.plugNews(null, 'charging', 0);
  for (let t = 1000; t < 4000; t += 200) {
    r = P.plugNews(r.watch, t % 400 === 0 ? 'battery' : 'charging', t);
    expect(r.fire).toBe('');
  }
  r = P.plugNews(r.watch, 'charging', 9000);
  expect(r.fire).toBe('');
  expect(r.watch).toEqual({ told: 'in', pending: '', at: 0 });
});

test('plug news: the battery going away is not unplugging', () => {
  let r = P.plugNews(null, 'charging', 0);
  r = P.plugNews(r.watch, 'none', 1000);
  r = P.plugNews(r.watch, 'none', 1000 + P.SETTLE_MS);
  expect(r.fire).toBe('');
  expect(r.watch.told).toBe('in');
});
