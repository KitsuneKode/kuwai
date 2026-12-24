import QtQuick
import QtQuick.Window
import QtTest
import Quickshell
import qs.components
import qs.config
import qs.services
import qs.modules.island
import "services/keyProbe.mjs" as KeyProbe

ShellRoot {
    Window {
        id: scene
        visible: true
        width: 1100; height: 720
        color: Theme.glassSolid
        property var faults: []
        FocusScope {
            id: host
            focus: true
            width: 1000; height: 640
            property PanelKeys keys: PanelKeys { scope: host; surface: loader.item }
            Keys.onPressed: e => { if (keys.handle(e, scene)) e.accepted = true; }
            Loader { id: loader; anchors.fill: parent; focus: true; active: false; sourceComponent: SettingsPanel { initialPage: "shortcuts" } }
        }
        Loader { id: meeting; width: 560; height: 640; active: false; sourceComponent: MeetingPanel {} }
        TestCase { id: t; name: "LazyRows"; when: false }

        function check(ok, why) { if (!ok) scene.faults = scene.faults.concat([why]); }
        function name(it) { return it ? String(it.Accessible.name || "") : "nothing"; }
        function binds(first) {
            const out = [];
            for (let i = 0; i < 280; i++)
                out.push({ kind: "bind", aid: "SUPER+T" + i, text: "Action " + i, group: "Group " + Math.floor(i / 35), keys: i === 3 ? first : "SUPER + " + (i % 9 + 1),
                    def: "SUPER + " + (i % 9 + 1), custom: i % 40 === 7, fixed: i % 50 === 49,
                    sub: i % 11 === 4 ? "A long note about what this one does, long enough to wrap to a second and a third line beside the keys it holds, whatever the size of the text is" : i % 3 ? "" : "Note " + i });
            return out;
        }
        function find(it, test) {
            if (!it) return null;
            if (test(it)) return it;
            for (const c of it.children) { const hit = find(c, test); if (hit) return hit; }
            return null;
        }
        readonly property Item page: find(loader.item, it => it.typeTarget !== undefined && it.rows !== undefined)
        readonly property Flickable flick: page ? page.rows.flick : null
        function rows() { return page.rows.held.rows; }
        function top(row) { return row.mapToItem(flick, 0, 0).y; }
        function inView(row) { return top(row) + row.height > 0 && top(row) < flick.height; }
        function empty() { return rows().filter(r => inView(r) && !r.item).length; }
        function made() { return rows().filter(r => r.item).length; }
        function row(i) { return rows().find(r => r.name === "Action " + i); }

        function opening() {
            KeyBinds.pinned = true;
            KeyBinds.loaded = true;
            KeyBinds.entries = binds("SUPER + F3");
            Island.open("settings", "", "key");
            loader.active = true;
            host.forceActiveFocus();
            t.wait(500);
            check(rows().length === 280, "a place for each of the 280 shortcuts, not " + rows().length);
            check(empty() === 0, "a row in view had nothing in it on opening");
            check(made() < 60, made() + " rows were made for one screen");
            check(rows().every(r => (r.item ? name(r.item) : name(r)) === r.name && r.Accessible.ignored === !!r.item), "a row not made yet has its name for a screen reader, and only one of the two is read");
        }
        function tabbing() {
            page.typeTarget.forceActiveFocus(Qt.TabFocusReason);
            let last = -1, seen = 0, bad = "";
            for (let i = 0; i < 420 && !bad; i++) {
                t.keyClick(Qt.Key_Tab);
                const at = scene.activeFocusItem, r = rows().find(x => x.holdsKeyboard());
                if (!r) { if (seen) break; continue; }
                const n = Number(r.name.slice(7));
                if (n !== last) seen++;
                if (n < last) bad = "Tab went back from " + last + " to " + n;
                else if (at === r) bad = "the keyboard stayed on the empty place of " + n;
                else if (!/shortcut for Action/.test(name(at))) bad = "Tab stopped on " + name(at);
                else if (!KeyProbe.ringShown(at)) bad = "no ring on " + name(at);
                else if (at.mapToItem(flick, 0, 0).y < 0 || at.mapToItem(flick, 0, at.height).y > flick.height + 1) bad = name(at) + " has the keyboard out of view";
                last = n;
            }
            check(!bad, bad);
            const can = rows().filter(r => r.stops).length;
            check(seen === can, "Tab reached " + seen + " of the " + can + " rows that can be changed");
            row(278).enter();
            for (const want of [277, 276, 275]) {
                while (row(want + 1).holdsKeyboard()) t.keyClick(Qt.Key_Backtab);
                check(row(want).holdsKeyboard(), "Shift+Tab goes back to " + want);
            }
            check(made() < 80, made() + " rows stayed made after walking them all");
        }
        function lit() { return rows().find(r => r.holdsKeyboard()) || null; }
        function litInView(why) {
            const at = scene.activeFocusItem, y = at.mapToItem(flick, 0, 0).y;
            check(lit() && at !== lit(), why + ": the keyboard is on " + scene.name(at) + ", not in a row");
            check(y >= -1 && y + at.height <= flick.height + 1, why + ": what is lit is out of view, at " + Math.round(y));
        }
        function arrowing() {
            const can = rows().filter(r => r.stops).map(r => r.name);
            const walk = (key, want, start) => {
                const met = [];
                let presses = 0;
                row(start).enter();
                t.wait(30);
                met.push(lit().name);
                while (presses++ < 900 && met[met.length - 1] !== want) {
                    t.keyClick(key);
                    const r = lit();
                    if (!r) { check(false, "an arrow left the rows after " + met[met.length - 1] + " for " + scene.name(scene.activeFocusItem)); break; }
                    if (scene.activeFocusItem === r) { check(false, "an arrow stopped on the empty place of " + r.name); break; }
                    if (r.name !== met[met.length - 1]) met.push(r.name);
                }
                return met;
            };
            const cold = row(150);
            check(!cold.item, "row 150 was made before the keyboard came");
            cold.forceActiveFocus(Qt.BacktabFocusReason);
            check(cold.item && cold.holdsKeyboard() && !cold.activeFocusOnTab, "a row that was empty when the keyboard came stays in the way of the arrows");
            const down = walk(Qt.Key_Down, "Action 279", 0);
            check(down.join() === can.join(), "↓ reached " + down.length + " of " + can.length + " rows, in order");
            litInView("after ↓ to the last row");
            const up = walk(Qt.Key_Up, "Action 0", 279);
            check(up.join() === can.slice().reverse().join(), "↑ reached " + up.length + " of " + can.length + " rows, in order");
            litInView("after ↑ to the first row");
            check(made() < 80, made() + " rows stayed made after walking them all with arrows");

            row(2).enter();
            t.wait(30);
            const held = scene.activeFocusItem, still = why => check(scene.activeFocusItem === held && row(2).item, why + " lost the keyboard");
            const y = flick.contentY;
            t.keyClick(Qt.Key_PageDown); t.wait(30);
            check(flick.contentY > y + flick.height / 2 && empty() === 0, "PgDn goes a page down, with its rows there");
            still("PgDn");
            for (let i = 0; i < 5; i++) { t.keyClick(Qt.Key_PageDown); t.wait(5); check(empty() === 0, "PgDn " + i + " showed an empty row"); }
            still("PgDn, six times");
            t.keyClick(Qt.Key_End); t.wait(30);
            check(top(row(279)) >= 0 && top(row(279)) + row(279).height <= flick.height && empty() === 0, "End goes to the last row, and it is there");
            still("End");
            t.keyClick(Qt.Key_PageUp); t.wait(30);
            check(!flick.atYEnd && empty() === 0, "PgUp goes a page up");
            t.keyClick(Qt.Key_Home); t.wait(30);
            check(flick.contentY <= 1 && empty() === 0, "Home goes to the top");
            still("Home");
            t.keyClick(Qt.Key_Down);
            check(lit() === row(3), "the next arrow goes on from the row that was lit, not to " + (lit() ? lit().name : "nothing"));
        }
        function scrolling() {
            page.typeTarget.forceActiveFocus();
            flick.contentY = 0;
            t.wait(30);
            const end = () => flick.contentHeight - flick.height;
            let blank = 0;
            for (let y = 0; y < end(); y += flick.height * 0.7) { flick.contentY = y; blank += empty(); }
            flick.contentY = end();
            t.wait(30);
            check(blank === 0 && empty() === 0, blank + " empty rows came into view");
            check(inView(row(279)), "the end of the page is the last shortcut");
            let jumps = 0;
            for (let i = 0; i < 40; i++) {
                const mark = rows().find(r => inView(r) && top(r) > flick.height / 2), was = top(mark), by = Math.min(180, flick.contentY);
                flick.contentY -= by;
                t.wait(1);
                if (Math.abs(top(mark) - was - by) > 0.5) jumps++;
            }
            check(jumps === 0, "what is on screen jumped " + jumps + " times while scrolling up");
            flick.contentY = 0;
            t.wait(30);
            row(2).enter();
            const held = scene.activeFocusItem;
            flick.contentY = end();
            t.wait(30);
            check(scene.activeFocusItem === held && row(2).item, "a row with the keyboard stays when it is scrolled away");
            KeyBinds.editing = row(5).entry.aid;
            page.typeTarget.forceActiveFocus();
            flick.contentY = 0; t.wait(30);
            const editing = row(5).item;
            flick.contentY = end(); t.wait(30);
            check(editing && row(5).item === editing, "a row being changed stays");
            KeyBinds.editing = "";
            flick.contentY = 0; t.wait(30);
        }
        function searching() {
            const field = page.typeTarget;
            field.forceActiveFocus();
            for (const c of "Action 27") t.keyClick(c);
            t.wait(60);
            check(field.activeFocus && field.text === "Action 27", "typing stays in the field: " + field.text);
            check(rows().length === 13 && empty() === 0, rows().length + " rows for a search with 13 hits, " + empty() + " of them empty");
            field.text = "";
            t.wait(60);
            check(rows().length === 280 && empty() === 0, "clearing the search brings every row back");
            Island.shortcutsQuery = "Action 270";
            t.wait(120);
            check(row(270) && row(270).holdsKeyboard() && inView(row(270)), "a jump to one shortcut lands on it, not on " + name(scene.activeFocusItem));
            field.text = "";
            t.wait(60);
        }
        function changing() {
            flick.contentY = 0;
            page.typeTarget.forceActiveFocus();
            t.wait(30);
            const was = row(3), item = was.item;
            check(find(item, it => it.text === "F3"), "row 3 shows F3");
            KeyBinds.entries = binds("SUPER + F8");
            t.wait(60);
            check(row(3) === was && was.item === item, "a changed shortcut keeps its row");
            check(find(row(3).item, it => it.text === "F8") && !find(row(3).item, it => it.text === "F3"), "the row shows its new keys");
        }
        function leaving() {
            for (let i = 0; i < 6; i++) {
                loader.active = true;
                t.wait(i % 2 ? 120 : 40);
                flick.contentY = i * 900;
                page.typeTarget.text = i % 3 ? "Action 1" : "";
                loader.active = false;
                t.wait(20);
            }
            check(!loader.item, "the page is gone after leaving");
        }
        function said(n, first) {
            const out = [];
            for (let i = 0; i < n; i++)
                out.push({ id: i, start: i * 4000, end: i * 4000 + 3000, text: i === 3 && first ? first : "Line " + i + (i % 5 ? "" : " and a good deal more about the release, the restart banner, who checks it on which machine, and what is still open for the week after that one"),
                    source: "loopback", speakerId: "R", label: "", who: i % 3 ? "Dana" : "You", you: i % 3 === 0 });
            return out;
        }
        function hear(segments) {
            Meeting.feed = Object.assign({}, Meeting.feed, { status: "recording", id: "x", title: "Release sync", startedAt: Date.now() - 724000, segments: segments });
        }
        function talking() {
            Meeting.staged = true;
            Meeting.enabledState = "on";
            Notifs.shareKnown = true;
            Notifs.dndMute = false;
            hear(said(600));
            meeting.active = true;
            t.wait(300);
            const near = find(meeting.item, it => it.shape !== undefined && it.window !== undefined).window, sheet = near.flick;
            const list = () => near.held.rows, at = r => r.mapToItem(sheet, 0, 0).y;
            const shown = r => at(r) + r.height > 0 && at(r) < sheet.height, blank = () => list().filter(r => shown(r) && !r.item).length;
            const line = i => list().find(r => r.modelData.id === i);
            check(list().length === 600 && list().filter(r => r.item).length < 60, list().filter(r => r.item).length + " lines were made of " + list().length);
            check(sheet.atYEnd && blank() === 0 && shown(line(599)), "a live meeting opens on its last line");
            check(line(4).name === "Dana, " + Meeting.stamp(16000) + ": Line 4" && !line(4).item && !line(4).Accessible.ignored, "a line not made yet is read out: " + line(4).name);
            const kept = line(590);
            for (let n = 601; n <= 620; n++) { hear(said(n)); t.wait(5); check(sheet.atYEnd && blank() === 0, "line " + n + " is followed"); }
            check(line(590) === kept, "a new line leaves the others as they are");
            sheet.follow = false;
            sheet.contentY = sheet.contentHeight * 0.4;
            t.wait(40);
            list()[0].parent.forceLayout();
            const mark = list().find(r => shown(r) && at(r) > 100), was = at(mark);
            for (let n = 621; n <= 630; n++) { hear(said(n)); t.wait(5); }
            mark.parent.forceLayout();
            check(Math.abs(at(mark) - was) < 0.5, "new lines moved what is being read by " + (at(mark) - was));
            let jumps = 0;
            for (let i = 0; i < 20; i++) {
                const m = list().find(r => shown(r) && at(r) > sheet.height / 2), y = (m.parent.forceLayout(), at(m));
                sheet.contentY -= 200;
                t.wait(1);
                m.parent.forceLayout();
                if (Math.abs(at(m) - y - 200) > 0.5) jumps++;
            }
            check(jumps === 0 && blank() === 0, "the lines jumped " + jumps + " times while scrolling up, " + blank() + " empty");
            sheet.contentY = 0;
            t.wait(40);
            const third = line(3);
            hear(said(630, "Put right by hand"));
            t.wait(40);
            check(line(3) === third && find(third.item, it => it.text === "Put right by hand"), "a corrected line shows its new words in place");
            Notifs.dndMute = true;
            t.wait(40);
            check(list().length === 0, "sharing the screen takes every line away");
            Notifs.dndMute = false;
            t.wait(40);
            check(list().length === 630 && blank() === 0, "the lines are back after sharing");
            meeting.active = false;
            t.wait(40);
        }
        Timer {
            interval: 300; running: true
            onTriggered: {
                try { scene.opening(); scene.tabbing(); scene.arrowing(); scene.scrolling(); scene.searching(); scene.changing(); scene.leaving(); scene.talking(); }
                catch (e) { scene.check(false, String(e) + " " + e.stack); }
                for (const f of scene.faults) console.log("LAZY_FAULT " + f);
                if (scene.faults.length) console.log("UI_SMOKE_FAILED: " + scene.faults.length);
                console.log("UI_SMOKE_CAPTURED");
                Qt.quit();
            }
        }
    }
}
