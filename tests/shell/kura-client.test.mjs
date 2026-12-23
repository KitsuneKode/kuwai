import { describe, expect, test } from "bun:test";
import { readFileSync } from "node:fs";
import * as K from "../../shell/services/kuraClient.mjs";
import { functions } from "../helpers/qml.mjs";
import { surface } from "../helpers/surfaces.mjs";

const read = p => readFileSync(new URL("../../" + p, import.meta.url), "utf8");

const HELLO = '{"caps":["query","chips","thumbs","opened","dups"],"kura":1}';
const RESULT = JSON.stringify({
  op: "result", id: 7,
  chips: [
    { id: "kind:pdf", kind: "kind", label: "Type: pdf", raw: "pdf", span: [0, 3] },
    { id: "origin:whatsapp", kind: "origin", label: "From: whatsapp", raw: "from whatsapp", span: [4, 17] }
  ],
  hits: [
    { id: 95, kind: "pdf", match: { field: "name", ranges: [[0, 4]] }, mime: "application/pdf", mtime: 1796671127,
      name: "Combined.pdf", origin: { kind: "whatsapp", label: "WhatsApp", url: "folder://whatsapp" }, origin_label: "WhatsApp",
      path: "/home/a/Downloads/Whatsapp/Combined.pdf", score: 9.8, size: 1286103, snippet: "APSC <b>notes</b>", thumb: "/home/a/.cache/thumbnails/large/5c.png" },
    { id: 96, kind: "pdf", match: { field: "snippet", ranges: [[0, 4]] }, mime: "application/pdf", mtime: 1, name: "",
      origin: null, origin_label: "", path: "/home/a/b.pdf", score: 1, size: 1, snippet: "", thumb: null },
    { id: 97, path: "relative/c.pdf" },
    { id: 98, path: "/home/a/bad\nname.pdf" }
  ]
});

describe("the protocol", () => {
  test("the hello names version 1 and what it can do", () => {
    const ev = K.parseLine(HELLO);
    expect(K.parseLine(HELLO.replace("kura", "shiori"))).toEqual(ev);
    expect(ev).toEqual({ op: "hello", version: 1, caps: ["query", "chips", "thumbs", "opened", "dups"] });
    expect(K.speaks(/** @type {any} */ (ev))).toBe(true);
    expect(K.speaks({ op: "hello", version: 2, caps: ["query"] })).toBe(false);
    expect(K.speaks({ op: "hello", version: 1, caps: [] })).toBe(false);
  });

  test("a result keeps its chips and only hits with a safe absolute path", () => {
    const ev = /** @type {any} */ (K.parseLine(RESULT));
    expect(ev.op).toBe("result");
    expect(ev.id).toBe(7);
    expect(ev.chips.map(c => c.id)).toEqual(["kind:pdf", "origin:whatsapp"]);
    expect(ev.hits.map(h => h.id)).toEqual([95, 96]);
    const [a, b] = ev.hits;
    expect(a.originLabel).toBe("WhatsApp");
    expect(a.origin).toEqual({ kind: "whatsapp", label: "WhatsApp", url: "folder://whatsapp" });
    expect(a.field).toBe("name");
    expect(a.ranges).toEqual([[0, 4]]);
    expect(a.thumb).toBe("/home/a/.cache/thumbnails/large/5c.png");
    expect(b.name).toBe("b.pdf");
    expect(b.thumb).toBe("");
    expect(b.origin).toBe(null);
  });

  test("thumbs, dups and errors", () => {
    expect(K.parseLine('{"op":"thumb","id":3,"hitId":9,"file":"/t/x.png"}')).toEqual({ op: "thumb", id: 3, hitId: 9, file: "/t/x.png" });
    expect(K.parseLine('{"op":"thumb","id":3,"hitId":9,"file":"x.png"}')).toBe(null);
    expect(K.parseLine('{"op":"dups","id":2,"path":"/a","paths":["/b","/a","rel","/c"]}')).toEqual({ op: "dups", id: 2, path: "/a", paths: ["/b", "/c"] });
    expect(K.parseLine('{"message":"unknown variant","op":"error"}')).toEqual({ op: "error", id: 0, path: "", message: "unknown variant" });
  });

  test("structured failures keep request identity and never turn into empty results", () => {
    for (const error of [{ message: "Index busy", detail: "/private" }, "Index busy"]) {
      const result = K.parseLine(JSON.stringify({ op: "result", id: 9, hits: [], error }));
      expect(result).toEqual({ op: "error", id: 9, path: "", message: "Index busy" });
    }
    expect(K.parseLine('{"op":"result","id":7,"message":"Try again"}')).toMatchObject({ op: "error", id: 7, message: "Try again" });
    expect(K.parseLine('{"op":"dups","id":9,"path":"/a","error":true}')).toMatchObject({ op: "error", id: 9, path: "/a" });
  });

  test("anything else is ignored", () => {
    for (const bad of ["", "   ", "not json", "[1,2]", "null", '{"op":"nope"}', 42, null])
      expect(K.parseLine(/** @type {any} */ (bad))).toBe(null);
  });

  test("requests are one JSON line each, the text composed from the folded chips", () => {
    const folded = [{ id: "kind:pdf", kind: "kind", label: "Type: pdf", raw: "pdf", span: [0, 0] }];
    const line = K.queryLine(4, folded, "report", ["date:today"]);
    expect(line.endsWith("\n")).toBe(true);
    expect(JSON.parse(line)).toEqual({ op: "query", id: 4, text: "pdf report", scope: "all", removed: ["date:today"], limit: 40 });
    expect(JSON.parse(K.openedLine("/a b/c"))).toEqual({ op: "opened", path: "/a b/c" });
    expect(K.openedLine("rel")).toBe("");
    expect(JSON.parse(K.dupsLine(9, "/x"))).toEqual({ op: "dups", id: 9, path: "/x" });
  });
});

