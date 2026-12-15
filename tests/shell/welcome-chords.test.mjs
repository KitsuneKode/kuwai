import { expect, test } from "bun:test";
import { readFileSync } from "node:fs";
import { functions } from "../helpers/qml.mjs";

const src = readFileSync(new URL("../../shell/modules/island/WelcomePanel.qml", import.meta.url), "utf8");
const list = name => Function("return " + new RegExp(`readonly property var ${name}: (\\[[\\s\\S]*?\\n    \\])`).exec(src)[1])();

test("the first welcome lists each shortcut once: Essentials leaves out the four keys above it", () => {
    const { unshown } = functions("shell/modules/island/WelcomePanel.qml", ["unshown"], {});
    const chords = list("chords"), essentials = list("essentials");
    const shown = unshown(essentials, chords).concat(chords).map(e => e.keys.join("+"));
    expect(new Set(shown).size).toBe(shown.length);
    expect(shown).toContain("Super+Ctrl+A");
    expect(src).toContain("readonly property var essentialsShown: first ? unshown(essentials, chords) : essentials");
});
