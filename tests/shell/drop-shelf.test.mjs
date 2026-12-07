import { describe, expect, test } from "bun:test";
import { readFileSync } from "node:fs";
import { MAX_DROP, parseDrop, classify, kindOf, readable, title, uriList, preview, keep, nameOf } from "../../shell/services/dropShelf.mjs";

describe("parseDrop", () => {
  test("every file URL, decoded", () => {
    expect(parseDrop(["file:///home/a/My%20Shot.png", "file:///home/a/doc.pdf"])).toEqual(["/home/a/My Shot.png", "/home/a/doc.pdf"]);
  });
  test("localhost and a text/uri-list", () => {
    expect(parseDrop([], "# a comment\r\nfile://localhost/tmp/x.txt\r\nfile:///tmp/y%2Fz\r\n")).toEqual(["/tmp/x.txt", "/tmp/y/z"]);
  });
  test("urls and text together, each once", () => {
    expect(parseDrop(["file:///tmp/a.png"], "file:///tmp/a.png\nfile:///tmp/b.png")).toEqual(["/tmp/a.png", "/tmp/b.png"]);
    expect(parseDrop(["file:///tmp/dir/", "file:///tmp/dir"])).toEqual(["/tmp/dir/"]);
  });
  test("bad escapes stay as written", () => {
    expect(parseDrop(["file:///tmp/100%.png"])).toEqual(["/tmp/100%.png"]);
  });
  test("not files: web links, relative names, NUL, empty", () => {
    expect(parseDrop(["https://example.com/a.png", "a.png", "file:///tmp/a%00b", "", null], "hello")).toEqual([]);
  });
  test("plain absolute paths count", () => {
    expect(parseDrop([], "/tmp/a\n/tmp//b")).toEqual(["/tmp/a", "/tmp/b"]);
  });
  test("at most MAX_DROP", () => {
    const many = Array.from({ length: 30 }, (_, i) => "file:///tmp/f" + i);
    const got = parseDrop(many);
    expect(MAX_DROP).toBe(20);
    expect(got.length).toBe(20);
    expect(got[19]).toBe("/tmp/f19");
  });
  test("a single URL that isn't in an array", () => {
    expect(parseDrop("file:///tmp/one.jpg")).toEqual(["/tmp/one.jpg"]);
  });
});

describe("classify", () => {
  test("one file is its kind", () => {
    expect(classify(["/a/b.PNG"])).toBe("image");
    expect(classify(["/a/b.pdf"])).toBe("pdf");
    expect(classify(["/a/b.zip"])).toBe("file");
    expect(classify(["/a/b/"])).toBe("folder");
    expect(classify(["/a/b"], p => p === "/a/b")).toBe("folder");
  });
  test("more than one is many; none is none", () => {
    expect(classify(["/a.png", "/b.png"])).toBe("many");
    expect(classify([])).toBe("none");
  });
  test("kinds", () => {
    expect(kindOf("/x.jpeg")).toBe("image");
    expect(kindOf("/x.pdf.txt")).toBe("file");
  });
});

describe("what the shelf says and does", () => {
  test("readable: images and PDFs only", () => {
    expect(readable(["/a.png", "/b.txt", "/c.pdf", "/d/"])).toEqual(["/a.png", "/c.pdf"]);
  });
  test("title", () => {
    expect(title(["/home/a/shot.png"])).toBe("shot.png");
    expect(title(["/a.png", "/b.png"])).toBe("2 images");
    expect(title(["/a.pdf", "/b.pdf", "/c.pdf"])).toBe("3 PDFs");
    expect(title(["/a.png", "/b.pdf"])).toBe("2 files");
    expect(title(["/a/", "/b/"])).toBe("2 folders");
    expect(title([])).toBe("");
    expect(nameOf("/home/a/dir/")).toBe("dir");
  });
  test("uriList encodes each path", () => {
    expect(uriList(["/tmp/a b.png", "/tmp/c#d"])).toBe("file:///tmp/a%20b.png\r\nfile:///tmp/c%23d\r\n");
    expect(parseDrop([], uriList(["/tmp/a b.png", "/tmp/ü"]))).toEqual(["/tmp/a b.png", "/tmp/ü"]);
  });
  test("preview: the first three lines with words", () => {
    expect(preview("one  \n\n two\nthree\nfour")).toBe("one\n two\nthree");
    expect(preview("")).toBe("");
  });
  test("keep: new after old, once each, the newest 20", () => {
    expect(keep(["/a", "/b"], ["/b", "/c"])).toEqual(["/a", "/b", "/c"]);
    const lots = Array.from({ length: 25 }, (_, i) => "/f" + i);
    expect(keep([], lots)).toEqual(lots.slice(5));
  });
});

describe("the shelf uses it", () => {
  const read = (/** @type {string} */ f) => readFileSync(new URL("../../" + f, import.meta.url), "utf8");
  test("DropShelf reads drops with parseDrop, words not tools", () => {
    const src = read("shell/modules/island/DropShelf.qml");
    expect(src).toContain("services/dropShelf.mjs");
    expect(src).toContain("kuwai-ocr");
    expect(src).toContain("CommitPill");
    expect(src).not.toMatch(/"[^"]*\b(OCR|tesseract|pdftotext)\b[^"]*"/);
    expect(src).not.toContain("interval: 12000");
  });
  test("the type check covers it", () => {
    expect(read("tsconfig.check.json")).toContain('"shell/services/dropShelf.mjs"');
  });
});