describe("chips fold out of the text and back", () => {
  const pdf = { id: "kind:pdf", kind: "kind", label: "Type: pdf", raw: "pdf", span: [0, 3] };
  const wa = { id: "origin:whatsapp", kind: "origin", label: "From: whatsapp", raw: "from whatsapp", span: [4, 17] };

  test("a finished word becomes a chip and leaves the field", () => {
    const f = K.fold([pdf, wa], [], "pdf from whatsapp ", 18);
    expect(f.changed).toBe(true);
    expect(f.folded.map(c => c.id)).toEqual(["kind:pdf", "origin:whatsapp"]);
    expect(f.field).toBe("");
    expect(f.cursor).toBe(0);
  });

  test("the word under the caret stays text until it is finished", () => {
    const f = K.fold([pdf], [], "pdf", 3);
    expect(f.changed).toBe(false);
    expect(f.field).toBe("pdf");
    const g = K.fold([pdf, wa], [], "pdf from whatsapp", 17);
    expect(g.folded.map(c => c.id)).toEqual(["kind:pdf"]);
    expect(g.field).toBe("from whatsapp");
    expect(g.cursor).toBe(13);
  });

  test("spans count from the folded prefix, and text around a chip is kept", () => {
    const folded = [{ ...pdf, span: [0, 0] }];
    const today = { id: "date:today", kind: "date", label: "Today", raw: "today", span: [11, 16] };
    const f = K.fold([pdf, today], folded, "report today notes", 18);
    expect(f.folded.map(c => c.id)).toEqual(["kind:pdf", "date:today"]);
    expect(f.field).toBe("report notes");
    expect(f.cursor).toBe(12);
  });

  test("a span that doesn't match the text is not trusted", () => {
    const off = { ...pdf, span: [1, 4] };
    expect(K.fold([off], [], "pdf foo", 7).changed).toBe(false);
  });

  test("a chip inside a word is not folded", () => {
    const mid = { id: "kind:code", kind: "kind", label: "Type: code", raw: "code", span: [3, 7] };
    expect(K.fold([mid], [], "barcode x", 9).changed).toBe(false);
  });

  test("backspace at the start unfolds the last chip back into text", () => {
    const u = K.unfoldLast([pdf, wa], "report");
    expect(u && u.folded.map(c => c.id)).toEqual(["kind:pdf"]);
    expect(u && u.field).toBe("from whatsapp report");
    expect(u && u.cursor).toBe("from whatsapp".length);
    expect(K.unfoldLast([], "x")).toBe(null);
    const again = K.fold([{ ...wa, span: [4, 17] }], [pdf], "from whatsapp report", 13);
    expect(again.changed).toBe(false);
  });

  test("removing a chip remembers its id once", () => {
    const r = K.removeChip([pdf, wa], ["x"], "kind:pdf");
    expect(r.folded.map(c => c.id)).toEqual(["origin:whatsapp"]);
    expect(r.removed).toEqual(["x", "kind:pdf"]);
    expect(K.removeChip(r.folded, r.removed, "kind:pdf").removed).toEqual(["x", "kind:pdf"]);
  });

  test("a quick-add word lands at the end with a space after it, never twice", () => {
    expect(K.addWord([], "pdf", "report")).toBe("report pdf ");
    expect(K.addWord([], "pdf", "")).toBe("pdf ");
    expect(K.addWord([pdf], "PDF", "x")).toBe("x");
  });
});

