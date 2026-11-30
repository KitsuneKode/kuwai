import { describe, expect, test } from "bun:test";
import { readFileSync } from "node:fs";

const read = p => readFileSync(new URL("../../" + p, import.meta.url), "utf8");

describe("PipeWire's node list is read a turn after it changes, never inside its signals", () => {
    test("Activities keeps the one settled copy", () => {
        const src = read("shell/services/Activities.qml");
        expect(src).toContain("function onValuesChanged() { Qt.callLater(root.takeNodes); }");
        expect(src.match(/Pipewire\.nodes\.values/g) || []).toHaveLength(1);
    });
    test("the OSD reads the settled copy", () => {
        expect(read("shell/modules/osd/Osd.qml")).not.toContain("Pipewire.nodes.values");
    });
});
