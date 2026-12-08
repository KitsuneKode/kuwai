import { describe, expect, test } from "bun:test";
import { readFileSync } from "node:fs";
import { savedFile } from "../../shell/services/links.mjs";

const read = p => readFileSync(new URL("../../" + p, import.meta.url), "utf8");

describe("a file a notification may open", () => {
  test("an absolute path to a picture", () => {
    expect(savedFile("/home/me/Pictures/Screenshots/Screenshot_20261208_101010_ab12.png")).toBe("/home/me/Pictures/Screenshots/Screenshot_20261208_101010_ab12.png");
    expect(savedFile("/home/me/it's, a ü/shot [1].JPG")).toBe("/home/me/it's, a ü/shot [1].JPG");
    expect(savedFile("/tmp/x.webp")).toBe("/tmp/x.webp");
  });

  test("never a link, a program, a desktop entry, a relative or climbing path", () => {
    for (const bad of ["https://x.invalid/a.png", "file:///home/a.png", "relative.png", "/home/me/app.desktop", "/usr/bin/sh",
                       "/home/me/../../etc/a.png", "/home/./a.png", "/home/a.png\n/usr/bin/sh", "/a\0.png", "", null, undefined, 7])
      expect(savedFile(bad)).toBe("");
  });
});

describe("a saved screenshot's notification", () => {
  const notifs = read("shell/services/Notifs.qml");
  const adapters = read("shell/services/NotifAdapters.qml");
  const item = read("shell/services/NotifItem.qml");
  const card = read("shell/modules/notifications/NotifCard.qml");

  test("carries its file from the x-kuwai-file hint, checked", () => {
    expect(adapters).toContain('out.file = Links.savedFile(n.hints && n.hints["x-kuwai-file"]);');
    expect(item).toContain('file = a.file || "";');
  });

  test("Open opens the file, Show in folder reveals it; both checked again at use", () => {
    expect(notifs).toContain("const f = Links.savedFile(item.file);");
    expect(notifs).toContain('if (id === "reveal") Apps.run([Paths.bin + "/kuwai-reveal", f]);');
    expect(notifs).toContain("else Apps.open(f);");
    expect(notifs).toContain('if ((id === "open" || id === "reveal") && openFile(item, id)) return;');
    expect(notifs).toContain('if (openFile(item, "open")) return true;');
  });

  test("a click opens it, and it keeps its buttons in history", () => {
    expect(card).toContain("item.hasDefault || !!item.file ||");
    expect(item).toContain("file ? { file, actions } : {}");
  });
});
