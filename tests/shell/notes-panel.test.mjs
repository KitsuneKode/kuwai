import { expect, test } from "bun:test";
import { readFileSync } from "node:fs";
import { join } from "node:path";
import * as N from "../../shell/modules/notes/notes.mjs";

const ROOT = join(import.meta.dir, "..", "..");
const read = p => readFileSync(join(ROOT, p), "utf8");
const NOW = new Date(2026, 11, 3, 10, 30);

test("a note name becomes a safe slug inside the notes folder", () => {
    expect(N.slug("Meeting notes: Q4 plan!")).toBe("meeting-notes-q4-plan");
    expect(N.slug("../../etc/passwd")).toBe("etc-passwd");
    expect(N.slug("  .hidden.md ")).toBe("hidden");
    expect(N.slug("")).toBe("untitled");
    expect(N.slug("日本語 メモ")).toBe("日本語-メモ");
    expect(N.slug("a".repeat(300)).length).toBe(64);
});

test("a new note never overwrites one that exists", () => {
    expect(N.freeName("ideas", ["inbox.md"])).toBe("ideas.md");
    expect(N.freeName("ideas", ["ideas.md", "Ideas-2.md"])).toBe("ideas-3.md");
});

test("only plain .md files directly in the folder are notes", () => {
    const dir = "/home/me/Notes";
    expect(N.inside(dir, dir + "/inbox.md")).toBe(true);
    expect(N.inside(dir + "/", dir + "/today.md")).toBe(true);
    expect(N.inside(dir, dir + "/../secret.md")).toBe(false);
    expect(N.inside(dir, dir + "/sub/x.md")).toBe(false);
    expect(N.inside(dir, dir + "/.hidden.md")).toBe(false);
    expect(N.inside(dir, dir + "/notes.txt")).toBe(false);
    expect(N.inside(dir, "/home/me/Notesevil/x.md")).toBe(false);
    expect(N.inside(dir, dir + "/.md")).toBe(false);
});

test("the listing puts Inbox and Today first, the rest newest first", () => {
    const listing = ["1700000000.5\tolder.md", "1800000000.0\tnewer.md", "1750000000\tinbox.md", "garbage", "1\t../x.md", "2\t.tmp.md"].join("\n");
    const list = N.parseListing(listing, "/n", NOW);
    expect(list.map(n => n.name)).toEqual(["inbox.md", "2026-12-03.md", "newer.md", "older.md"]);
    expect(list[0]).toMatchObject({ title: "Inbox", isInbox: true, exists: true, path: "/n/inbox.md", mtime: 1750000000000 });
    expect(list[1]).toMatchObject({ title: "Today", isToday: true, exists: false, mtime: 0 });
    expect(list[2].title).toBe("Newer");
});

test("titles read as words, dated notes keep their date", () => {
    expect(N.titleOf("meeting-notes.md", NOW)).toBe("Meeting notes");
    expect(N.titleOf("2026-11-30.md", NOW)).toBe("2026-11-30");
    expect(N.titleOf(N.dayName(NOW), NOW)).toBe("Today");
});

test("filtering matches the title or the file name", () => {
    const list = N.parseListing("1\tgrocery-list.md\n2\twork.md", "/n", NOW);
    expect(N.filterNotes(list, "GROC").map(n => n.name)).toEqual(["grocery-list.md"]);
    expect(N.filterNotes(list, "today").map(n => n.name)).toEqual([N.dayName(NOW)]);
    expect(N.filterNotes(list, "").length).toBe(list.length);
});

test("Ctrl+L turns a line into a checklist item and back", () => {
    let r = N.toggleChecklist("buy milk\nbread", 3);
    expect(r.text).toBe("- [ ] buy milk\nbread");
    expect(r.cursor).toBe(9);
    expect([r.start, r.end, r.line]).toEqual([0, 8, "- [ ] buy milk"]);
    r = N.toggleChecklist(r.text, r.cursor);
    expect(r.text).toBe("buy milk\nbread");
    expect(r.cursor).toBe(3);
    expect(N.toggleChecklist("a\n  - eggs", 6).text).toBe("a\n  - [ ] eggs");
    expect(N.toggleChecklist("a\n  - [x] eggs", 6).text).toBe("a\n  eggs");
    expect(N.toggleChecklist("", 0).text).toBe("- [ ] ");
});

test("tasks are read outside code fences and flip in the Markdown", () => {
    const md = "# Day\n- [ ] call\n* [x] mail\n```\n- [ ] not a task\n```\n  - [ ] nested";
    expect(N.tasks(md)).toEqual([
        { line: 1, done: false, label: "call" },
        { line: 2, done: true, label: "mail" },
        { line: 6, done: false, label: "nested" },
    ]);
    const flipped = N.flipTask(md, 1);
    expect(flipped.split("\n")[1]).toBe("- [x] call");
    expect(N.flipTask(flipped, 2).split("\n")[2]).toBe("* [ ] mail");
    expect(N.flipTask(md, 0)).toBe(md);
});

