import { expect, test } from "bun:test";
import { readFileSync } from "node:fs";

const read = (p) => readFileSync(new URL("../../shell/" + p, import.meta.url), "utf8");

test("one search field: / and Ctrl+F take it, Esc clears before it lets the panel close", () => {
    const f = read("components/ui/SearchField.qml");
    expect(f).toMatch(/function claims\(event\)[\s\S]*Qt\.Key_F[\s\S]*event\.text === "\/"/);
    expect(f).toMatch(/function shortcut\(event\) \{\n\s*if \(input\.activeFocus \|\| !claims\(event\)\) return false;/);
    expect(f).toMatch(/f\.keyPressed\(event\);\n\s*if \(event\.accepted \|\| Readline\.handleKey\(input, event\)\) return;\n\s*if \(event\.key === Qt\.Key_Escape && input\.text !== ""\) \{\n\s*input\.text = "";\n\s*event\.accepted = true;/);
    expect(f).not.toMatch(/\b\d+px\b|#[0-9a-fA-F]{3,8}\b/);
});

test("Settings and the center use it, and keep their search as the field's input", () => {
    const s = read("modules/island/SettingsPanel.qml");
    expect(s).toContain("SearchField {\n            id: searchBox");
    expect(s).toContain("readonly property Item search: searchBox.input");
    expect(s).toContain("if (searchBox.shortcut(event)) return;");
    expect(s).not.toMatch(/TextInput \{\s*id: search\b/);
    const c = read("modules/notifications/CenterContent.qml");
    expect(c).toContain("Ui.SearchField {\n        id: searchBox");
    expect(c).toContain("readonly property Item search: searchBox.input");
    expect(c).not.toMatch(/TextInput \{\s*id: search\b/);
});

test("the island's center focuses its first control by asking, not with a made-up key", () => {
    const p = read("modules/island/CenterPanel.qml");
    expect(p).toContain("function focusFirstResult()");
    expect(p).not.toMatch(/key\(\{ key: Qt\.Key_Down \}/);
    expect(read("modules/notifications/DisplayView.qml")).toMatch(/function focusFirst\(\) \{\n\s*quietFocus = true;/);
});

test("panels ask the island how much room they have", () => {
    expect(read("services/Island.qml")).toContain("function room(inStrip) { return Theme.panelMaxH - (inStrip ? Theme.sp(34) : 0); }");
    for (const f of ["SweepPanel", "SystemPanel", "SettingsPanel", "CenterPanel", "CleanupPanel"])
        expect(read("modules/island/" + f + ".qml"), f).toContain("Island.room(");
});
