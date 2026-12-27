import QtQuick
import QtQuick.Window
import QtTest
import Quickshell
import qs.services
import qs.modules.island

ShellRoot {
    Window {
        id: scene
        visible: true
        width: 900; height: 640
        DropShelf { id: shelf; screenName: "test" }
        TestCase { id: clock; name: "PhoneTransfer"; when: false }
        function expect(condition, label) {
            const end = Date.now() + 3000;
            while (!condition() && Date.now() < end) clock.wait(10);
            if (!condition()) throw new Error(label + " at " + PhoneTransfer.stage);
        }
        function field(root) {
            if (root.placeholder === "Phone name" && root.visible) return root;
            for (const child of root.children || []) {
                const found = field(child);
                if (found) return found;
            }
            return null;
        }
        function run() {
            Notifs.shareKnown = true;
            expect(() => !PhoneTransfer.hidden && PhoneTransfer.idle, "idle");
            Island.phoneShow("test", "receive");
            expect(() => PhoneTransfer.stage === "trust", "network");
            shelf.phone.answer("trust");
            expect(() => PhoneTransfer.stage === "ask", "prompt");
            shelf.phone.answer("accept");
            expect(() => PhoneTransfer.busy, "accepted");
            Island.panel = "calendar";
            expect(() => !shelf.open && PhoneTransfer.running && PhoneTransfer.marked, "survives another panel");
            Island.panel = "";
            Island.phoneShow("test", "resume");
            expect(() => shelf.phone && shelf.phone.busy && PhoneTransfer.fraction === 0.4, "reopen");
            Saver.locked = true;
            expect(() => !shelf.open && !PhoneTransfer.marked && PhoneTransfer.running, "private transfer");
            expect(() => PhoneTransfer.stage === "done" && !PhoneTransfer.running, "locked completion");
            Saver.locked = false;
            expect(() => PhoneTransfer.marked, "receipt");
            Island.phoneShow("test", "resume");
            expect(() => shelf.phone && shelf.phone.saved, "saved file");
            const aliasBox = field(shelf.phone);
            if (!aliasBox || aliasBox.text !== "Test") throw new Error("prefill");
            aliasBox.text = "Family";
            shelf.phone.remember();
            expect(() => PhoneTransfer.detail.remembered === "Family" && shelf.phone.saved && !PhoneTransfer.running, "remember");
            shelf.close();
            Island.phoneFile("test", "/home/test/photo.png");
            expect(() => PhoneTransfer.stage === "choose" && !PhoneTransfer.running, "picker");
            clock.wait(100);
            clock.keyClick(Qt.Key_Return);
            expect(() => PhoneTransfer.stage === "done" && !PhoneTransfer.running, "Enter sends");
            shelf.close();
            Island.phoneShow("test", "receive");
            expect(() => PhoneTransfer.stage === "trust", "second request");
            shelf.phone.answer("trust");
            expect(() => PhoneTransfer.stage === "ask", "second prompt");
            Notifs.shareKnown = false;
            expect(() => PhoneTransfer.idle && !shelf.open && !PhoneTransfer.marked, "privacy stop");
            Notifs.shareKnown = true;
            Island.phoneShow("test", "receive");
            expect(() => PhoneTransfer.stage === "trust", "last request");
            PhoneTransfer.cancel();
            shelf.close();
            expect(() => PhoneTransfer.idle, "no worker or timers");
            clock.wait(200);
            expect(() => PhoneTransfer.idle && !PhoneTransfer.stage, "stays idle");
        }
        Timer {
            interval: 400
            running: true
            onTriggered: {
                try { scene.run(); console.log("UI_SMOKE_CAPTURED"); }
                catch (e) { console.log("UI_SMOKE_FAILED: " + e); }
                Qt.quit();
            }
        }
    }
}
