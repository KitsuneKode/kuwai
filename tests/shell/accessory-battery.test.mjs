import { test, expect } from 'bun:test';
import * as P from '../../shell/services/power.mjs';

test('an accessory battery uses the laptop thresholds and tones', () => {
    expect(P.accessory(0.8)).toEqual({ pct: 80, level: 'normal', tone: 'ink' });
    expect(P.accessory(0.21)).toEqual({ pct: 21, level: 'normal', tone: 'ink' });
    expect(P.accessory(0.2)).toEqual({ pct: 20, level: 'low', tone: 'caution' });
    expect(P.accessory(0.18)).toEqual({ pct: 18, level: 'low', tone: 'caution' });
    expect(P.accessory(0.1)).toEqual({ pct: 10, level: 'critical', tone: 'critical' });
    expect(P.accessory(0.07)).toEqual({ pct: 7, level: 'critical', tone: 'critical' });
    expect(P.accessory(0)).toEqual({ pct: 0, level: 'critical', tone: 'critical' });
});

test('the accessory thresholds are the laptop battery ones', () => {
    const laptop = pct => P.battery({ present: true, laptop: true, percentage: pct / 100, state: 'discharging', onBattery: true });
    for (const pct of [5, 10, 11, 20, 21, 50, 100]) {
        const l = laptop(pct), d = P.accessory(pct / 100);
        expect(d.level).toBe(l.level);
        expect(d.tone).toBe(l.tone);
    }
});

test('no reading is not a battery', () => {
    expect(P.accessory(-1).pct).toBe(-1);
    expect(P.accessory(undefined).pct).toBe(-1);
    expect(P.accessory('x').pct).toBe(-1);
    expect(P.accessory(1).pct).toBe(100);
});
