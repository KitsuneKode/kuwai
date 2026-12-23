import { describe, expect, test } from "bun:test";
import { KEY, MOD, activates, chorded, bare, printable, navigates, move, typeahead, extendBuffer, tabStep, tabCycle, cycleIndex, hoverStep, opensMenu, direction, nearest, laneOf, tabTo, reachable } from "../../shell/services/keynav.mjs";

describe("keynav: one keyboard model for every list, grid and tab strip", () => {
    test("Enter, Return and Space activate; nothing else does", () => {
        expect([KEY.Return, KEY.Enter, KEY.Space].every(activates)).toBe(true);
        expect([KEY.Tab, KEY.Escape, KEY.Down, 65].some(activates)).toBe(false);
    });

    test("a list moves on Up/Down, never past either end, and Home/End reach them", () => {
        expect(move(KEY.Down, 0, 5)).toBe(1);
        expect(move(KEY.Up, 1, 5)).toBe(0);
        expect(move(KEY.Up, 0, 5)).toBe(0);
        expect(move(KEY.Down, 4, 5)).toBe(4);
        expect(move(KEY.Home, 3, 5)).toBe(0);
        expect(move(KEY.End, 0, 5)).toBe(4);
    });

    test("nothing chosen yet: Down lands on the first row, Up on the last", () => {
        expect(move(KEY.Down, -1, 5)).toBe(0);
        expect(move(KEY.Up, -1, 5)).toBe(4);
    });

    test("PageUp/PageDown jump a page and stop at the ends", () => {
        expect(move(KEY.PageDown, 0, 30, { page: 8 })).toBe(8);
        expect(move(KEY.PageDown, 25, 30, { page: 8 })).toBe(29);
        expect(move(KEY.PageUp, 5, 30, { page: 8 })).toBe(0);
    });

    test("wrap goes round for single steps only", () => {
        expect(move(KEY.Down, 4, 5, { wrap: true })).toBe(0);
        expect(move(KEY.Up, 0, 5, { wrap: true })).toBe(4);
        expect(move(KEY.PageDown, 4, 5, { wrap: true, page: 3 })).toBe(4);
    });

    test("rows that can't be chosen are stepped over", () => {
        const off = new Set([1, 2]);
        const skip = i => off.has(i);
        expect(move(KEY.Down, 0, 5, { skip })).toBe(3);
        expect(move(KEY.Up, 3, 5, { skip })).toBe(0);
        expect(move(KEY.Home, 4, 5, { skip: i => i === 0 })).toBe(1);
        expect(move(KEY.End, 0, 5, { skip: i => i === 4 })).toBe(3);
        expect(move(KEY.Down, 3, 5, { skip: i => i === 4 })).toBe(3);
        expect(move(KEY.PageDown, 0, 10, { page: 4, skip: i => i === 4 })).toBe(5);
    });

    test("a tab strip moves on Left/Right and ignores Up/Down and paging", () => {
        const h = { axis: /** @type {"horizontal"} */ ("horizontal") };
        expect(move(KEY.Right, 0, 3, h)).toBe(1);
        expect(move(KEY.Left, 0, 3, h)).toBe(0);
        expect(move(KEY.End, 0, 3, h)).toBe(2);
        expect(move(KEY.Down, 0, 3, h)).toBe(-1);
        expect(navigates(KEY.PageDown, h)).toBe(false);
        expect(navigates(KEY.Left)).toBe(false);
        const rtl = { axis: /** @type {"horizontal"} */ ("horizontal"), rtl: true };
        expect(move(KEY.Left, 0, 3, rtl)).toBe(1);
        expect(move(KEY.Right, 1, 3, rtl)).toBe(0);
        expect(move(KEY.Left, 2, 3, { ...rtl, wrap: true })).toBe(0);
    });

    test("a grid moves by one across and by a row down", () => {
        const g = { axis: /** @type {"grid"} */ ("grid"), columns: 7 };
        expect(move(KEY.Right, 3, 35, g)).toBe(4);
        expect(move(KEY.Down, 3, 35, g)).toBe(10);
        expect(move(KEY.Up, 3, 35, g)).toBe(3);
        expect(move(KEY.Down, 30, 35, g)).toBe(30);
        expect(move(KEY.PageDown, 3, 35, { ...g, page: 2 })).toBe(17);
    });

    test("an empty list has nowhere to go", () => {
        expect(move(KEY.Down, -1, 0)).toBe(-1);
        expect(move(KEY.Down, 0, 3, { skip: () => true })).toBe(0);
        expect(move(KEY.Home, 0, 3, { skip: () => true })).toBe(-1);
    });

    test("typing a letter finds the next row starting with it, round from the current one", () => {
        const names = ["Firefox", "Files", "Kitty", "foot", "Discord"];
        expect(typeahead(names, -1, "f")).toBe(0);
        expect(typeahead(names, 0, "f")).toBe(1);
        expect(typeahead(names, 1, "f")).toBe(3);
        expect(typeahead(names, 3, "F")).toBe(0);
        expect(typeahead(names, 2, "z")).toBe(2);
        expect(typeahead(names, 0, "fo")).toBe(3);
        expect(typeahead(names, 0, "fi")).toBe(0);
        expect(typeahead(names, -1, "f", i => i === 0)).toBe(1);
        expect(typeahead(names, 0, " ")).toBe(0);
    });

    test("letters typed quickly make one word; a pause starts again", () => {
        expect(extendBuffer("f", "o", 200)).toBe("fo");
        expect(extendBuffer("f", "o", 900)).toBe("o");
        expect(extendBuffer("", "k", 10)).toBe("k");
    });

    test("only plain printable characters filter", () => {
        expect(printable("a", 0)).toBe(true);
        expect(printable("A", MOD.Shift)).toBe(true);
        expect(printable("a", MOD.Control)).toBe(false);
        expect(printable(" ", 0)).toBe(false);
        expect(printable("\u007f", 0)).toBe(false);
        expect(printable("", 0)).toBe(false);
        expect(chorded(MOD.Alt)).toBe(true);
        expect(chorded(MOD.Shift)).toBe(false);
    });

    test("Tab and Shift+Tab step; a chord doesn't", () => {
        expect(tabStep(KEY.Tab, 0)).toBe("next");
        expect(tabStep(KEY.Tab, MOD.Shift)).toBe("previous");
        expect(tabStep(KEY.Backtab, MOD.Shift)).toBe("previous");
        expect(tabStep(KEY.Tab, MOD.Control)).toBe("");
        expect(tabStep(KEY.Down, 0)).toBe("");
    });

    test("the Menu key and Shift+F10 open a row's menu", () => {
        expect(opensMenu(KEY.Menu, 0)).toBe(true);
        expect(opensMenu(KEY.F10, MOD.Shift)).toBe(true);
        expect(opensMenu(KEY.F10, 0)).toBe(false);
    });

    test("a grid whose last row is short: Down from above it lands on its last card, never stalls", () => {
        const g = { axis: /** @type {"grid"} */ ("grid"), columns: 4 };
        expect(move(KEY.Down, 2, 6, g)).toBe(5);
        expect(move(KEY.Down, 3, 6, g)).toBe(5);
        expect(move(KEY.Down, 1, 6, g)).toBe(5);
        expect(move(KEY.Down, 0, 6, g)).toBe(4);
        expect(move(KEY.Down, 4, 6, g)).toBe(4);
        expect(move(KEY.Down, 5, 6, g)).toBe(5);
        expect(move(KEY.Down, 3, 6, { ...g, skip: i => i >= 4 })).toBe(3);
    });

    test("a grid's Up on the first row and Down on the last stay put (no diagonal jumps)", () => {
        const g = { axis: /** @type {"grid"} */ ("grid"), columns: 4 };
        for (const i of [0, 1, 2, 3]) expect(move(KEY.Up, i, 10, g)).toBe(i);
        for (const i of [8, 9]) expect(move(KEY.Down, i, 10, g)).toBe(i);
        expect(move(KEY.Up, 9, 10, g)).toBe(5);
        expect(navigates(KEY.Up, g) && navigates(KEY.Down, g) && navigates(KEY.Left, g) && navigates(KEY.Right, g)).toBe(true);
    });

    test("Ctrl+Tab and Ctrl+Shift+Tab cycle tabs; bare Tab and other chords don't", () => {
        expect(tabCycle(KEY.Tab, MOD.Control)).toBe("next");
        expect(tabCycle(KEY.Backtab, MOD.Control | MOD.Shift)).toBe("previous");
        expect(tabCycle(KEY.Tab, MOD.Control | MOD.Shift)).toBe("previous");
        expect(tabCycle(KEY.Backtab, MOD.Control)).toBe("previous");
        expect(tabCycle(KEY.Tab, 0)).toBe("");
        expect(tabCycle(KEY.Backtab, MOD.Shift)).toBe("");
        expect(tabCycle(KEY.Tab, MOD.Control | MOD.Alt)).toBe("");
        expect(tabCycle(KEY.Down, MOD.Control)).toBe("");
    });

    test("cycling goes round both ways", () => {
        expect(cycleIndex(0, 5, "next")).toBe(1);
        expect(cycleIndex(4, 5, "next")).toBe(0);
        expect(cycleIndex(0, 5, "previous")).toBe(4);
        expect(cycleIndex(-1, 5, "next")).toBe(0);
        expect(cycleIndex(-1, 5, "previous")).toBe(4);
        expect(cycleIndex(2, 0, "next")).toBe(-1);
    });

    test("a single-letter verb needs no modifier at all, Shift included", () => {
        expect(bare(0)).toBe(true);
        expect(bare(MOD.Shift)).toBe(false);
        expect(bare(MOD.Control)).toBe(false);
        expect(bare(MOD.Alt)).toBe(false);
        expect(bare(MOD.Meta)).toBe(false);
    });

    test("hover picks only when the pointer really moved, and after a key only past the slop", () => {
        let h = hoverStep(null, 100, 100, 0, 4);
        expect(h.pick).toBe(false);
        h = hoverStep(h, 101, 100, 0, 4);
        expect(h.pick).toBe(true);
        h = hoverStep(h, 101, 100, 0, 4);
        expect(h.pick).toBe(false);
        h = hoverStep(h, 102, 101, 1, 4);
        expect(h.pick).toBe(false);
        h = hoverStep(h, 104, 102, 1, 4);
        expect(h.pick).toBe(false);
        expect(h.x).toBe(101);
        h = hoverStep(h, 106, 102, 1, 4);
        expect(h.pick).toBe(true);
        expect(h.seq).toBe(1);
        h = hoverStep(h, 107, 102, 1, 4);
        expect(h.pick).toBe(true);
    });
});

