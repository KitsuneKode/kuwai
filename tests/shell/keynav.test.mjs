import { describe, expect, test } from "bun:test";
import { KEY, MOD, activates, chorded, printable, navigates, move, typeahead, extendBuffer, tabStep, opensMenu } from "../../shell/services/keynav.mjs";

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
});