describe("layout and keys", () => {
  test("images and screenshots switch to the grid; Tab overrides it", () => {
    expect(K.wantsGrid([{ id: "kind:image", kind: "kind", label: "", raw: "", span: [0, 0] }])).toBe(true);
    expect(K.wantsGrid([{ id: "kind:screenshot", kind: "kind", label: "", raw: "", span: [0, 0] }])).toBe(true);
    expect(K.wantsGrid([{ id: "kind:pdf", kind: "kind", label: "", raw: "", span: [0, 0] }])).toBe(false);
    expect(K.layout(true, null)).toBe("grid");
    expect(K.layout(true, false)).toBe("list");
    expect(K.layout(false, true)).toBe("grid");
  });

  test("stepping a list and a grid stays inside it", () => {
    expect(K.step("down", 0, 5)).toBe(1);
    expect(K.step("down", 4, 5)).toBe(4);
    expect(K.step("up", 0, 5)).toBe(0);
    expect(K.step("down", -1, 5)).toBe(0);
    expect(K.step("down", 1, 10, { cols: 4 })).toBe(5);
    expect(K.step("up", 5, 10, { cols: 4 })).toBe(1);
    expect(K.step("right", 9, 10, { cols: 4 })).toBe(9);
    expect(K.step("pagedown", 0, 40, { page: 6 })).toBe(6);
    expect(K.step("pageup", 3, 40, { page: 6 })).toBe(0);
    expect(K.step("home", 7, 10)).toBe(0);
    expect(K.step("end", 0, 10)).toBe(9);
    expect(K.step("down", 0, 0)).toBe(-1);
  });

  test("streamed thumbs land in a map by hit id, without touching the hits", () => {
    const m = K.addThumb({}, { op: "thumb", id: 1, hitId: 5, file: "/t/5.png" });
    expect(m).toEqual({ "5": "/t/5.png" });
    expect(K.addThumb(m, { op: "thumb", id: 1, hitId: 5, file: "/t/5.png" })).toBe(m);
    const hit = /** @type {any} */ ({ id: 5, thumb: "" });
    expect(K.thumbOf(hit, m)).toBe("/t/5.png");
    expect(K.thumbOf({ ...hit, thumb: "/own.png" }, m)).toBe("/own.png");
    expect(K.thumbOf(null, m)).toBe("");
  });
});

