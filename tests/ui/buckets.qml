import QtQuick
import QtQuick.Window
import QtTest
import Quickshell
import qs.components
import qs.config
import qs.services
import qs.modules.island

ShellRoot {
    Window {
        id: scene
        visible: true
        width: 640; height: 760
        color: Theme.glassSolid
        property var opened: []
        property int faults: 0
        Loader { id: loader; width: 600; height: 720; focus: true; active: false; sourceComponent: BucketsPanel {} }
        TestCase { id: t; name: "Buckets"; when: false }
        function check(ok, what) { if (!ok) { faults++; console.log("UI_SMOKE_FAILED: " + what); } }
        function until(done) { for (let i = 0; i < 60 && !done(); i++) t.wait(50); t.wait(80); return done(); }
        function name() { return String(scene.activeFocusItem?.Accessible?.name || ""); }
        function usable(what) {
            const it = scene.activeFocusItem;
            let shown = !!it && it.visible && it !== loader.item && it !== loader;
            check(shown && name() !== "", what + " leaves the keyboard on " + (shown ? it : "nothing"));
        }
        function press(label) {
            for (let i = 0; i < 40; i++) {
                if (name() === label) { t.keyClick(Qt.Key_Space); t.wait(120); return true; }
                t.keyClick(Qt.Key_Tab);
            }
            check(false, "Tab never reached " + label);
            return false;
        }
        function save(text) { let done = false; Buckets.submit({ op: "save", text: text, key: "inbox" }, () => done = true); until(() => done); }
        function receive(text) {
            PhoneTransfer.receivedText({ state: "done", text, sender: "Phone" });
            check(until(() => !PhoneTransfer.detail.saving), "the receipt did not finish");
            return PhoneTransfer.detail.bucket || {};
        }
        function phonePage(query) {
            let page = null;
            Buckets.submit({ op: "page", query }, result => page = result);
            check(until(() => !!page), "the phone page did not load");
            return page || {};
        }
        function run() {
            const note = receive("made-up-code-4582");
            check(!note.ids && note.label === "Text not saved" && phonePage("").total === 0, "a private message was saved");
            const mixed = receive("private line\nA link https://site29.test/post");
            check(mixed.moreText && mixed.ids && phonePage("private").total === 0 && phonePage("A link").total === 1, "the wrong lines were saved");
            PhoneTransfer.saveBucket({ op: "save", key: mixed.key, text: PhoneTransfer.detail.text, fullText: true });
            check(until(() => PhoneTransfer.detail.bucket?.label === "1 link → Inbox · Full text saved") && phonePage("private").total === 1,
                  "explicitly saving the full message did not work");
            PhoneTransfer.cancel();
            const links = [];
            for (let i = 0; i < 30; i++) links.push("https://site" + i + ".test/post");
            save(links.join("\n"));
            loader.active = true;
            const p = loader.item;
            check(until(() => p.page.total === 30), "30 links did not arrive");
            check(name() === "Search this bucket", "opening does not focus Search");
            const query = scene.activeFocusItem;
            t.keyClick(Qt.Key_A);
            t.keyClick(Qt.Key_Home);
            t.keyClick(Qt.Key_Delete, Qt.ControlModifier);
            check(!query.text && p.page.total === 30 && !p.page.undo, "editing the query deleted a row");
            t.keyClick(Qt.Key_Z, Qt.ControlModifier);
            check(query.text === "a", "undo did not restore the query");
            t.keyClick(Qt.Key_Escape);
            check(!query.text && query.activeFocus, "Escape did not clear the query");
            const next = p.page.rows[1].id;
            t.keyClick(Qt.Key_2, Qt.ControlModifier);
            check(until(() => p.page.total === 29 && p.selected?.id === next), "Ctrl+2 must select the next row");
            check(p.message === "Moved to Inspiration", "Ctrl+2 used the wrong bucket");
            t.keyClick(Qt.Key_Z, Qt.ControlModifier);
            check(until(() => p.page.total === 30 && !p.page.undo), "Ctrl+Z must undo the move");
            press("Bucket settings");
            check(p.view === "settings", "settings did not open");
            usable("Bucket settings");
            press("New bucket");
            t.keyClick(Qt.Key_A);
            t.keyClick(Qt.Key_Return);
            check(until(() => p.name === "a" && p.browsing), "a bucket was not made");
            check(name() === "Search this bucket", "making a bucket does not return to Search");
            press("Bucket settings");
            press("Remove");
            usable("Remove");
            check(name() !== "Remove bucket", "Remove puts the keyboard on the dangerous button");
            press("Remove bucket");
            check(until(() => p.key === "inbox" && p.page.total === 30), "the bucket was not removed");
            check(name() === "Search this bucket", "removing a bucket does not return to Search");

            t.keyClick(Qt.Key_Down);
            const uid = p.selected.id;
            t.keyClick(Qt.Key_K, Qt.ControlModifier);
            t.wait(150);
            const move = p.actions(p.selected).findIndex(a => a.text === "Move to bucket");
            check(move >= 0, "an item cannot move to another bucket");
            if (move >= 0) {
                for (let i = 0; i < move; i++) t.keyClick(Qt.Key_Down);
                t.keyClick(Qt.Key_Return);
                t.wait(150);
                t.keyClick(Qt.Key_Down);
                t.keyClick(Qt.Key_Return);
                check(until(() => p.page.total === 29), "the item did not move");
                check(p.key === "inbox" && !p.page.rows.some(r => r.id === uid), "moving left the wrong list");
                check(p.message === "Moved to Replicate", "moving says " + p.message);
                check(name() === "Search this bucket", "moving does not return to Search");
            } else t.keyClick(Qt.Key_Escape);

            const other = p.page.rows[3];
            p.actions(other).find(a => a.text === "Move to bucket")?.triggered();
            t.wait(150);
            t.keyClick(Qt.Key_Return);
            check(until(() => p.page.total === 28) && !p.page.rows.some(r => r.id === other.id), "the menu of another row moves the selected one");

            press("Turn on");
            check(until(() => p.page.fetch), "previews did not turn on");
            usable("Turn on");
            p.stopPreviews();

            Notifs.dndMute = true;
            t.wait(100);
            check(p.hidden && !p.page.names && !p.selected, "sharing leaves items in memory");
            Notifs.dndMute = false;
            check(until(() => p.page.total > 0), "the items did not come back");
            check(name() === "Search this bucket", "after sharing the keyboard is on " + name());
            loader.active = false;
            t.wait(200);
            check(!Buckets.queue.length, "closing leaves a queue");
            console.log("BUCKETS_DONE faults " + faults);
            console.log("UI_SMOKE_CAPTURED");
            Qt.quit();
        }
        Timer { interval: 300; running: true; onTriggered: { Notifs.shareKnown = true; Island.panel = "buckets"; scene.run(); } }
    }
}
