import { describe, expect, test } from "bun:test";
import { readdirSync, readFileSync, statSync } from "node:fs";
import { join, relative } from "node:path";
import { fileURLToPath } from "node:url";

const root = fileURLToPath(new URL("../../", import.meta.url));
const read = p => readFileSync(join(root, p), "utf8");

function walkQml(dir, out = []) {
    for (const entry of readdirSync(dir)) {
        const full = join(dir, entry);
        if (statSync(full).isDirectory()) walkQml(full, out);
        else if (entry.endsWith(".qml")) out.push(relative(root, full));
    }
    return out;
}

function stripComments(src) {
    return src.replace(/\/\*[\s\S]*?\*\//g, "").replace(/\/\/.*$/gm, "");
}

describe("PipeWire's lists and defaults are read a turn after they change, never inside its signals", () => {
    test("PwState takes lists and defaults after the change, not during it", () => {
        const src = read("shell/services/PwState.qml");
        expect(src).toContain("function onValuesChanged() { Qt.callLater(root.take); }");
        expect(src).toContain("function onDefaultAudioSinkChanged() { Qt.callLater(root.takeDefaults); }");
        expect(src).toContain("function onDefaultAudioSourceChanged() { Qt.callLater(root.takeDefaults); }");
        expect(src).toContain("function onPreferredDefaultAudioSinkChanged() { Qt.callLater(root.takeDefaults); }");
    });
    for (const file of walkQml(join(root, "shell"))) {
        if (file === "shell/services/PwState.qml") continue;
        test(file + " reads PwState, not Pipewire's live lists or defaults", () => {
            const code = stripComments(read(file));
            expect(code).not.toContain("Pipewire.nodes.values");
            expect(code).not.toContain("Pipewire.linkGroups.values");
            expect(code).not.toMatch(/Pipewire\.defaultAudioSink\b/);
            expect(code).not.toMatch(/Pipewire\.defaultAudioSource\b/);
            expect(code).not.toMatch(/Pipewire\.preferredDefaultAudioSink\b(?!\s*=)/);
        });
    }
});
