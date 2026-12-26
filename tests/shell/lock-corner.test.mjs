import { expect, test } from "bun:test";
import { readFileSync } from "node:fs";
import { ground, plateFor, ratio } from "../../shell/services/lockPlate.mjs";

const read = p => readFileSync(new URL("../../" + p, import.meta.url), "utf8");
const inks = want => [{ alpha: 0.92, want }, { alpha: 0.92 * 0.6, want: 3 }];

test("the lock's status icons read on every wallpaper, from black to white, whatever the shade over it", () => {
    for (const want of [4.5, 7]) for (const scrim of [0, 0.2, 0.45]) for (let bright = 0; bright <= 100; bright++) {
        const o = { scrim, frost: 0, tone: 0.067, most: 0.86, inks: inks(want) };
        const bg = ground(bright / 100, o, plateFor(bright / 100, o));
        for (const ink of o.inks) expect(ratio(ink.alpha + bg * (1 - ink.alpha), bg)).toBeGreaterThanOrEqual(ink.want);
    }
});

test("a dark wallpaper keeps them loose, with nothing behind them", () => {
    for (const bright of [0, 0.1, 0.25]) expect(plateFor(bright, { scrim: 0.2, frost: 0, tone: 0.067, most: 0.86, inks: inks(4.5) })).toBe(0);
});

test("both screens measure the wallpaper behind the corner", () => {
    expect(read("shell/modules/lock/LockCorner.qml")).toContain("Plate.plateFor(wallTone, {");
    expect(read("shell/modules/lock/LockFace.qml")).toContain("Plate.zoneOf(corner, face.width, face.height)");
    expect(read("shell/modules/lock/GreeterView.qml")).toContain("Plate.zoneOf(corner, view.width, view.height)");
});
