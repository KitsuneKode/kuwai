import QtQuick
import QtQuick.Window
import QtTest
import Quickshell
import Quickshell.Io
import qs.config
import qs.services
import qs.modules.notes

ShellRoot {
    Window {
        id: scene
        visible: true
        width: 640; height: 420
        color: Theme.glassSolid
        property string saved: ""
        property bool timing: false
        property int closed: 0
        NoteEditor {
            id: spare
            visible: false
            width: 200; height: 100
            ready: true
        }
        NoteEditor {
            id: ed
            anchors.fill: parent
            anchors.margins: 12
            ready: true
            name: "Note"
            keys: e => { if (e.key === Qt.Key_Escape) { scene.closed++; return true; } return false; }
            highlighter: shades
            onChanged: if (!scene.timing) scene.saved = text()
        }
        Highlighter { id: shades }
        TestCase { id: t; name: "NotesEditor"; when: false }
        function fail(reason) { console.log("UI_SMOKE_FAILED: " + reason); Qt.quit(); }
        function expectText(want, what) {
            t.wait(20);
            const got = ed.text();
            if (got !== want) { fail(what + ": got " + JSON.stringify(got) + " want " + JSON.stringify(want)); return false; }
            if (scene.saved !== want) { fail(what + ": saved " + JSON.stringify(scene.saved) + " want " + JSON.stringify(want)); return false; }
            return true;
        }
        function type(s) { for (const c of s) t.keyClick(c); }
        function key(k, mods) { t.keyClick(k, mods || Qt.NoModifier); }
        function row(i) { return ed.view.itemAtIndex(i); }
        function until(test, ms) {
            const end = Date.now() + ms;
            while (!test() && Date.now() < end) t.wait(5);
            return test();
        }
        function lit(i) { const r = row(i); return !!r && !!r.lit && r.lit.html !== ""; }
        function codeChecks() {
            ed.show("one\ntwo", false);
            t.wait(30);
            ed.place(0, 3);
            t.wait(20);
            key(Qt.Key_Return);
            type("```python");
            key(Qt.Key_Return);
            if (!expectText("one\n```python\n\n```\ntwo", "```python and Enter made a closed Python block")) return false;
            if (ed.cur !== 1 || !ed.live || ed.live.cursorPosition !== 10) { fail("the caret is not inside the new block (" + ed.cur + ", " + (ed.live && ed.live.cursorPosition) + ")"); return false; }
            type("if x:");
            key(Qt.Key_Return);
            type("y");
            if (!expectText("one\n```python\nif x:\ny\n```\ntwo", "Enter inside code is a newline")) return false;
            key(Qt.Key_Home);
            key(Qt.Key_Tab);
            if (!expectText("one\n```python\nif x:\n    y\n```\ntwo", "Tab indented inside code")) return false;
            if (ed.cur !== 1) { fail("Tab left the code block"); return false; }
            key(Qt.Key_Backtab);
            if (!expectText("one\n```python\nif x:\ny\n```\ntwo", "Shift+Tab outdented inside code")) return false;
            key(Qt.Key_Escape);
            if (ed.cur !== 2 || scene.closed !== 0 || !expectText("one\n```python\nif x:\ny\n```\ntwo", "Esc left the code block")) { fail("Esc did not leave the code block (" + ed.cur + ", closed " + scene.closed + ")"); return false; }
            key(Qt.Key_Escape);
            if (scene.closed !== 1) { fail("Esc outside code did not reach the panel"); return false; }

            ed.show("```sh\nls\n```", false);
            t.wait(30);
            ed.place(0, 7);
            t.wait(20);
            key(Qt.Key_Down);
            key(Qt.Key_Down);
            if (!expectText("```sh\nls\n```\n", "↓ out of the last code block made a line after it")) return false;
            if (ed.cur !== 1) { fail("↓ did not leave the last code block (" + ed.cur + ")"); return false; }

            ed.show("```\nabc\n```\nend", false);
            t.wait(30);
            ed.place(0, 7);
            t.wait(20);
            key(Qt.Key_Return);
            type("```");
            if (ed.rows.length !== 3 || ed.cur !== 0) { fail("a closing fence typed inside did not close the block where the file would (" + ed.rows.length + " rows, caret in " + ed.cur + ")"); return false; }
            if (!expectText("```\nabc\n```\n```\n```\nend", "the old closing fence became its own closed block")) return false;

            ed.show("a\nb", false);
            t.wait(30);
            ed.place(0, 1);
            t.wait(20);
            key(Qt.Key_Return);
            type("```js");
            ed.place(2, 0);
            t.wait(20);
            if (!expectText("a\n```js\n```\nb", "an open fence was closed when the caret left it")) return false;

            ed.show("x\n\ny", false);
            t.wait(30);
            ed.place(1, 0);
            t.wait(20);
            type("/code");
            key(Qt.Key_Return);
            if (ed.cur !== 1 || !ed.live || ed.live.cursorPosition !== 4) { fail("/ Code did not drop the caret inside (" + ed.cur + ", " + (ed.live && ed.live.cursorPosition) + ")"); return false; }
            type("z");
            if (!expectText("x\n```\nz\n```\ny", "/ Code asked nothing and made a block")) return false;

            const note = "intro\n```python\ndef f():\n    return \"<b>\" & 1\n```\n```sh\necho \"$HOME\" | grep x\n```\n```mermaid\ngraph TD\n  A --> B\n```\nend";
            ed.show(note, false);
            let t0 = Date.now();
            if (!until(() => lit(1) && lit(2) && lit(3), 5000)) { fail("the code blocks were never highlighted (" + shades.runs + " runs; " + [1, 2, 3].map(i => { const r = row(i); return !r ? "no row" : r.kind + "/" + r.editing + "/" + r.litKey + "/" + (r.lit ? r.lit.name + ":" + r.lit.html.length : "none"); }).join(", ") + ")"); return false; }
            const firstMs = Date.now() - t0;
            const runsFirst = shades.runs;
            if (row(1).codeLabel !== "Python" || row(2).codeLabel !== "Shell" || row(3).codeLabel !== "Mermaid") { fail("labels: " + row(1).codeLabel + ", " + row(2).codeLabel + ", " + row(3).codeLabel); return false; }
            if (row(1).shown.html.indexOf("<span style=\"color:#") < 0) { fail("the Python block is not coloured: " + row(1).shown.html); return false; }
            if (row(1).shown.html.indexOf("&lt;b&gt;") < 0 || row(1).shown.html.indexOf("<b>") >= 0) { fail("the code's text was not escaped"); return false; }
            if (row(3).drawn || row(3).lit.image !== "") { fail("a Mermaid diagram was drawn without mermaid-cli"); return false; }
            if (ed.text() !== note) { fail("highlighting changed the note"); return false; }
            ed.place(1, 12);
            t.wait(30);
            if (!row(1).editing || row(1).lit !== null || ed.live.text !== "```python\ndef f():\n    return \"<b>\" & 1\n```") { fail("the caret's code block did not show its raw text"); return false; }
            const before = shades.runs;
            for (let i = 0; i < 10; i++) t.keyClick("q");
            t.wait(300);
            if (shades.runs !== before) { fail("the helper ran while typing inside a code block"); return false; }
            ed.place(4, 0);
            if (!until(() => lit(1), 3000)) { fail("the block was not highlighted again after the caret left it"); return false; }
            if (row(1).shown.html.indexOf("qqqqqqqqqq") < 0 || ed.text() !== note.replace("def f", "deqqqqqqqqqqf f")) { fail("the edited block's highlight is stale: " + JSON.stringify(ed.text())); return false; }
            ed.show(note, false);
            t.wait(30);
            ed.show("x", false);
            t.wait(30);
            t0 = Date.now();
            ed.show(note, false);
            t.wait(1);
            const cachedOk = lit(1) && lit(2) && lit(3);
            const cachedMs = Date.now() - t0;
            if (!cachedOk) { fail("a highlighted block was not served from the cache"); return false; }

            const parts = ["# Twenty"];
            for (let i = 0; i < 20; i++) parts.push(i % 2 ? "```sh\nfor f in *.txt; do echo \"$f " + i + "\"; done\n```" : "```python\ndef step_" + i + "(x):\n    return [y * " + i + " for y in x if y]\n```", "Some words between blocks " + i + ".");
            const twenty = parts.join("\n");
            const runs0 = shades.runs;
            t0 = Date.now();
            ed.show(twenty, false);
            const built = () => { const out = []; for (let i = 0; i < ed.rows.length; i++) { const r = row(i); if (r && r.coded) out.push(i); } return out; };
            if (!until(() => built().length > 0 && built().every(i => lit(i)), 5000)) { fail("the built blocks of a 20-block note were never all highlighted"); return false; }
            const twentyShownMs = Date.now() - t0;
            const shownBlocks = built().length;
            t0 = Date.now();
            for (let k = 0; k < 40 && ed.view.contentY < ed.view.contentHeight - ed.view.height; k++) { ed.view.contentY += 200; t.wait(16); }
            if (!until(() => built().every(i => lit(i)), 5000)) { fail("blocks scrolled to were never highlighted"); return false; }
            const twentyAllMs = Date.now() - t0;
            if (ed.text() !== twenty) { fail("the 20-block note changed"); return false; }

            const lines = [];
            for (let i = 0; i < 200; i++) lines.push("line " + i);
            ed.show(lines.join("\n"), false);
            t.wait(50);
            const r2 = row(2);
            t.mousePress(r2, 4, r2.height / 2);
            t.mouseMove(r2, 8, r2.height / 2 + 4);
            const far = ed.mapToItem(r2, 8, ed.height + 30);
            t.mouseMove(r2, far.x, far.y);
            t.wait(400);
            const scrolled = ed.view.contentY;
            t.mouseRelease(r2, far.x, far.y);
            if (scrolled <= 0 || !ed.blockSel || ed.selHigh <= 10) { fail("dragging past the bottom edge did not scroll and extend the selection (contentY " + scrolled + ", rows " + ed.selLow + "–" + ed.selHigh + ")"); return false; }
            ed.place(0, 0);

            console.log("NOTES_CODE_PERF " + JSON.stringify({ firstHighlightMs: firstMs, firstRuns: runsFirst, cachedMs: cachedMs, twentyBlocksBuilt: shownBlocks, twentyBuiltLitMs: twentyShownMs, twentyScrolledLitMs: twentyAllMs, twentyRuns: shades.runs - runs0, lastRunMs: shades.lastRunMs, dragScrolledPx: scrolled }));
            return true;
        }
        Timer {
            interval: 400; running: true
            onTriggered: scene.run()
        }
        FileView {
            id: shelfState
            path: Island.shelfPath
            printErrors: false
            blockLoading: true
            blockAllReads: true
        }
        function kept(expected) {
            shelfState.reload();
            try { return JSON.stringify(JSON.parse(shelfState.text())) === JSON.stringify(expected); }
            catch (e) { return false; }
        }
        function storage() {
            let folder = "", file = "", body = "", done = false;
            Notes.createFolder("Study", path => folder = path);
            if (!until(() => folder !== "", 1500)) return "folder";
            Notes.browse(folder);
            Notes.createNote("Plan", path => file = path);
            if (!until(() => file !== "", 1500)) return "create";
            Notes.query = "first";
            Notes.writeNote(file, "First draft", ok => done = ok);
            if (!until(() => done && Notes.matches.includes("plan.md"), 2000)) return "search";
            Island.shelfKeep([file]);
            Island.shelfKeep([folder]);
            if (!until(() => kept([file, folder]), 2000)) return "shelf";
            Island.shelfRemove(folder);
            if (!until(() => kept([file]), 2000)) return "shelf removal";
            Island.shelfClear();
            if (!until(() => kept([]), 2000)) return "shelf clear";
            Notes.readNote(file, text => body = text);
            if (!until(() => body === "First draft", 1500)) return "read";
            Island.shelfKeep([file]);
            if (!until(() => kept([file]), 2000)) return "keep before removal";
            Notes.deleteNote(file, ok => done = ok);
            if (!until(() => !!Notes.deleted, 1500)) return "delete";
            Island.refreshShelf();
            if (!until(() => Island.shelfMissing && !Island.shelfFiles.length, 2000)) return "shelf offline";
            body = "";
            Notes.undoDelete(path => Notes.readNote(path, text => body = text));
            if (!until(() => body === "First draft", 1500)) return "restore";
            Island.refreshShelf();
            if (!until(() => !Island.shelfMissing && Island.shelfFiles.includes(file), 2000)) return "shelf recovery";
            Notes.browse(Notes.dir);
            Notes.query = "first";
            Notes.refresh();
            if (!until(() => Notes.matches.includes("Study/plan.md") && Notes.notes.some(n => n.path === file), 2000)) return "nested search";
            if (Quickshell.env("QT_QPA_PLATFORM") === "offscreen") return "";
            const component = Qt.createComponent("modules/notes/NotesPanel.qml");
            if (component.status !== Component.Ready) return component.errorString();
            const panel = component.createObject(scene);
            panel.editor = spare;
            panel.load(file);
            if (!until(() => panel.docReady && panel.docText === body, 1500)) return "draft baseline";
            done = false;
            Notes.writeNote(file, "External", ok => done = ok);
            if (!until(() => done, 1500)) return "external change";
            spare.show("Unsaved", false);
            panel.edited();
            panel.load(Notes.file);
            if (!until(() => panel.docReady && panel.failedPath === file, 2000)) return "background conflict";
            panel.load(file);
            if (!panel.conflict || panel.docText !== "Unsaved") return "draft retention";
            panel.reloadNote();
            if (!until(() => panel.docReady && !panel.dirty && panel.docText === "External", 1500)) return "reload";
            done = false;
            Notes.writeNote(file, "Changed again", ok => done = ok);
            if (!until(() => done, 1500)) return "second change";
            spare.show("Panel", false);
            panel.edited();
            panel.flush();
            if (!until(() => panel.conflict, 1500)) return "foreground conflict";
            panel.saveDraft(true);
            spare.show("Newer", false);
            panel.edited();
            panel.flush();
            panel.load(Notes.file);
            if (!until(() => panel.docReady && !Notes.writing[file] && !panel.drafts[file], 2000)) return "queued save";
            Notes.readNote(file, text => body = text);
            if (!until(() => body === "Newer", 1500)) return "overwrite";
            panel.editor = null;
            return "";
        }
        function run() {
            const problem = storage();
            if (problem) { fail("Storage failed at " + problem); return; }
            spare.show("a\nb", true);
            t.wait(20);
            if (spare.view.count !== 2 || spare.text() !== "a\nb") { fail("a new editor shown a note to keep showed " + spare.view.count + " rows"); return; }
            const original = "# Title\r\n\r\nHello world  **bold**\r\n- one\r\n  - [ ] two\r\n```js\r\nconst a = 1;\r\n```\r\n| a | b |\r\n|---|---|\r\nend";
            ed.show(original, false);
            t.wait(50);
            if (ed.text() !== original) { fail("the model changed an unedited note"); return; }
            ed.place(0, 0);
            t.wait(30);
            for (let i = 0; i < 12; i++) key(Qt.Key_Down);
            for (let i = 0; i < 12; i++) key(Qt.Key_Up);
            key(Qt.Key_End);
            key(Qt.Key_Right);
            key(Qt.Key_Right);
            t.wait(30);
            if (ed.text() !== original) { fail("walking the caret through every block changed the note: " + JSON.stringify(ed.text())); return; }
            if (ed.cur !== 2) { fail("→ at a block's end did not reach the next block (" + ed.cur + ")"); return; }

            ed.show("Hello world\nend", false);
            t.wait(30);
            ed.place(0, 11);
            t.wait(20);
            key(Qt.Key_Return);
            type("- milk");
            if (!expectText("Hello world\n- milk\nend", "typing \"- \" made a bullet")) return;
            if (!ed.live || ed.live.text !== "milk") { fail("the bullet's marker should be hidden while editing (" + (ed.live && ed.live.text) + ")"); return; }
            key(Qt.Key_Return);
            type("eggs");
            if (!expectText("Hello world\n- milk\n- eggs\nend", "Enter carried the list on")) return;
            key(Qt.Key_Tab);
            if (!expectText("Hello world\n- milk\n  - eggs\nend", "Tab indented the item")) return;
            key(Qt.Key_Backtab);
            if (!expectText("Hello world\n- milk\n- eggs\nend", "Shift+Tab outdented it")) return;
            key(Qt.Key_Return);
            key(Qt.Key_Return);
            if (!expectText("Hello world\n- milk\n- eggs\n\nend", "Enter on an empty item left the list")) return;
            type("[] call mum");
            if (!expectText("Hello world\n- milk\n- eggs\n- [ ] call mum\nend", "\"[] \" made a checkbox")) return;
            ed.toggle(3);
            if (!expectText("Hello world\n- milk\n- eggs\n- [x] call mum\nend", "the checkbox flipped")) return;
            const fresh = ed.tasksAll + "/" + ed.tasksDone;
            ed.recount();
            if (fresh !== ed.tasksAll + "/" + ed.tasksDone) { fail("the running checklist count drifted: " + fresh); return; }
            if (ed.tasksAll !== 1 || ed.tasksDone !== 1) { fail("the checklist count is " + ed.tasksDone + " of " + ed.tasksAll); return; }
            key(Qt.Key_Home);
            key(Qt.Key_Backspace);
            if (!expectText("Hello world\n- milk\n- eggs\ncall mum\nend", "Backspace at an item's start removed its marker")) return;
            key(Qt.Key_Backspace);
            if (!expectText("Hello world\n- milk\n- eggscall mum\nend", "Backspace at a line's start joined it to the one above")) return;
            if (ed.cur !== 2 || !ed.live || ed.live.cursorPosition !== 4) { fail("the caret did not land at the join (" + ed.cur + ", " + (ed.live && ed.live.cursorPosition) + ")"); return; }
            key(Qt.Key_Z, Qt.ControlModifier);
            if (!expectText("Hello world\n- milk\n- eggs\ncall mum\nend", "Ctrl+Z undid the join")) return;
            key(Qt.Key_Z, Qt.ControlModifier | Qt.ShiftModifier);
            if (!expectText("Hello world\n- milk\n- eggscall mum\nend", "Ctrl+Shift+Z redid it")) return;

            ed.show("one\n\ntwo", false);
            t.wait(30);
            ed.place(1, 0);
            t.wait(20);
            type("/");
            if (!ed.slash) { fail("\"/\" did not open the menu"); return; }
            type("hea");
            if (ed.slashItems.length !== 3) { fail("\"/hea\" should list three headings, got " + ed.slashItems.length); return; }
            key(Qt.Key_Down);
            key(Qt.Key_Return);
            if (ed.slash) { fail("choosing did not close the menu"); return; }
            type("Plan");
            if (!expectText("one\n## Plan\ntwo", "the menu turned the block into a heading")) return;
            key(Qt.Key_Home);
            type("# ");
            if (!expectText("one\n# ## Plan\ntwo", "typing # stays raw in the caret's heading")) return;
            for (let i = 0; i < 2; i++) key(Qt.Key_Backspace);
            key(Qt.Key_End);
            key(Qt.Key_Return);
            type("/");
            key(Qt.Key_Escape);
            if (ed.slash) { fail("Esc did not close the menu"); return; }
            if (!expectText("one\n## Plan\n/\ntwo", "Esc kept what was typed")) return;
            key(Qt.Key_Backspace);
            type("```");
            key(Qt.Key_Return);
            type("x = 1");
            if (!expectText("one\n## Plan\n```\nx = 1\n```\ntwo", "``` and Enter made a closed code block")) return;
            key(Qt.Key_Return);
            type("y");
            if (!expectText("one\n## Plan\n```\nx = 1\ny\n```\ntwo", "Enter inside code stays in the block")) return;

            ed.show("a\nb\nc\nd", false);
            t.wait(30);
            ed.place(1, 1);
            t.wait(20);
            key(Qt.Key_Down, Qt.ShiftModifier);
            if (!ed.blockSel || ed.selLow !== 1 || ed.selHigh !== 2) { fail("Shift+↓ at a block's last line did not select blocks"); return; }
            key(Qt.Key_Down, Qt.ShiftModifier);
            key(Qt.Key_Backspace);
            if (!expectText("a\n", "deleting selected blocks")) return;
            key(Qt.Key_Z, Qt.ControlModifier);
            if (!expectText("a\nb\nc\nd", "undo brought the blocks back")) return;

            ed.show("x\nsee [docs](https://example.com/a) now", false);
            t.wait(60);
            const r1 = row(1);
            if (!r1) { fail("no delegate for row 1"); return; }
            t.mouseClick(r1, 4, r1.height / 2);
            t.wait(30);
            if (ed.cur !== 1 || !ed.live || ed.live.text !== "see [docs](https://example.com/a) now") { fail("a click did not open the block's Markdown (" + ed.cur + ")"); return; }
            if (ed.live.cursorPosition > 2) { fail("the click landed far from where it was (" + ed.live.cursorPosition + ")"); return; }
            if (ed.text() !== "x\nsee [docs](https://example.com/a) now" || scene.saved !== "a\nb\nc\nd") { fail("clicking into a block wrote something"); return; }

            if (!scene.codeChecks()) return;

            ed.show("small\nnote\nhere", false);
            t.wait(30);
            ed.place(1, 0);
            t.wait(30);
            scene.timing = true;
            let s0 = Date.now();
            for (let i = 0; i < 40; i++) t.keyClick("z");
            const smallMs = (Date.now() - s0) / 40;
            const lines = [];
            for (let i = 0; i < 3000; i++) lines.push(i % 10 === 0 ? "## Part " + i : i % 3 === 0 ? "- [ ] item **" + i + "**" : "Line " + i + " with `code` and [a link](https://x.y/" + i + ")");
            const big = lines.join("\n");
            let t0 = Date.now();
            ed.show(big, false);
            const loadMs = Date.now() - t0;
            t.wait(50);
            if (ed.text() !== big) { fail("a big note did not survive"); return; }
            ed.place(1500, 0);
            t.wait(50);
            t0 = Date.now();
            for (let i = 0; i < 40; i++) t.keyClick("z");
            const typeMs = (Date.now() - t0) / 40;
            t.wait(50);
            t0 = Date.now();
            for (let i = 0; i < 20; i++) ed.text();
            const publishMs = (Date.now() - t0) / 20;
            t0 = Date.now();
            for (let i = 0; i < 40; i++) key(Qt.Key_Down);
            const moveMs = (Date.now() - t0) / 40;
            t0 = Date.now();
            for (let i = 0; i < 30; i++) { ed.view.contentY += 400; t.wait(16); }
            const scrollMs = (Date.now() - t0) / 30 - 16;
            if (ed.text().split("\n")[1500] !== "z".repeat(40) + lines[1500]) { fail("typing in a big note went somewhere else: " + JSON.stringify(ed.text().split("\n")[1500])); return; }
            console.log("NOTES_PERF " + JSON.stringify({ lines: 3000, loadMs: loadMs, keystrokeMs: typeMs, keystrokeSmallNoteMs: smallMs, savePathMs: publishMs, arrowMs: moveMs, scrollStepMs: scrollMs }));
            console.log("UI_SMOKE_CAPTURED");
            Qt.quit();
        }
    }
}