describe("what the panel prints", () => {
  test("folders under home read as ~", () => {
    expect(K.folderOf("/home/a/Downloads/x.pdf", "/home/a")).toBe("~/Downloads");
    expect(K.folderOf("/home/a/x.pdf", "/home/a/")).toBe("~");
    expect(K.folderOf("/home/ab/x.pdf", "/home/a")).toBe("/home/ab");
    expect(K.folderOf("/x.pdf", "/home/a")).toBe("/");
    expect(K.parentOf("/home/a/x.pdf")).toBe("/home/a");
    expect(K.nameOf("/home/a/x.pdf")).toBe("x.pdf");
  });

  test("ages are short and plain", () => {
    const now = 1_800_000_000_000;
    const ago = s => now / 1000 - s;
    expect(K.ageLabel(ago(10), now)).toBe("Just now");
    expect(K.ageLabel(ago(300), now)).toBe("5 min ago");
    expect(K.ageLabel(ago(7200), now)).toBe("2 h ago");
    expect(K.ageLabel(ago(86400 + 5), now)).toBe("Yesterday");
    expect(K.ageLabel(ago(3 * 86400), now)).toBe("3 days ago");
    expect(K.ageLabel(ago(8 * 86400), now)).toBe("Last week");
    expect(K.ageLabel(ago(70 * 86400), now)).toBe("2 months ago");
    expect(K.ageLabel(ago(800 * 86400), now)).toBe("2 years ago");
    expect(K.ageLabel(0, now)).toBe("");
  });

  test("sizes are decimal", () => {
    expect(K.sizeLabel(1286103)).toBe("1 MB");
    expect(K.sizeLabel(512)).toBe("512 B");
  });

  test("a match is marked in escaped markup, nothing else is markup", () => {
    expect(K.marked("<b>x</b> & y", [], "#ffffff")).toBe("&lt;b&gt;x&lt;/b&gt; &amp; y");
    expect(K.marked("report.pdf", [[0, 6]], "#0a84ff")).toBe('<font color="#0a84ff"><b>report</b></font>.pdf');
    expect(K.marked("ab<c", [[2, 4]], "red\" onload=\"x")).toBe("ab<b>&lt;c</b>");
    expect(K.marked("abc", [[1, 2], [0, 2]], "#000000")).toBe('<font color="#000000"><b>ab</b></font>c');
    expect(K.snippetMarks(/** @type {any} */ ({ field: "name", ranges: [[0, 1]] }))).toEqual([]);
    expect(K.snippetMarks(/** @type {any} */ ({ field: "content", ranges: [[0, 1]] }))).toEqual([[0, 1]]);
  });

  test("snippets lose runs of blank space", () => {
    expect(K.tidySnippet("  a \t b\n\n\n\nc  ")).toBe("a b\n\nc");
  });

  test("icons follow the kind, then the mime type", () => {
    expect(K.iconOf(/** @type {any} */ ({ kind: "pdf", mime: "" }))).toBe("file-pdf");
    expect(K.iconOf(/** @type {any} */ ({ kind: "", mime: "image/png" }))).toBe("file-image");
    expect(K.iconOf(/** @type {any} */ ({ kind: "archive", mime: "" }))).toBe("file-zip");
    expect(K.iconOf(/** @type {any} */ ({ kind: "", mime: "" }))).toBe("file");
  });

  test("an origin opens only when it is a web or mail link", () => {
    const safe = u => /^(https?:\/\/|mailto:)/i.test(u);
    expect(K.originLink("https://mail.google.com/x", safe)).toBe("https://mail.google.com/x");
    expect(K.originLink("folder://whatsapp", safe)).toBe("");
    expect(K.originLink("javascript:alert(1)", safe)).toBe("");
  });
});

