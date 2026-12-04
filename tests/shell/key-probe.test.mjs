import { expect, test } from "bun:test";
import { describe as probe, typeOf } from "../../shell/services/keyProbe.mjs";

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
