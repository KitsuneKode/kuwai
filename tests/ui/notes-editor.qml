import QtQuick
import QtQuick.Window
import QtTest
import Quickshell
import qs.config
import qs.modules.notes

ShellRoot {
    Window {
        id: scene
        visible: true
        width: 640; height: 420
        color: Theme.glassSolid
        property string saved: ""
        property bool timing: false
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
            keys: e => false
            onChanged: if (!scene.timing) scene.saved = text()
        }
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
        Timer {
            interval: 400; running: true
            onTriggered: scene.run()
        }
        function run() {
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
