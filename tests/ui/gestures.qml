// The swipe, driven by a real pointer in a private window (bin/kuwai-ui-test
// --case gestures --motion full). What a gesture has to do, each as a check:
//
//   while the pointer is down the row IS the pointer (1:1, fade tied to distance)
//   let go short and slow: it comes home; past 40 % of its width: it leaves
//   a flick leaves from anywhere; a flick back home keeps it
//   caught on its way home, it stays under the pointer (no jump)
//   sent away by a button it leaves without a throw
//   Escape, a lost pointer: home; a sheet caught opening or leaving stays in the hand (Pull)
//
// and the lock screen's cards are that same swipe (they had their own once).
// With --motion reduced the same run checks that nothing is left mid-way.
import QtQuick
import QtQuick.Window
import QtTest
import Quickshell
import qs.components
import qs.config
import qs.services
import qs.modules.lock
import qs.modules.notifications

ShellRoot {
    Window {
        id: scene
        visible: true
        width: 480; height: 640
        color: Theme.glassSolid
        property int went: 0                  // times the row said it was leaving

        Rectangle {
            id: row
            x: 40; y: 20
            width: 400; height: 56; radius: Theme.r2
            color: Theme.pill
            transform: Translate { x: swipe.offset }
            opacity: swipe.fade
            Label { anchors.centerIn: parent; text: "Swipe me" }
            SwipeAway { id: swipe; span: row.width; onLeaving: scene.went++ }
        }
        LockNotifs { id: lockStack; x: 25; y: 120 }
        Rectangle {
            id: panelBox
            x: 40; y: 470
            width: 400; height: 140
            color: Theme.pill
            property int clicks: 0
            MouseArea { anchors.fill: parent; onClicked: panelBox.clicks++ }
            opacity: 1 - boxPull.lift / 200
            transform: Translate { x: boxPull.shiftX; y: boxPull.shiftY }
            Pull {
                id: boxPull
                property int went1: 0
                property real lastV: 0
                along: "y"
                room: 120
                onWent: (way, v) => { went1++; lastV = v; }
            }
            Item { id: edge; z: -1; y: parent.height - height; width: parent.width; height: 36; PullHandler { id: edgeDrag; pull: boxPull } }
        }
        Spring { id: melt; tier: Theme.surfaceIn; epsilon: 0.001; target: sheet.up ? 1 : 0 }
        Rectangle {
            id: sheet
            property bool up: false
            property int closes: 0
            property int opens: 0
            readonly property alias pull: sheetPull
            x: 60; y: 200; z: 9
            visible: melt.value > 0.01
            width: 100 + 260 * Math.max(0, melt.value); height: sheetPull.tall
            color: Theme.pill
            MeltPull {
                id: sheetPull
                melt: melt; open: sheet.up; rest: 34; full: 400
                onClosed: { sheet.closes++; sheet.up = false; }
                onReopened: { sheet.opens++; sheet.up = true; }
            }
            PullHandler { pull: sheetPull }
        }
        Component {
            id: note
            QtObject {
                property int nid: 0
                property real time: Date.now()
                property string app: "Mail"
                property string title: ""
                property string body: ""
                property string full: ""
                property string severity: "warning"
                property string groupKey: ""
                property string status: ""
                property string statusGlyph: ""
                property string statusTone: ""
                property string icon: ""
                property bool discard: false
                property bool quiet: false
                property bool popup: false
                property bool hasDefault: true
                property int urgency: 1
                property var actions: []
                property var notification: null
                function toJson() { return ({ nid: nid, time: time, app: app, title: title, body: body, groupKey: groupKey }); }
            }
        }

        Component {
            id: toastNote
            NotifItem { app: "Mail"; title: "Invoice 2041"; body: "Due Friday"; severity: "normal"; popup: true; expireMs: 0 }
        }
        Component {
            id: toastHost
            Item {
                id: host
                property var only
                readonly property alias card: toast
                x: 30; y: 330; z: 5
                width: Theme.toastWidth; height: 200
                QtObject {
                    id: stackStub
                    property var engaged: null
                    property int focusedIdx: 0
                    property bool interacting: false
                    property var keyCard: null
                    property bool pinnedOpen: false
                    property int typing: 0
                    property string typingOn: ""
                }
                QtObject {
                    id: laneStub
                    property bool expanded: false
                    property bool open: false
                    property bool keys: false
                    property string name: "test"
                    property real frontHeight: 90
                    readonly property var live: host.only.flung || host.only.leaving ? [] : [host.only]
                    function offsetOf(i) { return 0; }
                }
                NotifCard { id: toast; modelData: host.only; stack: stackStub; lane: laneStub }
            }
        }

        TestCase { id: driver; name: "Gestures"; when: false }
        readonly property real cy: row.y + row.height / 2
        readonly property real cx: row.x + row.width / 2
        function fail(reason) {
            console.log("UI_SMOKE_FAILED: " + reason + " (offset " + Math.round(swipe.offset) + ", gone " + swipe.gone + ", went " + scene.went + ")");
            scene.contentItem.grabToImage(result => { result.saveToFile("/out/gestures-failure.png"); Qt.quit(); });
        }
        function near(a, b, tol) { return Math.abs(a - b) <= tol; }
        // Press on the row and move `to` px sideways in `steps` moves, `ms` apart.
        function pull(to, steps, ms, y) {
            const at = y === undefined ? cy : y;
            driver.mousePress(scene.contentItem, cx, at, Qt.LeftButton);
            for (let i = 1; i <= steps; i++) driver.mouseMove(scene.contentItem, cx + to * i / steps, at, ms, Qt.LeftButton);
        }
        function drop(to, y) { driver.mouseRelease(scene.contentItem, cx + to, y === undefined ? cy : y, Qt.LeftButton); driver.wait(16); }
        function home() { swipe.reset(); driver.wait(50); }

        function at(y) { driver.mouseMove(scene.contentItem, 240, y, 16, Qt.LeftButton); }
        function press(y) { driver.mousePress(scene.contentItem, 240, y, Qt.LeftButton); }
        function letGo(y) { driver.mouseRelease(scene.contentItem, 240, y, Qt.LeftButton); }
        function flick(from, to, ms) {
            const t0 = Date.now();
            for (let k = 0; k < 1;) { k = Math.min(1, (Date.now() - t0 + 8) / ms); driver.mouseMove(scene.contentItem, 240, from + (to - from) * k, 8, Qt.LeftButton); }
        }
        function up(from, px, steps) { press(from); for (let i = 1; i <= steps; i++) at(from - px * i / steps); }
        function onePull(still) {
            scene.requestActivate();
            for (let i = 0; i < 40 && !scene.active; i++) driver.wait(25);
            if (!scene.active) return "the test window never got the keyboard";
            const p = boxPull, y = panelBox.y + panelBox.height - 18;
            driver.mouseClick(scene.contentItem, 240, y, Qt.LeftButton);
            driver.wait(50);
            if (panelBox.clicks !== 1 || p.went1) return "a tap on a panel's edge did not reach the control under it";
            up(y, 60, 10);
            if (!near(p.at, 60, 1)) return "60 px up did not pull the panel 60 px (pulled " + p.at + ")";
            at(y - 80);
            if (!near(p.at, 80, 1)) return "20 more px of pointer did not pull 20 more px";
            at(y - 200);
            if (p.at <= 120 || p.at >= 145) return "past the end the panel did not resist (" + p.at + ")";
            at(y - 80);
            if (!near(p.at, 80, 1)) return "back from past the end, the panel is not under the pointer (" + p.at + ")";
            driver.wait(180);
            letGo(y - 80);
            if (p.went1 !== 1 || Math.abs(p.lastV) > 0.05) return "let go past the line and still, it did not go, or was thrown (" + p.lastV + ")";
            if (panelBox.clicks !== 1) return "a pull also clicked the control under it";
            driver.wait(400);
            up(y, 30, 6); driver.wait(180); letGo(y - 30); driver.wait(400);
            if (p.went1 !== 1 || !near(p.at, 0, 0.5)) return "a short, stopped pull did not come home";
            for (let go = 0; go < 12 && p.went1 === 1; go++) {
                press(y);
                const t0 = Date.now();
                flick(y, y - 36, 32);
                const quick = Date.now() - t0 < 60;
                letGo(y - 36);
                if (quick) break;
                driver.wait(400);
            }
            if (p.went1 !== 2 || p.lastV < Theme.swipeFlick) return "a flick short of the line did not go (" + p.lastV + " px/ms)";
            driver.wait(400);
            up(y, 135, 12); flick(y - 135, y - 51, 100); letGo(y - 51);
            if (p.went1 !== 2) return "a flick back past the line still went";
            driver.wait(400);
            up(y, 100, 10);
            driver.keyClick(Qt.Key_Escape);
            if (p.held) return "Escape did not let go of the pull";
            at(y - 110); driver.wait(still ? 20 : 400);
            if (!near(p.at, 0, 0.5)) return "after Escape the panel went on following the pointer (" + p.at + ")";
            letGo(y - 110);
            if (p.went1 !== 2) return "after Escape, letting go still sent it away";
            up(y, 100, 10);
            edge.visible = false;
            driver.wait(20);
            if (p.held || p.went1 !== 2) return "a lost pointer counted as letting go (held " + p.held + ", went " + p.went1 + ")";
            letGo(y - 100); edge.visible = true; driver.wait(400);
            if (p.went1 !== 2 || !near(p.at, 0, 0.5)) return "a lost pointer did not send the panel home";
            up(y, 100, 10);
            edgeDrag.enabled = false;
            at(y - 101); driver.wait(20);
            if (p.held || p.went1 !== 2) return "a drag switched off under the hand counted as letting go";
            letGo(y - 101); edgeDrag.enabled = true; driver.wait(400);
            if (still) return "";
            for (let go = 0; go < 12; go++) {
                p.went1 = 0;
                up(y, 40, 8); driver.wait(180); letGo(y - 40); driver.wait(20 + 6 * go);
                const was = p.at;
                press(y - 20);
                at(y - 26);
                const hold = p.at;
                if (was > 3 && was < 39 && hold > 7) {
                    if (hold > was + 7) return "caught on its way home the panel jumped (" + was + " to " + hold + ")";
                    at(y - 46);
                    if (!near(p.at, hold + 20, 1)) return "a caught panel does not follow the pointer";
                    letGo(y - 46); driver.wait(500);
                    return "";
                }
                letGo(y - 26); driver.wait(500);
            }
            return "the panel was never caught on its way home";
        }
        function sheetPull(still) {
            const s = sheet;
            s.up = true; driver.wait(still ? 60 : 900);
            if (!near(s.height, 400, 1)) return "the sheet did not open (" + s.height + ")";
            up(560, 60, 10);
            if (!near(s.height, 340, 1)) return "the sheet is not under the pointer (" + s.height + ")";
            driver.wait(180); letGo(500); driver.wait(still ? 40 : 900);
            if (s.closes !== 1 || s.visible) return "a sheet pulled past the line did not close";
            if (still) return "";
            for (let go = 0; go < 12; go++) {
                s.up = true; driver.wait(90);
                const was = s.height, wide = s.width;
                press(230); at(224);
                const h = s.height;
                if (was > 60 && was < 360 && s.pull.held) {
                    if (h < was - 7) return "caught while opening the sheet jumped (" + was + " to " + h + ")";
                    driver.wait(200);
                    if (!near(s.height, h, 1)) return "held still while opening, the sheet kept moving (" + h + " to " + s.height + ")";
                    if (s.width < wide) return "caught while opening, the sheet's width jumped back";
                    at(204);
                    if (!near(s.height, h - 20, 1)) return "a sheet caught while opening does not follow the pointer";
                    driver.wait(180); letGo(204); driver.wait(900);
                    if (!s.up || !near(s.height, 400, 1)) return "caught while opening and let go, the sheet did not finish opening (" + s.height + ")";
                    up(560, 20, 4); driver.wait(180);
                    at(420); driver.wait(180); letGo(420); driver.wait(40);
                    const out = s.height, went = s.closes, back = s.opens;
                    press(230); at(224);
                    const caught = s.height;
                    if (went !== 2 || out < 60) return "the sheet was not on its way out (" + went + ", " + out + ")";
                    if (s.opens !== back + 1) return "a sheet on its way out could not be caught";
                    if (caught > out + 1 || caught < out - 90) return "caught on its way out the sheet jumped (" + out + " to " + caught + ")";
                    driver.wait(200);
                    if (!near(s.height, caught, 1.5)) return "held on its way out, the sheet kept moving (" + caught + " to " + s.height + ")";
                    for (let y = 240; y <= 600; y += 30) at(y);
                    letGo(600); driver.wait(900);
                    if (!s.up || !near(s.height, 400, 1)) return "caught on its way out and pushed back, the sheet did not stay (" + s.height + ")";
                    s.up = false; driver.wait(900);
                    return "";
                }
                letGo(224); s.up = false; driver.wait(900);
            }
            return "the sheet was never caught while opening";
        }

        Timer {
            interval: 1000; running: true
            onTriggered: {
                const still = Theme.reduceMotion;

                // 1 · Down: the row is the pointer, and the fade is the distance.
                scene.pull(80, 8, 20);
                if (!swipe.active) { scene.fail("a sideways drag did not take the row"); return; }
                const first = swipe.offset;
                if (!scene.near(first, 80, 14)) { scene.fail("the row is not under the pointer after 80 px"); return; }
                driver.mouseMove(scene.contentItem, scene.cx + 100, scene.cy, 20, Qt.LeftButton);
                if (!scene.near(swipe.offset - first, 20, 1)) { scene.fail("20 px of pointer did not move the row 20 px"); return; }
                if (!scene.near(swipe.fade, 1 - swipe.offset / row.width, 0.01)) { scene.fail("the fade is not the distance travelled"); return; }

                // 2 · Let go short, having stopped: it comes home, and says nothing.
                driver.wait(180);
                scene.drop(100);
                if (swipe.gone || scene.went !== 0) { scene.fail("a short, stopped drag sent the row away"); return; }
                driver.wait(700);
                if (!scene.near(swipe.offset, 0, 1)) { scene.fail("the row did not come home"); return; }

                // 3 · Caught on its way home: it stays under the pointer.
                if (!still) {
                    let flying = 0;
                    for (let go = 0; go < 12; go++) {
                        if (go) { scene.drop(24); scene.home(); driver.wait(500); }
                        scene.pull(150, 10, 16);
                        driver.wait(180);
                        scene.drop(150);
                        driver.wait(30);
                        flying = swipe.offset;
                        scene.pull(24, 3, 4);                        // press again where the pointer is and nudge it
                        if (flying > 20 && flying < 150 && swipe.active && swipe.grab >= 5) break;
                    }
                    if (flying <= 20 || flying >= 150) { scene.fail("the row was never on its way home after release"); return; }
                    if (!swipe.active) { scene.fail("the row could not be caught mid-flight"); return; }
                    const held = swipe.offset;
                    // From where it was when the hand took it (it flew on for the few
                    // milliseconds a drag takes to be recognised), not from home.
                    if (swipe.grab < 5 || swipe.grab > flying + 1) { scene.fail("caught mid-flight, the row was not taken from where it was (was " + Math.round(flying) + ", taken at " + Math.round(swipe.grab) + ")"); return; }
                    if (!scene.near(held, swipe.grab + 24, 1.5)) { scene.fail("caught mid-flight, the row jumped away from the pointer"); return; }
                    driver.wait(200);
                    if (!scene.near(swipe.offset, held, 1)) { scene.fail("held still, the row kept moving"); return; }
                    scene.drop(24);
                    driver.wait(700);
                    if (swipe.gone || !scene.near(swipe.offset, 0, 1)) { scene.fail("released after a catch, the row did not come home"); return; }
                }

                // 4 · A flick leaves from a quarter of the way.
                scene.pull(100, 4, 8);
                scene.drop(100);
                if (!swipe.gone || scene.went !== 1) { scene.fail("a flick outward did not send the row away"); return; }
                driver.wait(700);
                if (!scene.near(Math.abs(swipe.offset), row.width, 2) || swipe.fade > 0.02) { scene.fail("a row that left is not out and faded"); return; }
                scene.home();

                // 5 · Past 40 % of its width, however slowly.
                scene.pull(180, 12, 20);
                driver.wait(180);
                scene.drop(180);
                if (!swipe.gone || scene.went !== 2) { scene.fail("released past 40 % of its width, the row stayed"); return; }
                driver.wait(400);
                scene.home();

                // 6 · Out, then flicked back: it stays, though it is let go past the line.
                // (A hand's flick: about a tenth of a second. Speed is read over the
                // last 100 ms of the drag, so a twitch shorter than that is not one.)
                scene.pull(340, 17, 20);
                for (let i = 1; i <= 6; i++) driver.mouseMove(scene.contentItem, scene.cx + 340 - 25 * i, scene.cy, 16, Qt.LeftButton);
                scene.drop(190);
                if (swipe.gone || scene.went !== 2) { scene.fail("flicked back toward home, the row left anyway"); return; }
                driver.wait(700);
                if (!scene.near(swipe.offset, 0, 1)) { scene.fail("flicked back, the row did not come home"); return; }

                // 7 · Sent away by a button: it leaves, with no throw.
                swipe.away(-1);
                if (!swipe.gone || scene.went !== 3 || swipe.sx.velocity !== 0) { scene.fail("away() did not send the row off from rest"); return; }
                driver.wait(700);
                if (!scene.near(swipe.offset, -row.width, 2)) { scene.fail("away(-1) did not end one width to the left"); return; }

                driver.wait(1200);
                if (swipe.gone || !scene.near(swipe.offset, 0, 1) || swipe.fade < 0.99) { scene.fail("a row whose item stayed was left out of sight"); return; }

                scene.home(); scene.went = 0;
                scene.pull(150, 10, 12);
                driver.keyClick(Qt.Key_Escape);
                driver.mouseMove(scene.contentItem, scene.cx + 170, scene.cy, 16, Qt.LeftButton);
                driver.wait(still ? 20 : 400);
                if (!scene.near(swipe.offset, 0, 1)) { scene.fail("after Escape the row went on following the pointer"); return; }
                scene.drop(170);
                if (swipe.gone || scene.went !== 0) { scene.fail("after Escape, letting go still sent the row away"); return; }
                scene.pull(150, 10, 12);
                swipe.enabled = false;
                driver.wait(still ? 20 : 400);
                if (swipe.gone || scene.went !== 0 || !scene.near(swipe.offset, 0, 1)) { scene.fail("a lost pointer sent the row away"); return; }
                scene.drop(150);
                swipe.enabled = true;

                // 8 · The lock screen's card is the same swipe: a flick clears its conversation.
                Notifs.shareKnown = true;
                const a = note.createObject(scene, { nid: 1, title: "Dentist moved", body: "Friday at 10:30", app: "Calendar", groupKey: "cal-dentist" });
                const b = note.createObject(scene, { nid: 2, title: "Build failed", body: "2 tests", app: "CI", groupKey: "ci", time: Date.now() - 60000 });
                Notifs.lastSeen = Date.now() - 600000;
                Notifs.items = [a, b];
                driver.wait(500);
                if (lockStack.shownGroups.length !== 2) { scene.fail("the lock stack did not show two conversations"); return; }
                const top = lockStack.y + 36;
                scene.pull(60, 6, 20, top);
                const mid = driver.findChild(lockStack, "") && Notifs.items.length;
                if (mid !== 2) { scene.fail("a card cleared while it was still held"); return; }
                driver.wait(180);
                scene.drop(60, top);
                driver.wait(500);
                if (Notifs.items.length !== 2) { scene.fail("a short, stopped drag cleared a lock-screen card"); return; }
                scene.pull(110, 4, 8, top);
                scene.drop(110, top);
                driver.wait(600);
                if (Notifs.items.length !== 1 || Notifs.items[0].groupKey !== "ci") { scene.fail("a flick did not clear the lock-screen card's conversation (left: " + Notifs.items.length + ")"); return; }

                const c = note.createObject(scene, { nid: 3, title: "Ada Lovelace", body: "Lunch on Thursday?", groupKey: "mail-ada" });
                const d = note.createObject(scene, { nid: 4, title: "Your code", body: "Your code is 482913", app: "Bank", groupKey: "bank", time: Date.now() - 30000 });
                Notifs.items = [c, d, b];
                driver.wait(500);
                if (lockStack.shownGroups.length !== 3) { scene.fail("the lock stack did not show three conversations"); return; }
                scene.pull(110, 4, 8, top);
                scene.drop(110, top);
                driver.wait(600);
                if (Notifs.items.length !== 3) { scene.fail("a flick cleared a hidden message on the lock screen"); return; }
                scene.pull(300, 15, 20, top);
                driver.wait(180);
                scene.drop(300, top);
                driver.wait(600);
                if (Notifs.items.length !== 3) { scene.fail("a long drag cleared a hidden message on the lock screen"); return; }
                const second = lockStack.y + 36 + 90;
                scene.pull(110, 4, 8, second);
                scene.drop(110, second);
                driver.wait(600);
                if (Notifs.items.length !== 3) { scene.fail("a flick cleared a code on the lock screen"); return; }
                Notifs.shareKnown = false;

                const why = scene.onePull(still) || scene.sheetPull(still);
                if (why) { scene.fail(why); return; }

                Notifs.items = [];
                const thrown = toastNote.createObject(scene);
                const host = toastHost.createObject(scene.contentItem, { only: thrown });
                driver.wait(500);
                for (let i = 0, y = -1; i < 40 && (host.card.opacity < 1 || y !== host.y); i++) { y = host.y; driver.wait(100); }
                const ty = host.y + 40, tx = host.x + 200;
                driver.mousePress(scene.contentItem, tx, ty, Qt.LeftButton);
                for (let i = 1; i <= 4; i++) driver.mouseMove(scene.contentItem, tx + 20 * i, ty, 16, Qt.LeftButton);
                if (!scene.near(host.card.swipeX, 80, 1)) { scene.fail("a held toast is not the pointer (80 px gave " + host.card.swipeX + ")"); return; }
                driver.mouseRelease(scene.contentItem, tx + 80, ty, Qt.LeftButton);
                if (still ? thrown.popup : !thrown.flung) { scene.fail("a toast let go past the distance did not leave"); return; }
                if (!still) {
                    for (let i = 0; i < 30 && host.card.swipeX <= 80; i++) driver.wait(8);
                    const at = host.card.swipeX;
                    if (at <= 80 || host.card.opacity >= 1) { scene.fail("a thrown toast is not in flight (" + at + ")"); return; }
                    driver.mousePress(scene.contentItem, 440, ty, Qt.LeftButton);
                    driver.mouseMove(scene.contentItem, 434, ty, 1, Qt.LeftButton);
                    driver.mouseMove(scene.contentItem, 428, ty, 1, Qt.LeftButton);
                    if (thrown.flung || !host.card.swiping || host.card.opacity < 1) { scene.fail("a toast caught mid-flight went on leaving"); return; }
                    const held = host.card.swipeX;
                    driver.mouseMove(scene.contentItem, 408, ty, 1, Qt.LeftButton);
                    if (!scene.near(host.card.swipeX, held - 20, 1)) { scene.fail("a caught toast does not follow the pointer"); return; }
                    for (let x = 400; x > 120; x -= 20) driver.mouseMove(scene.contentItem, x, ty, 8, Qt.LeftButton);
                    driver.wait(180);
                    driver.mouseRelease(scene.contentItem, 120, ty, Qt.LeftButton);
                    driver.wait(600);
                    driver.mousePress(scene.contentItem, tx, ty, Qt.LeftButton);
                    for (let i = 1; i <= 5; i++) driver.mouseMove(scene.contentItem, tx + 20 * i, ty, 16, Qt.LeftButton);
                    driver.keyClick(Qt.Key_Escape);
                    driver.mouseRelease(scene.contentItem, tx + 100, ty, Qt.LeftButton);
                    driver.wait(500);
                    if (thrown.flung || !scene.near(host.card.swipeX, 0, 1) || !thrown.popup) { scene.fail("a toast caught and brought back did not come home (" + host.card.swipeX + ")"); return; }
                }

                scene.contentItem.grabToImage(result => {
                    console.log(result.saveToFile("/out/gestures.png") ? "UI_SMOKE_CAPTURED" : "UI_SMOKE_FAILED: capture failed");
                    Qt.quit();
                });
            }
        }
    }
}
