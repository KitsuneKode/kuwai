import { describe, expect, test } from "bun:test";
import { readFileSync } from "node:fs";
import { push, pop, top, stripLabel, shown } from "../../shell/services/layers.mjs";
import { functions } from "../helpers/qml.mjs";
import { surface } from "../helpers/surfaces.mjs";

const read = path => readFileSync(new URL("../../" + path, import.meta.url), "utf8");
const island = read("shell/services/Island.qml");
const theme = surface("shell/modules/island/ThemePanel.qml");

function islandScope(over = {}) {
    const scope = { layers: [], history: [], innerBack: null, closed: 0, close() { scope.closed++; }, Layers: { push, pop, top }, ...over };
    return functions("shell/services/Island.qml", ["pushLayer", "popLayer", "back"], scope);
}

describe("Escape layers: one stack, innermost first", () => {
    test("pushing a layer again moves it to the top instead of stacking it twice", () => {
        let l = push([], "a", "A", null);
        l = push(l, "b", "B", null);
        l = push(l, "a", "A", null);
        expect(l.map(x => x.id)).toEqual(["b", "a"]);
        expect(top(l).id).toBe("a");
        expect(pop(l, "a").map(x => x.id)).toEqual(["b"]);
        expect(pop(l, "zzz")).toBe(l);
        expect(top([])).toBe(null);
    });

    test("only layers on the Back strip name it; hidden ones still take Escape", () => {
        const l = push(push([], "guide", "Themes", null), "filter", "", null, false);
        expect(stripLabel(l)).toBe("Themes");
        expect(shown(l)).toBe(true);
        expect(shown(push([], "filter", "", null, false))).toBe(false);
    });

    test("Back runs the top layer and pops it; a layer that answers true stays", () => {
        const ran = [];
        const s = islandScope();
        s.pushLayer("guide", "Themes", () => { ran.push("guide"); });
        let text = "abc";
        s.pushLayer("filter", "", () => { ran.push("filter"); if (text) { text = ""; return true; } return false; }, false);
        s.back();
        expect(ran).toEqual(["filter"]);
        expect(s.layers.map(x => x.id)).toEqual(["guide", "filter"]);
        s.back();
        expect(s.layers.map(x => x.id)).toEqual(["guide"]);
        s.back();
        expect(ran).toEqual(["filter", "filter", "guide"]);
        expect(s.layers).toEqual([]);
        expect(s.closed).toBe(0);
        s.back();
        expect(s.closed).toBe(1);
    });

    test("a layer that pops itself while running is not popped twice", () => {
        const s = islandScope();
        s.pushLayer("a", "A", null);
        s.pushLayer("b", "B", () => { s.popLayer("b"); });
        s.back();
        expect(s.layers.map(x => x.id)).toEqual(["a"]);
    });

    test("the old single innerBack slot still works beneath the stack", () => {
        let backed = 0;
        const s = islandScope({ innerBack: () => { backed++; } });
        s.pushLayer("x", "X", null);
        s.back();
        expect(backed).toBe(0);
        s.back();
        expect(backed).toBe(1);
    });

    test("the island clears layers on close and on a panel change, and the Back strip reads them", () => {
        const s = functions("shell/services/Island.qml", ["close"], {
            panel: "power", powerChoice: "reboot", history: ["updates"], layers: [{ id: "choice" }],
            innerBack: () => {}, innerBackLabel: "Updates", previewing: true
        });
        s.close();
        expect(s).toMatchObject({ panel: "", powerChoice: "", history: [], layers: [], innerBack: null, previewing: false });
        expect(island).toMatch(/readonly property bool canBack: history\.length > 0 \|\| inner/);
        expect(island).toMatch(/readonly property string backLabel: Layers\.stripLabel\(layers\) \|\| innerBackLabel/);
        expect(island).toMatch(/if \(panel !== name\) layers = \[\];/);
    });

    test("Themes registers its guide, packs and filter as layers and lets them go on destruction", () => {
        expect(theme).toMatch(/Island\.pushLayer\("themes-guide", "Themes"/);
        expect(theme).toMatch(/Island\.pushLayer\("themes-packs", "Wallpapers", \(\) => picker\.closePacks\(\), false\)/);
        expect(theme).toMatch(/Island\.pushLayer\("themes-filter", "", \(\) => picker\.filterBack\(\), false\)/);
        expect(theme).toMatch(/Component\.onDestruction: \{ Island\.popLayer\("themes-filter"\); Island\.popLayer\("themes-packs"\); Island\.popLayer\("themes-guide"\); \}/);
        expect(theme).not.toMatch(/innerBack/);
    });
});
