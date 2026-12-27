import QtQuick
import QtTest
import Quickshell
import qs.config
import qs.services
import qs.modules.island
import qs.modules.osd
import qs.modules.lock

ShellRoot {
    id: root
    TestCase { id: driver; name: "Motion"; when: false }
    LazyLoader { id: bar; IslandBar {} }
    Osd { id: osd; keysArmed: true }
    Window {
        visible: true
        width: 680; height: 600
        BucketsPanel {
            id: bucket
            fixture: ({ names: { inbox: "Inbox" }, start: 0, rows: [], total: 0 })
        }
        PasswordPill {
            id: pill
            preview: true
            lock: QtObject {
                property string password: ""
                property int failures: 0
                property bool checking: false
                property string error: ""
                property string note: ""
            }
        }
    }
    property int faults: 0
    function check(ok, why) {
        if (!ok) { faults++; console.log("UI_SMOKE_FAILED: " + why); }
    }
    function testShelf(shelf) {
        Notifs.shareKnown = true;
        shelf.phase = "targets";
        check(shelf.visible && shelf.opacity === 0, "shelf flashes at full opacity before entry");
        driver.wait(Theme.handoffMs);
        shelf.phase = "";
        driver.wait(Theme.enterMs + Theme.hoverMs);
        check(!shelf.visible && shelf.opacity === 0, "shelf keeps entering after it is hidden");
    }
    function testPanel(w) {
        if (Theme.reduceMotion) return;
        Island.screen = w.screenName;
        Island.via = "key";
        Island.panel = "launcher";
        const p = w.panelScope;
        w.pv.value = 0.3;
        check(p.opacity > 0 && w.restRow.opacity === 0, "the resting clock overlaps a key-opened panel");
        w.pv.value = 0.5;
        w.sh.value = p.height / 2;
        const alpha = p.opacity, scale = p.scale;
        check(alpha > 0 && alpha < 1 && scale <= 0.51, "Search is blank or clipped halfway in");
        Island.close();
        check(Math.abs(p.opacity - alpha) < 0.001 && Math.abs(p.scale - scale) < 0.001, "Search jumps on a reversal");
        Island.panel = "launcher";
        check(Math.abs(p.opacity - alpha) < 0.001 && Math.abs(p.scale - scale) < 0.001, "Search jumps on reopening");
        Island.close();
    }
    function testHud(w) {
        osd.showBrightness({ label: "Display", value: 62 });
        const card = Array.from(w.contentItem.children).find(c => c.reveal !== undefined);
        card.reveal = 0.5;
        if (Theme.reduceMotion) {
            check(card.width === w.cardW && card.height === w.cardH && card.opacity === 0.5 && card.inner === 1, "reduced HUD still morphs");
        }
        w.dismiss();
        driver.wait(Theme.hudInMs + Theme.hudOutMs);
        for (let i = 0; i < 10 && w.leaving; i++) driver.wait(Theme.handoffMs);
        check(!w.visible && card.reveal === 0, "the entrance keeps writing after dismissal");
        osd.showBrightness({ label: "Display", value: 75 });
        check(card.reveal === 0, "reopening skipped the entrance");
        driver.wait(Theme.hudInMs + Theme.hoverMs);
        w.dismiss();
        driver.wait(Theme.handoffMs);
        const at = card.reveal;
        osd.showBrightness({ label: "Display", value: 80 });
        check(card.reveal === at, "a repeat restarted the HUD");
        driver.wait(Theme.hudInMs + Theme.hoverMs);
        check(w.visible && card.reveal === 1, "a stale exit hid the HUD");
    }
    function testPill() {
        pill.lock.password = "x";
        driver.wait(Theme.handoffMs);
        const row = Array.from(pill.inputField.children).find(c => c instanceof Row);
        const dots = Array.from(row.children).filter(c => c instanceof Rectangle);
        check(dots.length === 5 && dots.every(d => d.opacity === dots[0].opacity && d.scale === 1), "password dots stagger or move");
        pill.lock.password = "";
        check(!row.visible, "cleared dots still showing");
    }
    function testBucket() {
        const empty = bucket.implicitHeight;
        bucket.message = "Saved";
        driver.wait(Theme.hoverMs);
        check(bucket.implicitHeight > empty, "empty Buckets reserves a footer without actions or a message");
    }
    Timer {
        running: true
        interval: Theme.durGentle
        onTriggered: {
            Notifs.peekHeld = true;
            Notifs.peekOn = Quickshell.screens[0].name;
            Notifs.peek = { app: "Fixture", title: "Example", body: "Example", actions: [], test: true };
            bar.active = true;
            driver.wait(Theme.durGentle);
            const wins = RehearsalWindows.store.list;
            try {
                const w = wins.find(w => w && w.panelScope);
                const shown = Notifs.peek;
                root.check(w.peekLoader.item && w.peekLoader.item.item === shown, "missing initial peek");
                Notifs.peek = null;
                if (!Theme.reduceMotion) root.check(w.peekLoader.shown === shown, "a pre-existing peek loses its text on exit");
                driver.wait(Theme.durGentle);
                root.testHud(wins.find(w => w && w.hudState));
                root.testShelf(w.dropShelf);
                root.testPanel(w);
                root.testPill();
                root.testBucket();
            } catch (e) { root.check(false, String(e)); }
            if (!root.faults) console.log("UI_SMOKE_CAPTURED");
            Qt.quit();
        }
    }
}
