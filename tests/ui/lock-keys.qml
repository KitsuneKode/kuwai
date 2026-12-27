import QtQuick
import QtTest
import Quickshell
import qs.config
import qs.services
import qs.modules.lock

ShellRoot {
    Window {
        id: scene
        width: 1440
        height: 1100
        visible: true
        property int submitted: 0
        TestCase { id: t; name: "LockKeys"; when: false }
        QtObject {
            id: fake
            property string password: ""
            property string error: ""
            property string challenge: ""
            property string note: ""
            property string face: ""
            property string name: "Kit"
            property int failures: 0
            property bool checking: false
            property bool leaving: false
            property bool locked: true
            property bool secure: true
            property bool fingerReady: false
            property var openAfter: null
            function submit() { scene.submitted++; password = ""; }
        }
        QtObject {
            id: player
            property string identity: "Fixture"
            property string trackTitle: "Slow Tide"
            property string trackArtist: "The Paper Lanterns"
            property string trackArtUrl: ""
            property var metadata: ({})
            property int playbackState: 1
            property bool isPlaying: true
            property bool canGoNext: true
            property bool canGoPrevious: false
            property bool canTogglePlaying: true
            property int pressed: 0
            function togglePlaying() { pressed++; }
            function next() { pressed += 10; }
        }
        LockView { id: view; anchors.fill: parent; lock: fake }
        readonly property string at: !activeFocusItem ? "" : activeFocusItem.echoMode !== undefined ? field : activeFocusItem.Accessible.name
        property string issue: ""
        function want(what, got, expected) {
            if (issue === "" && got !== expected) issue = what + ": " + JSON.stringify(got) + " instead of " + JSON.stringify(expected);
        }
        function key(k, expected, mods) {
            t.keyClick(k, mods || Qt.NoModifier);
            t.wait(30);
            if (expected !== undefined) want("key 0x" + k.toString(16), at, expected);
        }
        readonly property string field: "Enter password"
        function counted() {
            want("at rest", at, field);
            key(Qt.Key_Tab);
            key(Qt.Key_Tab, "2 notifications");
            key(Qt.Key_Escape, field);
            key(Qt.Key_Down);
            t.wait(200);
            want("Down shows them and stands on the first", at, "Files: First");
            key(Qt.Key_Escape, field);
            Settings.set("lockFaceLook", ["quiet:notifs=full"]);
            t.wait(300);
        }
        function groups() {
            want("start", at, field);
            key(Qt.Key_Tab, "Pause");
            key(Qt.Key_Left, "Pause");
            key(Qt.Key_Right, "Next track");
            key(Qt.Key_Return);
            want("next pressed", player.pressed, 10);
            key(Qt.Key_Tab, "Files: First");
            key(Qt.Key_Down, "Chat: Second");
            key(Qt.Key_Up, "Files: First");
            key(Qt.Key_Tab, "Power");
            key(Qt.Key_Tab, field);
            want("Tab opens nothing", view.asking, false);
            key(Qt.Key_Backtab, "Power", Qt.ShiftModifier);
            key(Qt.Key_Backtab, "Files: First", Qt.ShiftModifier);
            key(Qt.Key_Backtab, "Next track", Qt.ShiftModifier);
            key(Qt.Key_Escape, field);
            key(Qt.Key_Down, "Files: First");
            key(Qt.Key_End, "Chat: Second");
            key(Qt.Key_Down, field);
            key(Qt.Key_Up, "Chat: Second");
            key(Qt.Key_Delete, "Files: First");
            key(Qt.Key_X, field);
            want("typed from a card", fake.password, "x");
            key(Qt.Key_Down, field);
            fake.password = "";
        }
        function whole() {
            const kept = Notifs.items.slice();
            Notifs.undo = null;
            Notifs.stageItems(Array.from({ length: 12 }, (_, i) => ({ nid: 50 + i, time: Date.now() - 1000 * (i + 1), app: "Files", title: "N" + i, body: "line\n".repeat(40) + "end " + i, groupKey: "w" + i, hasDefault: true })));
            t.wait(300);
            const list = view.notifs;
            want("three at first", list.shownGroups.length <= 3, true);
            list.unfold(0);
            t.wait(500);
            want("then all of them", list.shownGroups.length, 12);
            want("inside the room there is", list.height <= list.room + 1, true);
            want("the first card", at, "Files: N0");
            key(Qt.Key_Right, "Files: N0");
            t.wait(400);
            want("Right opens it", list.reading, "w0");
            want("still inside the room", list.height <= list.room + 1, true);
            key(Qt.Key_Escape, "Files: N0");
            want("Esc closes it first", list.reading, "");
            key(Qt.Key_End, "Files: N11");
            key(Qt.Key_Home, "Files: N0");
            list.clearAll();
            t.wait(400);
            want("Clear all", Notifs.items.length, 0);
            want("the keyboard goes home", at, field);
            want("and says how to take it back", list.undoable, 12);
            Notifs.undoClear();
            t.wait(300);
            want("Undo", Notifs.items.length, 12);
            list.open = false;
            Notifs.items = kept;
            Notifs.undo = null;
            t.wait(300);
            key(Qt.Key_Escape, field);
        }
        function menu() {
            key(Qt.Key_Backtab, "Power", Qt.ShiftModifier);
            t.wait(400);
            key(Qt.Key_Return, "Turn off screens");
            for (const name of ["Sleep", "Restart", "Shut down", "Turn off screens"]) key(Qt.Key_Down, name);
            key(Qt.Key_Up, "Shut down");
            key(Qt.Key_Home, "Turn off screens");
            key(Qt.Key_Escape, "Power");
            key(Qt.Key_Escape, field);
            key(Qt.Key_Backtab, "Power", Qt.ShiftModifier);
            key(Qt.Key_Up, "Shut down");
            key(Qt.Key_Tab, field);
            key(Qt.Key_Backtab, "Power", Qt.ShiftModifier);
            key(Qt.Key_Down, "Turn off screens");
            key(Qt.Key_Backtab, "Cleared 1 · Undo", Qt.ShiftModifier);
            key(Qt.Key_Backtab, "Files: First", Qt.ShiftModifier);
            key(Qt.Key_Escape, field);
        }
        function confirming() {
            key(Qt.Key_Backtab, "Power", Qt.ShiftModifier);
            key(Qt.Key_Up, "Shut down");
            key(Qt.Key_Return);
            t.wait(600);
            want("asked first", at, "Cancel");
            want("nothing started", Goodbye.kind, "");
            key(Qt.Key_Return);
            t.wait(300);
            want("Cancel returns", at, "Shut down");
            key(Qt.Key_Return);
            t.wait(600);
            key(Qt.Key_P);
            t.wait(300);
            want("typing leaves the question", at, field);
            want("typed over the question", fake.password, "p");
            want("still nothing started", Goodbye.kind, "");
            fake.password = "";
            key(Qt.Key_Backtab, "Power", Qt.ShiftModifier);
            key(Qt.Key_Up, "Shut down");
            key(Qt.Key_Return);
            t.wait(600);
            key(Qt.Key_Tab, "Shut down");
            key(Qt.Key_Return);
            t.wait(100);
            want("confirmed", Goodbye.kind + " " + Goodbye.cmd.join(" "), "poweroff systemctl poweroff");
            key(Qt.Key_Z);
            want("no typing under the goodbye", fake.password, "");
            Goodbye.kind = "";
            t.wait(500);
            key(Qt.Key_Escape);
            key(Qt.Key_Escape, field);
        }
        function vanishing() {
            key(Qt.Key_Down, "Files: First");
            Notifs.items = [];
            t.wait(400);
            want("the last card went away", at, field);
            key(Qt.Key_Tab, "Next track");
            Media.active = null;
            t.wait(200);
            want("the player went away", at, field);
            key(Qt.Key_Tab, "Power");
            key(Qt.Key_Return, "Turn off screens");
            fake.leaving = true;
            t.wait(300);
            fake.leaving = false;
            t.wait(100);
            key(Qt.Key_Q, field);
            want("typed after a face unlock was called off", fake.password, "q");
            fake.password = "";
        }
        function dark() {
            Idle.darken();
            t.wait(50);
            key(Qt.Key_W, field);
            want("the waking key", fake.password, "w");
            want("lit again", Idle.darkAsked, false);
            key(Qt.Key_A);
            want("the next key", fake.password, "wa");
            fake.password = "";
            Idle.darken();
            t.wait(50);
            key(Qt.Key_Return);
            want("a waking Enter submits nothing", submitted, 0);
            t.wait(500);
        }
        Component.onCompleted: {
            Saver.locked = true;
            Notifs.shareKnown = true;
            Media.stagePlayer(player);
            Notifs.stageItems([
                { nid: 1, time: Date.now() - 1000, app: "Files", title: "First", body: "one", groupKey: "a", hasDefault: true },
                { nid: 2, time: Date.now() - 9000, app: "Chat", title: "Second", body: "two", groupKey: "b", hasDefault: true }
            ]);
        }
        Timer {
            running: true
            interval: 1500
            onTriggered: {
                scene.requestActivate();
                for (const part of ["counted", "groups", "menu", "whole", "confirming", "vanishing", "dark"]) {
                    if (scene.issue === "") scene[part]();
                    if (scene.issue !== "") { scene.issue = part + ", " + scene.issue; break; }
                }
                console.log(scene.issue ? "UI_SMOKE_FAILED: " + scene.issue : "UI_SMOKE_CAPTURED");
                Qt.quit();
            }
        }
    }
}