/** @param {number} x @param {number} y @param {number} w @param {number} h @param {unknown[]} [regions] */
const box = (x, y, w, h, regions) => ({ x, y, w, h, regions });

describe("keynav: arrows go to the nearest control that way", () => {
    test("only the four arrows are directions", () => {
        expect([KEY.Left, KEY.Right, KEY.Up, KEY.Down].map(direction)).toEqual(["left", "right", "up", "down"]);
        expect(direction(KEY.Tab)).toBe("");
    });

    const media = { close: box(430, 8, 24, 24), lyrics: box(330, 60, 34, 34), copy: box(370, 60, 30, 30), scrub: box(66, 120, 328, 18),
        shazam: box(16, 160, 48, 48), prev: box(150, 160, 48, 48), play: box(206, 160, 48, 48), next: box(262, 160, 48, 48), out: box(396, 160, 48, 48) };
    const places = Object.values(media), names = Object.keys(media);
    /** @param {keyof typeof media} from @param {"left" | "right" | "up" | "down"} dir @param {number} [lane] */
    const go = (from, dir, lane) => names[nearest(media[from], places, dir, lane)] || "";

    test("along a row, one at a time, and it stops at the end instead of wrapping", () => {
        expect(go("play", "right")).toBe("next");
        expect(go("next", "right")).toBe("out");
        expect(go("out", "right")).toBe("");
        expect(go("shazam", "left")).toBe("");
        expect(go("play", "left")).toBe("prev");
    });

    test("up through a wide control and back down keeps the lane", () => {
        const lane = laneOf(media.play, "up", 460);
        expect(go("play", "up")).toBe("scrub");
        expect(go("scrub", "down", lane)).toBe("play");
        expect(go("scrub", "up", laneOf(media.out, "up", 460))).toBe("copy");
    });

    test("a wide control is left from its start when no lane was travelled", () => {
        expect(laneOf(media.scrub, "down", 460)).toBe(66);
        expect(laneOf(media.play, "down", 460)).toBe(230);
    });

    test("sideways never jumps to another row; up and down may", () => {
        const rows = [box(0, 0, 40, 40), box(300, 100, 40, 40)];
        expect(nearest(rows[0], rows, "right")).toBe(1);
        const steep = [box(0, 0, 40, 40), box(60, 200, 40, 40)];
        expect(nearest(steep[0], steep, "right")).toBe(-1);
        expect(nearest(steep[0], steep, "down")).toBe(1);
        const aside = [box(0, 0, 40, 40), box(400, 60, 40, 40)];
        expect(nearest(aside[0], aside, "down")).toBe(1);
    });

    test("a row's own buttons are to its right; down goes to the next row", () => {
        const list = [box(0, 0, 400, 50), box(330, 10, 30, 30), box(365, 10, 30, 30), box(0, 56, 400, 50), box(330, 66, 30, 30)];
        expect(nearest(list[0], list, "right")).toBe(1);
        expect(nearest(list[1], list, "right")).toBe(2);
        expect(nearest(list[2], list, "left")).toBe(1);
        expect(nearest(list[1], list, "left")).toBe(0);
        expect(nearest(list[0], list, "down")).toBe(3);
        expect(nearest(list[1], list, "down")).toBe(4);
        expect(nearest(list[3], list, "up")).toBe(0);
    });

    test("a card with controls under its middle is entered downwards and left upwards", () => {
        const card = [box(0, 0, 400, 200), box(20, 140, 80, 30), box(0, 220, 400, 40)];
        expect(nearest(card[0], card, "down")).toBe(1);
        expect(nearest(card[1], card, "up")).toBe(0);
        expect(nearest(card[1], card, "down")).toBe(2);
    });

    test("what shares a scrolled list wins over a header lying on top of it", () => {
        const list = {}, all = [box(0, 10, 60, 24), box(0, 5, 300, 40, [list]), box(0, 50, 300, 40, [list])];
        expect(nearest(all[2], all, "up")).toBe(1);
        expect(nearest(all[1], all, "up")).toBe(-1);
        const top = [all[0], box(0, 50, 300, 40, [list])];
        expect(nearest(top[1], top, "up")).toBe(0);
    });

    test("the arrows alone reach every control of a panel, from any of them", () => {
        for (let i = 0; i < places.length; i++) expect([...reachable(places, i)].length).toBe(places.length);
    });
});

describe("keynav: Tab counts a group once", () => {
    const g = {}, h = {};
    const stops = [{ group: null }, { group: g }, { group: g, kept: true }, { group: g }, { group: null }, { group: h }, { group: h }];

    test("forward and back, landing on the place a group keeps, or its first", () => {
        expect(tabTo(stops, 0, true)).toBe(2);
        expect(tabTo(stops, 1, true)).toBe(4);
        expect(tabTo(stops, 4, true)).toBe(5);
        expect(tabTo(stops, 6, true)).toBe(0);
        expect(tabTo(stops, 4, false)).toBe(2);
        expect(tabTo(stops, 0, false)).toBe(5);
    });

    test("with nothing focused it starts at an end; with nothing to focus it stays out of the way", () => {
        expect(tabTo(stops, -1, true)).toBe(0);
        expect(tabTo(stops, -1, false)).toBe(5);
        expect(tabTo([], -1, true)).toBe(-1);
    });
});
