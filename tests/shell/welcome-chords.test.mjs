import { expect, test } from "bun:test";
import { readFileSync } from "node:fs";
import { functions } from "../helpers/qml.mjs";
import * as KC from "../../shell/services/keychord.mjs";
import * as SM from "../../shell/services/shortcutMeta.mjs";

const src = readFileSync(new URL("../../shell/modules/island/WelcomePanel.qml", import.meta.url), "utf8");
const KeyBinds = { capsFor: (/** @type {string} */ aid) => KC.caps(aid) };
const expr = (/** @type {string} */ name) => new RegExp(`readonly property var ${name}: ([\\s\\S]*?)\\n    (?=readonly|function|property)`).exec(src)[1];
const scope = {};
const value = (/** @type {string} */ name) => Function("KeyBinds", "SM", "scope", `with (scope) { return ${expr(name)}; }`)(KeyBinds, SM, scope);

test("the first welcome lists each shortcut once: Essentials leaves out the four keys above it", () => {
    const { unshown } = functions("shell/modules/island/WelcomePanel.qml", ["unshown"], {});
    scope.essentialWords = value("essentialWords");
    const chords = value("chords"), essentials = value("essentials");
    expect(chords.length).toBe(4);
    expect(essentials.length).toBe(SM.ESSENTIALS.length);
    const shown = unshown(essentials, chords).concat(chords).map(e => e.keys.join("+"));
    expect(new Set(shown).size).toBe(shown.length);
    expect(shown).toContain("Super+Ctrl+A");
    expect(shown).toContain("Super+/");
    expect(src).toContain("readonly property var essentialsShown: first ? unshown(essentials, chords) : essentials");
});
