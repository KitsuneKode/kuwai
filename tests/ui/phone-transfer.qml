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
            if (PhoneTransfer.submitted || PhoneTransfer.accepted) throw new Error("a double click accepted a new request");
            expect(() => !PhoneTransfer.guarded, "guard ends");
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
            expect(() => PhoneTransfer.stage === "trust", "third request");
            shelf.phone.answer("trust");
            expect(() => PhoneTransfer.stage === "ask", "third prompt");
            PhoneTransfer.approved = true;
            Saver.locked = true;
            expect(() => PhoneTransfer.running, "accepted before the lock");
            PhoneTransfer.update({ state: "listening", ip: "127.0.0.1", minutes: 9 });
            expect(() => !PhoneTransfer.running && PhoneTransfer.idle, "a lost phone can't leave the lock screen listening");
            Saver.locked = false;
            for (let i = 0; i < 6; i++) {
                PhoneTransfer.start("ready");
                expect(() => PhoneTransfer.stage === "offline" && !PhoneTransfer.running, "away " + i);
            }
            if (PhoneTransfer.tries !== 6) throw new Error("counted " + PhoneTransfer.tries);
            PhoneTransfer.always = true;
            PhoneTransfer.tries = 6;
            clock.wait(50);
            expect(() => PhoneTransfer.idle, "rests away from its Wi-Fi");
            PhoneTransfer.tries = 0;
            expect(() => !PhoneTransfer.idle, "tries again after a change");
            PhoneTransfer.always = false;
            Island.phoneShow("test", "receive");
            expect(() => PhoneTransfer.stage === "trust", "last request");
            PhoneTransfer.cancel();
            shelf.close();
            expect(() => PhoneTransfer.idle, "no worker or timers");
            for (const lock of [false, true]) {
                PhoneTransfer.start("receive", "firewall");
                Island.phoneShow("test", "resume");
                expect(() => shelf.phone && PhoneTransfer.stage === "trust", "firewall network");
                shelf.phone.answer("trust");
                expect(() => shelf.phone.blocked && PhoneTransfer.label === "Blocked", "blocked");
                if (shelf.phone.title.includes("Ready")) throw new Error("blocked receiver says ready");
                if (lock) {
                    Saver.locked = true;
                    expect(() => PhoneTransfer.idle && !shelf.open, "lock closes permission");
                    Saver.locked = false;
                    break;
                }
                shelf.phone.answer("firewall");
                expect(() => shelf.phone.authorizing, "password");
                expect(() => PhoneTransfer.detail.permission === "cancelled" && shelf.phone.blocked, "declined");
                shelf.phone.answer("firewall");
                expect(() => PhoneTransfer.detail.permission === "allowed" && !shelf.phone.blocked && PhoneTransfer.running, "allowed");
                PhoneTransfer.cancel();
                shelf.close();
                expect(() => PhoneTransfer.idle, "receiver stopped");
            }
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
