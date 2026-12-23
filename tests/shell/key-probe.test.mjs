import { expect, test } from "bun:test";
import { describe as probe, typeOf, focusFacts } from "../../shell/services/keyProbe.mjs";

const field = text => ({ cursorPosition: text.length, text, toString: () => "QQuickTextInput(0x55d0)" });

test("a focused field reports its length, never its text", () => {
    const seen = probe(true, field("secret"), true);
    expect(seen).toEqual({ active: true, item: "QQuickTextInput", inside: true, editing: true, chars: 6 });
    expect(JSON.stringify(seen)).not.toContain("secret");
});

test("a focused scope is not editing", () => {
    const scope = { toString: () => "SettingsPanel_QMLTYPE_870(0x55d0)" };
    expect(probe(true, scope, true)).toEqual({ active: true, item: "SettingsPanel", inside: true, editing: false, chars: -1 });
});

test("nothing focused", () => {
    expect(probe(false, null, false)).toEqual({ active: false, item: "", inside: false, editing: false, chars: -1 });
    expect(typeOf(undefined)).toBe("");
});

const node = (props = {}) => ({ visible: true, opacity: 1, width: 40, height: 20, clip: false, children: [], parent: null,
    mapToItem: () => ({ x: 0, y: 0 }), ...props });

test("a focused control is on screen only when it and everything above it shows", () => {
    const root = node({ width: 400, height: 400 });
    const row = node({ parent: root });
    expect(focusFacts(row, "Close").shown).toBe(true);
    expect(focusFacts(node({ parent: node({ opacity: 0 }) }), "x").shown).toBe(false);
    expect(focusFacts(node({ parent: node({ visible: false }) }), "x").shown).toBe(false);
    expect(focusFacts(node({ width: 0 }), "x").shown).toBe(false);
    const clipper = node({ clip: true, width: 100, height: 100 });
    expect(focusFacts(node({ parent: clipper, mapToItem: () => ({ x: 0, y: 140 }) }), "x").shown).toBe(false);
    expect(focusFacts(node({ parent: clipper, mapToItem: () => ({ x: 0, y: 60 }) }), "x").shown).toBe(true);
    expect(focusFacts(null, "x")).toEqual({ name: "", shown: false, ring: false });
});

test("the ring is the control's own FocusRing, or the caret for a field", () => {
    const button = node();
    button.children = [{ focusOf: button, shown: true, visible: true, children: [] }];
    expect(focusFacts(button, "Save").ring).toBe(true);
    const bare = node();
    bare.children = [{ focusOf: button, shown: true, visible: true, children: [] }];
    expect(focusFacts(bare, "x").ring).toBe(false);
    expect(focusFacts(node({ cursorVisible: true, activeFocus: true }), "Search").ring).toBe(true);
});

test("a row a view gave focus counts the ring its view draws inside it", () => {
    const grid = node();
    const card = node({ parent: grid });
    card.children = [{ focusOf: grid, shown: true, visible: true, children: [] }];
    expect(focusFacts(card, "deep field").ring).toBe(true);
    const sibling = node({ parent: grid });
    grid.children = [card, sibling];
    expect(focusFacts(sibling, "earthlight").ring).toBe(false);
});

test("a list that holds the keys is ringed by its chosen row", () => {
    expect(focusFacts(node(), "Agents", true).ring).toBe(true);
    expect(focusFacts(node(), "Agents", false).ring).toBe(false);
    expect(focusFacts(null, "x", true).ring).toBe(false);
});

test("a day grid is ringed by the cursor on its chosen day, and only while that shows", () => {
    const days = node();
    const day = node({ parent: days });
    const ring = { focusOf: null, cursor: true, shown: true, visible: true, children: [] };
    day.children = [ring];
    days.children = [day];
    expect(focusFacts(days, "Days").ring).toBe(true);
    ring.shown = ring.cursor = false;
    expect(focusFacts(days, "Days").ring).toBe(false);
});
