import { describe, expect, test } from "bun:test";
import { readFileSync } from "node:fs";

const read = p => readFileSync(new URL("../../" + p, import.meta.url), "utf8");

describe("dictation reads PipeWire's links and default source a turn after they change, never inside its signals", () => {
    test("DictationLive reads PwState's links and settled default source", () => {
        const src = read("shell/services/DictationLive.qml");
        expect(src).not.toContain("Pipewire.linkGroups.values");
        expect(src).not.toContain("Pipewire.nodes.values");
        expect(src).not.toContain("Pipewire.defaultAudioSource");
        expect(src).toContain("PwState.linkGroups.find(");
        expect(src).toContain("PwState.defaultSource");
    });
    test("the ring reads the settled copy, not PipeWire", () => {
        const src = read("shell/modules/voxtype/VoxTarget.qml");
        expect(src).not.toMatch(/Pipewire\.(linkGroups|defaultAudioSource|nodes)/);
        expect(src).toContain("return DictationLive.heardFrom(Activities.voxStreams[0]);");
    });
});
