import { describe, expect, test } from "bun:test";
import { readFileSync } from "node:fs";

const read = p => readFileSync(new URL("../../" + p, import.meta.url), "utf8");

describe("PipeWire's lists are read a turn after they change, never inside its signals", () => {
    test("PwState takes the copy after the change, not during it", () => {
        const src = read("shell/services/PwState.qml");
        expect(src).toContain("function onValuesChanged() { Qt.callLater(root.take); }");
    });
    for (const file of ["shell/services/Activities.qml", "shell/services/Outputs.qml", "shell/services/AudioRoute.qml",
                        "shell/modules/osd/Osd.qml", "shell/modules/notifications/SoundView.qml",
                        "shell/modules/voxtype/VoxTarget.qml", "shell/services/DictationLive.qml"]) {
        test(file + " reads PwState, not Pipewire's live lists", () => {
            const src = read(file);
            expect(src).not.toContain("Pipewire.nodes.values");
            expect(src).not.toContain("Pipewire.linkGroups.values");
        });
    }
});