describe("trash waits for its undo", () => {
  test("staged, hidden from the list, undone last first, then due", () => {
    let p = K.stageTrash([], "/a", 1000);
    p = K.stageTrash(p, "/b", 2000);
    p = K.stageTrash(p, "rel", 2000);
    expect(p.map(x => x.path)).toEqual(["/a", "/b"]);
    const hits = /** @type {any[]} */ ([{ path: "/a" }, { path: "/b" }, { path: "/c" }]);
    expect(K.shownHits(hits, p).map(h => h.path)).toEqual(["/c"]);
    expect(K.shownHits(hits, [])).toBe(hits);
    const u = K.undoTrash(p);
    expect(u.restored).toBe("/b");
    expect(u.pending.map(x => x.path)).toEqual(["/a"]);
    const d = K.dueTrash(p, 7500, 6000);
    expect(d.due).toEqual(["/a"]);
    expect(d.pending.map(x => x.state)).toEqual(["committing", "pending"]);
    expect(K.shownHits(hits, d.pending)).toEqual([{ path: "/c" }]);
    expect(K.dueTrash(d.pending, 9000, 6000).due).toEqual(["/b"]);
    expect(K.undoTrash(K.undoTrash(d.pending).pending).restored).toBe("");
    expect(K.stageTrash(d.pending, "/a", 9000)).toBe(d.pending);
    const success = K.finishTrash(d.pending, "/a", true);
    expect(success[0].state).toBe("completed");
    expect(K.shownHits(hits, success)).toEqual([{ path: "/c" }]);
    const failure = K.finishTrash(d.pending, "/a", false);
    expect(failure[0].state).toBe("failed");
    expect(K.shownHits(hits, failure)).toEqual([{ path: "/a" }, { path: "/c" }]);
    expect(JSON.parse(K.forgetLine("/a", ["forget", "trash"]))).toEqual({ op: "forget", path: "/a" });
    expect(JSON.parse(K.forgetLine("/a", ["trash"]))).toEqual({ op: "trash", path: "/a" });
    expect(K.forgetLine("relative", [])).toBe("");
  });

  test("trash is an argument list, the path after --", () => {
    expect(K.trashArgv(["gio"], "/home/a/-rf x.pdf")).toEqual(["gio", "trash", "--", "/home/a/-rf x.pdf"]);
    expect(K.trashArgv(["gio"], "-rf")).toEqual([]);
  });
});

