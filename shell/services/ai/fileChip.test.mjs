import { expect, test } from "bun:test";
import { readFileSync } from "node:fs";
import { join } from "node:path";
import { chipPath, chipUri, fileUri } from "./fileChip.mjs";

const BOX = "/home/u/Depot/kuwai-sandbox/c1";
const HOME = "/home/u";

test("sandbox-relative paths land inside the chat's folder", () => {
    expect(chipPath("a.py", BOX, HOME)).toBe(BOX + "/a.py");
    expect(chipPath("./src/a.py", BOX, HOME)).toBe(BOX + "/src/a.py");
    expect(chipPath("/work/c1/src/a.py", BOX, HOME)).toBe(BOX + "/src/a.py");
    expect(chipPath("/work/src/a.py", BOX, HOME)).toBe(BOX + "/src/a.py");
    expect(chipPath("/work/a.py", BOX, HOME)).toBe(BOX + "/a.py");
    expect(chipPath("src//a.py", BOX + "/", HOME)).toBe(BOX + "/src/a.py");
});

test("dot-dot, NUL and line breaks are refused", () => {
    for (const bad of ["../a.py", "src/../../x", "/work/c1/../c2/a.py", "/work/../etc/passwd",
                       "~/../other/a", "/home/u/../../etc/shadow", "a\0b", "a\nb", "a\rb", "", "  ", ".", "/work/c1/", "/work"])
        expect(chipPath(bad, BOX, HOME)).toBe("");
    expect(chipPath(null, BOX, HOME)).toBe("");
    expect(chipPath(undefined, BOX, HOME)).toBe("");
});

test("launchers and executables are never opened", () => {
    for (const bad of ["evil.desktop", "x.DESKTOP", "run.sh", "/work/c1/setup.bash", "~/bin/tool.AppImage", "/tmp/a.exe", "a.jar", "p.flatpakref"])
        expect(chipPath(bad, BOX, HOME)).toBe("");
    expect(chipPath("notes.desktop.txt", BOX, HOME)).toBe(BOX + "/notes.desktop.txt");
});

test("approved host paths are opened where they are", () => {
    expect(chipPath("~/notes/today.md", BOX, HOME)).toBe("/home/u/notes/today.md");
    expect(chipPath("/home/u/notes/today.md", BOX, HOME)).toBe("/home/u/notes/today.md");
    expect(chipPath("/etc/hosts", BOX, HOME)).toBe("/etc/hosts");
    expect(chipPath(BOX + "/a.py", BOX, HOME)).toBe(BOX + "/a.py");
    expect(chipPath("~other/x", BOX, HOME)).toBe("");
    expect(chipPath("~/x", BOX, "")).toBe("");
    expect(chipPath("~", BOX, HOME)).toBe("");
});

test("without a real sandbox folder nothing opens", () => {
    expect(chipPath("a.py", "", HOME)).toBe("");
    expect(chipPath("a.py", "relative/box", HOME)).toBe("");
    expect(chipPath("a.py", "/home/u/../box", HOME)).toBe("");
});

test("the URI is percent-encoded per segment", () => {
    expect(fileUri("/a b/c#d?e%f.txt")).toBe("file:///a%20b/c%23d%3Fe%25f.txt");
    expect(chipUri("my file#1.md", BOX, HOME)).toBe("file://" + BOX + "/my%20file%231.md");
    expect(chipUri("~/Documents/naïve.txt", BOX, HOME)).toBe("file:///home/u/Documents/na%C3%AFve.txt");
    expect(chipUri("../x", BOX, HOME)).toBe("");
});

test("ChatMessage opens file chips only through chipUri", () => {
    const qml = readFileSync(join(import.meta.dir, "../../modules/assistant/ai/ChatMessage.qml"), "utf8");
    expect(qml).toContain("FileChip.chipUri(");
    expect(qml).not.toMatch(/"file:\/\/"\s*\+\s*OllamaService\.sandboxDir\(\)\s*\+\s*"\/"/);
});
