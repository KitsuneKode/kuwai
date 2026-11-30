import { describe, expect, test } from "bun:test";
import { readFileSync } from "node:fs";

const read = p => readFileSync(new URL("../../" + p, import.meta.url), "utf8");

describe("dictation reads PipeWire's links and default source a turn after they change, never inside its signals", () => {
    test("DictationLive keeps the one settled copy", () => {
        const src = read("shell/services/DictationLive.qml");
        expect(src).toContain("function onValuesChanged() { Qt.callLater(root.takeLinks); }");
        expect(src).toContain("function onDefaultAudioSourceChanged() { Qt.callLater(root.takeLinks); }");
        expect(src.match(/Pipewire\.linkGroups\.values/g) || []).toHaveLength(1);
        expect(src.match(/Pipewire\.defaultAudioSource/g) || []).toHaveLength(1);
        expect(src).toContain("function takeLinks() { root.pwLinks = Pipewire.linkGroups.values.slice(); root.pwSource = Pipewire.defaultAudioSource; }");
    });
    test("the ring reads the settled copy, not PipeWire", () => {
        const src = read("shell/modules/voxtype/VoxTarget.qml");
        expect(src).not.toMatch(/Pipewire\.(linkGroups|defaultAudioSource|nodes)/);
        expect(src).toContain("return DictationLive.heardFrom(Activities.voxStreams[0]);");
    });
});