describe("Shiori schema v3: meetings, dictations, notes and screenshots", () => {
  const V3 = JSON.stringify({
    op: "result", id: 3, chips: [{ id: "kind:dictation", kind: "kind", label: "Type: dictation", raw: "type:dictation", span: [0, 14] }],
    hits: [
      { id: 1, path: "voxtype-dictation:c883a5f1872c4359", name: "We need to fix Reaper…", kind: "dictation", mime: "text/plain", size: 1190, mtime: 100,
        origin_label: "Dictation", origin: { kind: "folder", label: "Dictation" }, match: { field: "name", ranges: [] }, thumb: null,
        snippet: "We need to fix Reaper. The preview window is laggy.", score: 9, source: "dictation" },
      { id: 2, path: "voxtype-meeting:m-standup", name: "Design standup", kind: "meeting", source: "meeting", snippet: "follow up", mtime: 90 },
      { id: 3, path: "/home/a/Pictures/Screenshots/s.png", name: "s.png", kind: "screenshot", source: "file", mtime: 80 },
      { id: 4, path: "/home/a/.local/share/reaper/notes.jsonl", name: "Reaper notes", kind: "note", source: "reaper-notes", mtime: 70 },
      { id: 5, path: "/home/a/Documents/plan.pdf", name: "plan.pdf", kind: "pdf", mtime: 60 },
      { id: 6, path: "javascript:alert(1)", kind: "dictation" },
      { id: 7, path: "voxtype-meeting:../../etc", kind: "meeting" },
      { id: 8, path: "voxtype-meeting:a\nb", kind: "meeting" }
    ]
  });
  const hits = /** @type {any} */ (K.parseLine(V3)).hits;

  test("only kura's own URIs join absolute paths; everything else is dropped", () => {
    expect(hits.map(h => h.id)).toEqual([1, 2, 3, 4, 5]);
    expect(K.cleanUri("voxtype-dictation:abc_1.2-3")).toBe("voxtype-dictation:abc_1.2-3");
    expect(K.cleanUri("file:x")).toBe("");
    expect(K.cleanUri("voxtype-meeting:a/b")).toBe("");
  });

  test("source and onDisk are kept, with a file default for old helpers", () => {
    expect(hits.map(h => h.source)).toEqual(["dictation", "meeting", "file", "reaper-notes", "file"]);
    expect(hits.map(h => h.onDisk)).toEqual([false, false, true, true, true]);
  });

  test("kind pills, names, icons and where each lives", () => {
    expect(hits.map(K.pillOf)).toEqual(["DICT", "MEET", "SHOT", "NOTE", ""]);
    expect(hits.map(K.iconOf)).toEqual(["microphone", "users-three", "file-image", "note", "file-pdf"]);
    expect(K.whereOf(hits[0], "/home/a")).toBe("Dictation");
    expect(K.whereOf(hits[4], "/home/a")).toBe("~/Documents");
    expect(K.copyText(hits[0])).toBe("We need to fix Reaper. The preview window is laggy.");
    expect(K.copyText(hits[1])).toBe("follow up");
  });

  test("scopes add a kind word after the typed text, so chip spans still match", () => {
    expect(K.scoped("", "shots")).toBe("type:screenshot");
    expect(K.scoped("standup", "meetings")).toBe("standup type:meeting");
    expect(K.scoped("x", "files")).toBe("x");
    expect(K.scoped("x", "bogus")).toBe("x");
    expect(JSON.parse(K.queryLine(4, [], "", [], 40, "dictations")).text).toBe("type:dictation");
    expect(JSON.parse(K.queryLine(4, [], "q", [])).text).toBe("q");
    expect(K.SCOPES.map(s => s.label)).toEqual(["All", "Files", "Shots", "Meetings", "Dictations", "Notes"]);
  });

  test("each scope reaches the backend and also filters legacy results locally", () => {
    for (const [scope, id] of [["dictation", 1], ["meetings", 2], ["shots", 3], ["notes", 4], ["files", 5]]) {
      expect(JSON.parse(K.queryLine(4, [], "x", [], 40, scope))).toMatchObject({ scope, limit: 40 });
      expect(K.inScope(hits, scope).map(h => h.id)).toEqual([id]);
    }
    expect(JSON.parse(K.queryLine(1, [], "", [], 40, "dictations")).scope).toBe("dictation");
    expect(JSON.parse(K.queryLine(1, [], "", [], 40, "bogus")).scope).toBe("all");
    expect(K.inScope(hits, "files").map(h => h.id)).toEqual([5]);
    expect(K.inScope(hits, "all")).toBe(hits);
  });

  test("launcher peeks use their own ids, a small limit and no chips", () => {
    const first = K.nextPeek(0);
    expect(first).toBe(K.PEEK_BASE);
    expect(K.nextPeek(first)).toBe(first + 1);
    expect(K.isPeek(first)).toBe(true);
    expect(K.isPeek(7)).toBe(false);
    expect(JSON.parse(K.peekLine("  report ", first))).toEqual({ op: "query", id: first, text: "report", scope: "all", removed: [], limit: K.PEEK_LIMIT });
    expect(JSON.parse(K.peekLine("", first, 99)).limit).toBe(K.PEEK_MORE);
  });

  test("what the launcher asks: three letters, or f / a slash for files only", () => {
    expect(K.peekOf("re")).toBe(null);
    expect(K.peekOf("rep")).toEqual({ text: "rep", only: false });
    expect(K.peekOf("f ")).toEqual({ text: "", only: true });
    expect(K.peekOf("f quarterly")).toEqual({ text: "quarterly", only: true });
    expect(K.peekOf("/shots")).toEqual({ text: "shots", only: true });
    expect(K.peekOf("firefox")).toEqual({ text: "firefox", only: false });
    expect(K.peekOf("= 2+2")).toBe(null);
  });

  test("a launcher row carries the pill, the mark and whether it opens", () => {
    const r = K.launcherRow(hits[1], "/home/a", 90 * 1000 + 120000);
    expect(r).toMatchObject({ kind: "kura", name: "Design standup", pill: "MEET", mark: "users-three", onDisk: false, sub: "Meeting · 2 min ago" });
  });
});

