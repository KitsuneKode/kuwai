import { expect, test } from "bun:test";
import { readFileSync } from "node:fs";
import * as KC from "../../shell/services/keychord.mjs";
import * as SM from "../../shell/services/shortcutMeta.mjs";

const src = readFileSync(new URL("../../shell/modules/island/WelcomePanel.qml", import.meta.url), "utf8");
const KeyBinds = { capsFor: (/** @type {string} */ aid) => KC.caps(aid) };
const expr = (/** @type {string} */ name) => new RegExp(`readonly property var ${name}: ([\\s\\S]*?)\\n    (?=readonly|function|property)`).exec(src)[1];
const scope = {};
const value = (/** @type {string} */ name) => Function("KeyBinds", "SM", "scope", `with (scope) { return ${expr(name)}; }`)(KeyBinds, SM, scope);

test("first run shows four unique shortcuts and keeps Essentials on the release page", () => {
    scope.essentialWords = value("essentialWords");
    const chords = value("chords"), essentials = value("essentials");
    expect(chords.length).toBe(4);
    expect(essentials.length).toBe(SM.ESSENTIALS.length);
    for (const list of [chords, essentials]) {
        const shown = list.map(e => e.keys.join("+"));
        expect(new Set(shown).size).toBe(shown.length);
    }
    expect(essentials.map(e => e.keys.join("+"))).toContain("Super+Ctrl+A");
    expect(chords.map(e => e.keys.join("+"))).toContain("Super+/");
    expect(src).toContain("model: wp.first ? wp.chords : []");
    expect(src).toContain("model: wp.first ? [] : wp.essentials");
    expect(src.match(/Toggle \{/g)).toHaveLength(2);
    expect(src.match(/Ui\.Button \{/g)).toHaveLength(2);
    expect(src).toContain('label: "Done", run: () => Island.close()');
    expect(src).not.toContain("Keys.on");
});
