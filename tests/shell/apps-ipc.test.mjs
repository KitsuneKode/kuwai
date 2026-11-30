import { describe, expect, test } from "bun:test";
import { readFileSync } from "node:fs";

const island = readFileSync(new URL("../../shell/services/Island.qml", import.meta.url), "utf8");
const handler = island.slice(island.indexOf('target: "apps"'), island.indexOf('target: "island"'));

describe("apps open over IPC (shuush's voice commands)", () => {
    test("the target exists with one string argument and a yes or no", () => {
        expect(island).toMatch(/IpcHandler \{\s*target: "apps"/);
        expect(handler).toContain("function open(desktopId: string): bool");
    });
    test("only an exact, shown entry with a command is opened, through Apps.launch", () => {
        expect(handler).toContain("entry.id !== desktopId");
        expect(handler).toContain("entry.noDisplay");
        expect(handler).toContain("!entry.command.length");
        expect(handler).toContain("Apps.launch(entry)");
        expect(handler).not.toMatch(/execDetached|Process|"sh"/);
    });
});