test("the notes service keeps its old API and passes paths as arguments", () => {
    const src = read("shell/services/Notes.qml");
    for (const fn of ["add(text)", "open()", "show(screenName)", "hide()", "toggle(screenName)", "refresh()", "createNote(name, cb)", "readNote(path, cb)", "writeNote(path, content, cb)", "deleteNote(path, cb)", "openInEditor(path)"])
        expect(src).toContain("function " + fn);
    expect(src).toMatch(/readonly property string file: root\.dir \+ "\/" \+ N\.INBOX/);
    expect(src).toMatch(/KUWAI_NOTES/);
    for (const ipc of ["add(text: string): bool", "open(): void", "toggle(): void", "show(): void", "hide(): void", "list(): string"])
        expect(src).toContain("function " + ipc);
    expect(read("lib/kuwai_notes.py")).toContain("os.replace(out.name, name)");
    expect(src).toMatch(/if \(!owns\(path\)\) \{ if \(cb\) cb\(/);
    expect(src).toMatch(/Apps\.run\(\[Paths\.bin \+ "\/kuwai-term"/);
    expect(src).toContain('"python3", helper, "editor", dir, path');
    expect(read("lib/kuwai_notes.py")).toContain('os.execl(editor, editor, "--", name)');
    expect(src).not.toMatch(/"sh", "-c", [^\n]*\+ *(path|want|root\.file)/);
});

test("the scratchpad saves on a debounce, flushes on close and hands off to Neovim", () => {
    const src = read("shell/modules/notes/NotesPanel.qml");
    expect(src).toMatch(/id: saveTimer; interval: 350/);
    expect(src).toMatch(/onOpenChanged:[\s\S]*?\} else \{\s*if \(editor && docReady\) editor\.seal\(editor\.cur\);\s*flush\(\);/);
    expect(src).toMatch(/function load\(path, again\) \{[\s\S]*?flush\(\);/);
    expect(src).toMatch(/e\.key === Qt\.Key_E\) handoff\(\)/);
    expect(src).toMatch(/e\.key === Qt\.Key_L\) checklist\(\)/);
    expect(src).toMatch(/WlrLayershell\.namespace: "kuwai-notes"/);
    expect(src).toMatch(/HyprlandFocusGrab \{[\s\S]*?onCleared: Notes\.hide\(\)/);
    expect(src).toMatch(/function flush\(\) \{[\s\S]*?collect\(\);/);
    expect(src).toMatch(/NoteEditor \{[\s\S]*?keys: e => root\.key\(e\)/);
});

test("the editor is the preview: no source/preview toggle and no helper while typing", () => {
    const panel = read("shell/modules/notes/NotesPanel.qml");
    const editor = read("shell/modules/notes/NoteEditor.qml");
    const block = read("shell/modules/notes/NoteBlock.qml");
    for (const src of [panel, editor, block]) {
        expect(src).not.toMatch(/kuwai-render|Process \{|previewMode|MarkdownText/);
    }
    expect(panel).not.toMatch(/Key_R/);
    expect(editor).toMatch(/function followLink\(link\) \{\s*if \(Links\.safeLink\(link\)\) Apps\.open/);
    expect(block).toMatch(/onReleased: m => \{\s*if \(link !== "" && block\.linkAt\(m\.x, m\.y\) === link\) block\.host\.followLink\(link\)/);
    expect(block).toMatch(/textFormat: TextEdit\.PlainText/);
    expect(block).toMatch(/B\.render\(info\.body, inks\)/);
});

test("code blocks are highlighted by one queued helper, never while the caret is in them", () => {
    const panel = read("shell/modules/notes/NotesPanel.qml");
    const block = read("shell/modules/notes/NoteBlock.qml");
    const shades = read("shell/modules/notes/Highlighter.qml");
    expect(panel).toMatch(/property Highlighter highlighter: Highlighter \{\}/);
    expect(panel).toMatch(/NoteEditor \{[\s\S]*?highlighter: root\.highlighter/);
    expect(shades.match(/Process \{/g)).toHaveLength(1);
    expect(shades).toMatch(/command: \["setpriv", "--pdeathsig", "KILL", "--", Paths\.bin \+ "\/kuwai-render", "--code"\]/);
    expect(shades).toMatch(/function flush\(\) \{\s*if \(proc\.running \|\| !queue\.length\) return;/);
    expect(shades).toMatch(/onStarted: \{[\s\S]*?stdinEnabled = false;/);
    expect(shades).toMatch(/C\.shownText\(r\.html\) === a\.text/);
    expect(shades).not.toMatch(/running: true|repeat: true/);
    expect(block).toMatch(/function shade\(\) \{[\s\S]*?if \(!coded \|\| editing \|\| !h\) \{/);
    expect(block).toMatch(/onClicked: block\.copyCode\(\)/);
    expect(block).toMatch(/Clipboard\.copyText\(C\.source\(info\.body\)\)/);
    expect(block).toMatch(/coded \? \(lit && lit\.html \? \{ html: C\.wrap\(Theme\.markup\(lit\.html\)\), map: plainCode\.map \} : plainCode\)/);
});

test("the notes shortcut is registered without taking a bound key", () => {
    const shortcuts = read("shell/modules/Shortcuts.qml");
    expect(shortcuts).toMatch(/name: "notes";[^\n]*onPressed: Notes\.toggle\(""\)/);
    expect(shortcuts).toMatch(/name: "note";/);
    expect(shortcuts).toMatch(/if \(Notes\.shown\) Notes\.hide\(\);/);
    expect(read("shell/shell.qml")).toMatch(/import qs\.modules\.notes[\s\S]*NotesPanel \{\}/);
    expect(read("hypr/kuwai/binds.lua")).toMatch(/bind\(S \.\. " \+ N", "Notifications", kuwai\("center"\)\)/);
});

test("matching body hits keep their note metadata and folders reject traversal", () => {
    const list = N.parseListing("1\tideas.md", "/n", NOW);
    expect(N.filterNotes(list, "body", new Set(["ideas.md"]))).toEqual([list[2]]);
    for (const folder of ["..", "../escape", "foo/../bar", "foo\\bar", ".hidden", "", "bad\nname"])
        expect(N.safeFolder(folder)).toBe(false);
    expect(N.safeFolder("Week 2")).toBe(true);
    const panel = read("shell/modules/notes/NotesPanel.qml");
    expect(panel).toContain("Notes.deleteNote(");
    expect(panel).toContain("Notes.undoDelete(");
    expect(panel).toContain("Notes.snippets[n.name]");
});
