import { describe, expect, test } from "bun:test";
import { readFileSync } from "node:fs";
import { offer, phoneStep, brief, MAX_DROP, parseDrop, classify, kindOf, readable, title, uriList, preview, keep, nameOf, parentDir, revealDirs, pathsText } from "../../shell/services/dropShelf.mjs";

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
    const many = Array.from({ length: 230 }, (_, i) => "file:///tmp/f" + i);
    const got = parseDrop(many);
    expect(MAX_DROP).toBe(200);
    expect(got.length).toBe(200);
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
    expect(kindOf("/x.HEIF")).toBe("image");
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
  test("keep: new after old, once each, the newest 200", () => {
    expect(keep(["/a", "/b"], ["/b", "/c"])).toEqual(["/a", "/b", "/c"]);
    const lots = Array.from({ length: 205 }, (_, i) => "/f" + i);
    expect(keep([], lots)).toEqual(lots.slice(5));
  });
  test("parentDir, revealDirs and pathsText support multi-file shelf actions", () => {
    expect(parentDir("/home/a/docs/spec.pdf")).toBe("/home/a/docs");
    expect(parentDir("/home/a/dir/")).toBe("/home/a");
    expect(parentDir("/file.txt")).toBe("/");
    expect(parentDir("relative")).toBe("");
    expect(revealDirs(["/a/one.png", "/a/two.png", "/b/three.pdf", "/c/four.txt", "/d/five.txt"])).toEqual(["/a", "/b", "/c"]);
    expect(pathsText(["/a/one.png", "/b/two.pdf"])).toBe("/a/one.png\n/b/two.pdf");
  });
});

describe("the shelf uses it", () => {
  const read = (/** @type {string} */ f) => readFileSync(new URL("../../" + f, import.meta.url), "utf8");
  test("DropShelf reads drops with parseDrop, words not tools", () => {
    const src = read("shell/modules/island/DropShelf.qml") + read("shell/modules/island/DropShelfWords.qml");
    const island = read("shell/services/Island.qml");
    expect(src).toContain("services/dropShelf.mjs");
    expect(src).toContain("kuwai-ocr");
    expect(src).toContain("CommitPill");
    expect(src).toContain('shelf.files.length > 1 ? "Copy paths" : "Copy path"');
    expect(src).toContain("shelf.revealFiles()");
    const card = read("shell/services/PhoneTransfer.qml");
    expect(read("shell/modules/island/PhoneShare.qml")).not.toContain("Process {");
    expect(card).toContain("if (hidden && !accepted) cancel()");
    expect(card).toContain("!worker.running && !rearm.running && !linger.running");
    expect(card).toContain("Shelf.phoneStep(stage, event.state)");
    expect(src).toContain('if (phase === "computer" && phone) phone.reset()');
    expect(card).toContain('"--pdeathsig", "KILL", "--", "python3", Island.shelfHelper, "phone"');
    expect(src).toContain("Saver.sessionAway || Notifs.sharing");
    expect(src).toContain("if (blocked && open) close()");
    expect(card).toContain("worker.running = false");
    expect(src).not.toContain('"Sent to phone"');
    expect(island).toContain('Paths.stateHome + "/kuwai/drop-shelf.json"');
    expect(src).not.toMatch(/"[^"]*\b(OCR|tesseract|pdftotext)\b[^"]*"/);
    expect(src).not.toContain("interval: 12000");
  });
  test("the type check covers it", () => {
    expect(read("tsconfig.check.json")).toContain('"shell/services/dropShelf.mjs"');
  });
});

test("plain text cannot turn into a request for a local file", () => {
  for (const text of ["/etc/passwd", "file:///secret", "https://example.org", "hello"]) {
    expect(offer([], text)).toEqual({ paths: [], text });
  }
  expect(offer(["file:///tmp/mine"], "/also/steal")).toEqual({ paths: ["/tmp/mine"], text: "" });
  expect(offer(["https://example.org"], "")?.text).toBe("https://example.org");
  expect(offer(Array.from({ length: 201 }, (_, i) => "file:///tmp/" + i), "")).toBeNull();
});

test("trust, consent and a complete byte stream come before success", () => {
  for (const path of ["loading trust trust scan ask receiving done", "loading trust scan ask receiving done", "loading trust scan allow sending done",
    "loading trust pair verify waiting pin waiting sending done", "loading trust scan ask refused"]) {
    const stages = path.split(" ");
    for (let i = 1; i < stages.length; i++) expect(phoneStep(stages[i-1], stages[i])).toBe(true);
  }
  for (const state of ["", "loading", "scan", "refused", "failed", "done", "waiting"]) {
    expect(phoneStep(state, "done")).toBe(false);
    expect(phoneStep(state, "sending")).toBe(state === "waiting");
  }
});

test("paired shortcuts still wait for the correct receiver", () => {
  for (const steps of ["loading trusted finding blocked blocked finding waiting sending done",
    "loading selected trusted waiting sending done", "loading selected trust picker finding waiting sending done",
    "loading trust listening ask receiving done", "loading listening receiving done", "loading trusted picker waiting refused"]) {
    const states = steps.split(" ");
    for (let i = 1; i < states.length; i++) expect(phoneStep(states[i - 1], states[i])).toBe(true);
  }
  for (const stage of ["selected", "trusted", "picker", "finding", "blocked", "listening", "ask"]) {
    expect(phoneStep(stage, "done")).toBe(false);
  }
  expect(phoneStep("ask", "listening")).toBe(true);
  expect(phoneStep("ask", "ask")).toBe(false);
});

test("a long file name keeps its real ending in view", () => {
  expect(brief("Coast.jpg")).toBe("Coast.jpg");
  const name = brief("holiday photo.jpg" + " ".repeat(40) + "x".repeat(100) + ".sh");
  expect(name.startsWith("holiday photo.jpg x")).toBe(true);
  expect(name.endsWith(".sh")).toBe(true);
  expect(Array.from(name).length).toBe(61);
});
