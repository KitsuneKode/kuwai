import { expect, test } from 'bun:test';
import * as Pressure from '../../shell/services/pressure.mjs';
import { functions } from '../helpers/qml.mjs';

const text = (now, minute) => `some avg10=90.00 avg60=91.00 avg300=1.00 total=9\nfull avg10=${now} avg60=${minute} avg300=0.10 total=7\n`;
const at = (now, minute) => Pressure.full(text(now, minute));

test('only the line where every program waits counts, and junk is unknown', () => {
  expect(at('12.34', '5.00')).toEqual({ now: 12.34, minute: 5 });
  for (const junk of ['', null, 'some avg10=99.00 avg60=99.00', 'full avg10=x avg60=1'])
    expect(Pressure.full(junk)).toBe(null);
});

test('a bad minute that is still going on turns it on; a burst or one that is over does not', () => {
  const calm = Pressure.calm();
  expect(Pressure.step(calm, at('60.00', '9.99'), 1)).toBe(calm);
  expect(Pressure.step(calm, at('1.00', '30.00'), 1)).toBe(calm);
  expect(Pressure.step(calm, at('20.00', '10.00'), 5)).toEqual({ on: true, quiet: false, toldAt: 5 });
});

test('it stays on until a whole minute has eased, and is the same object while nothing changes', () => {
  const on = Pressure.step(Pressure.calm(), at('20.00', '20.00'), 5);
  expect(Pressure.step(on, at('0.00', '4.00'), 6)).toBe(on);
  expect(Pressure.step(on, at('0.00', '3.99'), 7).on).toBe(false);
});

test('a kernel without the reading never alerts, and one that loses it clears', () => {
  const calm = Pressure.calm();
  expect(Pressure.step(calm, null, 1)).toBe(calm);
  expect(Pressure.step({ on: true, quiet: false, toldAt: 5 }, null, 6).on).toBe(false);
});

test('coming back within half an hour is a mark, not another banner', () => {
  const first = Pressure.step(Pressure.calm(), at('20.00', '20.00'), 1000);
  const off = Pressure.step(first, at('0.00', '0.00'), 2000);
  expect(Pressure.step(off, at('20.00', '20.00'), 3000)).toEqual({ on: true, quiet: true, toldAt: 1000 });
  expect(Pressure.step(off, at('20.00', '20.00'), 1000 + Pressure.AGAIN_MS)).toEqual({ on: true, quiet: false, toldAt: 1000 + Pressure.AGAIN_MS });
});

test('the biggest app counts what it has in swap', () => {
  const list = [{ app: 'Chrome', mb: 4000, swapMb: 0 }, { app: 'T3 Code', mb: 3949, swapMb: 4086 }, { app: '', mb: 1e6 }, null];
  const most = Pressure.holder(JSON.stringify(list));
  expect(most.app).toBe('T3 Code');
  expect(Pressure.alert(most, false, false).detail).toBe('T3 Code holds the most, 8.4 GB');
  for (const bad of ['', '{}', '[]', 'Traceback']) expect(Pressure.holder(bad)).toBe(null);
  expect(Pressure.alert(null, false, false).detail).toBe("Close an app you don't need");
});

test('Alerts asks who holds the most once per stretch, not on every check', () => {
  const s = functions('shell/services/Alerts.qml', ['takeStall'], {
    stall: Pressure.calm(), holder: 'old', holderRead: true, whoHolds: { running: false }, Pressure });
  s.takeStall(text('30.00', '30.00'));
  expect([s.stall.on, s.holderRead, s.holder, s.whoHolds.running]).toEqual([true, false, null, true]);
  s.whoHolds.running = false;
  s.takeStall(text('30.00', '30.00'));
  expect(s.whoHolds.running).toBe(false);
});