describe("the launcher blends Shiori without blocking", () => {
  const launcher = surface("shell/modules/island/LauncherPanel.qml");
  const svc = read("shell/services/Kura.qml");
  test("it peeks only while it is the open panel and stops on the way out", () => {
    expect(launcher).toMatch(/readonly property bool kuraLive: Island\.panel === "launcher" && !!kuraAsk/);
    expect(launcher).toMatch(/Component\.onDestruction: Kura\.peekEnd\(\)/);
    expect(svc).toMatch(/Timer \{ id: peekSoon; interval: Theme\.hoverMs \* 2; onTriggered: root\.peekNow\(\) \}/);
  });
  test("fd merges as fallback when Shiori is missing or returns fewer than 3 hits", () => {
    expect(launcher).toMatch(/readonly property var mergedFiles: kuraDown \? fileHits/);
    expect(launcher).toMatch(/K\.mergeFileRows\(kuraRows, kuraRows\.length < 3 \? fileHits : \[\]/);
    expect(launcher).toMatch(/K\.shioriJumpRow\(fileAsk, kuraRows\.length\)/);
    expect(launcher).toMatch(/if \(!launcher\.kuraDown && \(!Kura\.peekAnswered \|\| launcher\.kuraRows\.length >= 3\)\) return;/);
  });
  test("files open through Apps; the rest open in Files or copy their text", () => {
    expect(launcher).toMatch(/if \(!r\.onDisk\) \{ Kura\.openInPanel\(fileAsk, r\.hit\); return; \}/);
    expect(svc).toMatch(/Apps\.run\(\[Paths\.bin \+ "\/kuwai-reveal", hit\.path\]\)/);
    expect(svc).toMatch(/Quickshell\.execDetached\(\["wl-copy", "--", text\]\)/);
  });
});

describe("the service and panel keep the house rules", () => {
  const svc = read("shell/services/Kura.qml");
  const panel = read("shell/modules/island/KuraPanel.qml");

  test("the helper runs only while the panel wants it, under pdeathsig", () => {
    expect(svc).toMatch(/readonly property bool wanted: \(users > 0 \|\| peeking \|\| trashBusy \|\| drain\.running\) && !pinned/);
    expect(svc).toMatch(/running: root\.wanted && /);
    expect(svc).toContain('["setpriv", "--pdeathsig", "TERM", "--", Paths.bin + "/kuwai-suite", "serve-shiori"]');
    expect(panel).toMatch(/Kura\.hold\(\);/);
    expect(panel).toMatch(/Kura\.release\(\);/);
  });

  function service() {
    const lines = [];
    const noop = () => {};
    return functions("shell/services/Kura.qml", ["take", "queryNow", "keyOf", "tryAgain", "finishTrash", "forget"], {
      K, proc: { running: true, write: line => lines.push(JSON.parse(line)) }, lines,
      phase: "starting", crashes: 2, caps: [], users: 1, pinned: false, peeking: false,
      seq: 0, shownId: 0, searching: false, answered: false, problem: "", lastLine: "", sentKey: "",
      hits: [], peekHits: [], thumbs: {}, chips: [], folded: [], field: "", cursor: 0, scope: "all", removed: [],
      trashPending: [], drain: { restart: noop }, peekNow: noop, querySoon: { stop: noop }, retry: { stop: noop },
      Moments: { show: noop, failed: noop }, Theme: {}
    });
  }

  test("only successful answers restore the crash budget and retry resends the same query", () => {
    const s = service();
    s.take(HELLO);
    expect(s.crashes).toBe(2);
    s.take('{"op":"result","id":1,"error":{"message":"Index busy"},"hits":[]}');
    expect(s.answered).toBe(false);
    expect(s.problem).toBe("Index busy");
    expect(s.crashes).toBe(2);
    s.tryAgain();
    expect(s.lines[1]).toEqual({ ...s.lines[0], id: 2 });
    s.take('{"op":"error","id":1,"message":"Stale"}');
    expect(s.searching).toBe(true);
    s.take('{"op":"result","id":2,"hits":[]}');
    expect(s.crashes).toBe(0);
    expect(s.answered).toBe(true);
    expect(s.problem).toBe("");
    expect(panel).toContain('actionLabel: kura.failed ? "Start it again"');
  });

  test("a committed path stays gone even if a stale result arrives, a failed trash restores it", () => {
    for (const ok of [true, false]) {
      const s = service();
      s.take(HELLO);
      s.hits = s.peekHits = [{ path: "/a" }];
      s.trashPending = K.dueTrash(K.stageTrash([], "/a", 1), 2, 0).pending;
      s.finishTrash("/a", ok);
      expect(s.hits.length).toBe(ok ? 0 : 1);
      expect(s.peekHits.length).toBe(ok ? 0 : 1);
      expect(s.lines[1]).toEqual(ok ? { op: "forget", path: "/a" } : undefined);
      s.take('{"op":"result","id":1,"hits":[{"path":"/a"}]}');
      expect(s.hits.length).toBe(ok ? 0 : 1);
    }
    expect(svc).toContain("commitTrash(true)");
  });

  test("files open through Apps, links only after safeLink, copies as argv", () => {
    expect(svc).toMatch(/Apps\.open\(hit\.path\)/);
    expect(svc).toMatch(/K\.originLink\(hit\.origin\.url, Links\.safeLink\)/);
    expect(svc).toMatch(/\["wl-copy", "--type", "text\/uri-list", "--", /);
    expect(svc).toMatch(/\["wl-copy", "--", hit\.path\]/);
    expect(svc).not.toMatch(/execDetached\(\["sh"/);
  });

  test("Escape steps back through Quick Look, then the query, then the panel", () => {
    expect(panel).toMatch(/Island\.pushLayer\("kura-look"/);
    expect(panel).toMatch(/Island\.pushLayer\("kura-query"/);
    expect(panel).toMatch(/if \(k === Qt\.Key_Escape\) \{ event\.accepted = false; return; \}/);
  });

  test("the panel is registered and has scenes", () => {
    expect(read("shell/services/Island.qml")).toMatch(/kura: "Files"/);
    expect(surface("shell/modules/island/IslandBar.qml")).toMatch(/kura: kuraPanel/);
    expect(surface("shell/modules/island/LauncherPanel.qml")).toMatch(/name: "Files \(Shiori\)"/);
    expect(read("shell/services/Island.qml")).toMatch(/shiori: "kura"/);
    const ids = JSON.parse(read("tests/ui/scenes.json")).scenes.filter(s => s.panel === "KuraPanel").map(s => s.id);
    for (const id of ["kura/empty", "kura/search-error", "kura/results", "kura/grid", "kura/worst", "kura/recents", "kura/recents-meetings", "kura/recents-none"]) expect(ids).toContain(id);
    const launch = JSON.parse(read("tests/ui/scenes.json")).scenes.filter(s => s.panel === "LauncherPanel").map(s => s.id);
    for (const id of ["launcher/shiori", "launcher/shiori-files"]) expect(launch).toContain(id);
  });
});
