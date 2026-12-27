import QtQuick
import QtTest
import Quickshell
import qs.config
import qs.components.ui as Ui
import qs.modules.lock
import qs.services
import qs.modules.notes

ShellRoot {
    Window {
        id: scene
        visible: true
        width: 820
        height: 700
        property int faults: 0
        property int submits: 0
        TestCase { id: t; name: "FieldKeys"; when: false }
        QtObject {
            id: fake
            property string password: ""
            property string error: ""
            property string challenge: ""
            property string note: ""
            property int failures: 0
            property bool checking: false
            property bool fingerReady: false
            property bool capsLock: false
            function submit() { scene.submits++; password = ""; }
        }
        Column {
            anchors.centerIn: parent
            spacing: Theme.s4
            Ui.Field { id: plain; placeholder: "Name"; width: 640 }
            Ui.SearchField { id: search; width: 640 }
            NoteField { id: tag; placeholder: "Tags"; width: 640 }
            Ui.Field { id: secret; allowReveal: !Notifs.sharing && !Saver.sessionAway; placeholder: "Password"; secret: true; width: 640 }
            PasswordPill { id: pill; lock: fake }
            TextInput { id: clipboard; width: 640; selectByMouse: true }
        }
        function check(what, ok) {
            if (!ok) {
                faults++;
                console.log("FIELD_FAILURE", what);
            }
        }
        function key(k, mods) { t.keyClick(k, mods || Qt.NoModifier); }
        function seed(input, value, position) {
            input.forceActiveFocus();
            input.text = value;
            input.cursorPosition = position === undefined ? input.length : position;
        }
        function copy(value) {
            seed(clipboard, value);
            key(Qt.Key_A, Qt.ControlModifier);
            key(Qt.Key_C, Qt.ControlModifier);
        }
        function exercise(f, name, hidden) {
            const c = Qt.ControlModifier, s = Qt.ShiftModifier;
            const value = "one two abc";
            function test(label, ok) { scene.check(name + " " + label, ok); }
            test("focus and name", f.activeFocus && (hidden ? f.Accessible.description.includes(f.prompt) && !!f.prompt : !!f.Accessible.name));
            test("protected", !!f.Accessible.passwordEdit === hidden);
            for (const k of [Qt.Key_Backspace, Qt.Key_W, Qt.Key_U, Qt.Key_Delete]) {
                seed(f, value, 7);
                key(k, c);
                const want = k === Qt.Key_Delete ? "one two" : hidden || k === Qt.Key_U ? " abc" : "one  abc";
                test("erase " + k, f.text === want);
            }
            seed(f, value, 0);
            key(Qt.Key_Backspace, c);
            test("start boundary", f.text === value);
            seed(f, value);
            key(Qt.Key_Delete, c);
            test("end boundary", f.text === value);
            key(Qt.Key_A, c);
            test("select all", f.selectionStart === 0 && f.selectionEnd === value.length);
            key(Qt.Key_End);
            key(Qt.Key_Home, s);
            test("shift home", f.selectionStart === 0 && f.selectionEnd === value.length);
            key(Qt.Key_Home);
            key(Qt.Key_End, s);
            test("shift end", f.selectionStart === 0 && f.selectionEnd === value.length);
            for (const shift of [0, s]) {
                seed(f, value);
                key(Qt.Key_Left, c | shift);
                test("word left " + shift, f.cursorPosition === (hidden ? 0 : 8) && (!shift || f.selectionEnd === 11));
                seed(f, value, 0);
                key(Qt.Key_Right, c | shift);
                test("word right " + shift, f.cursorPosition === (hidden ? 11 : 4) && (!shift || f.selectionStart === 0));
            }
            copy("fixture");
            seed(f, value);
            f.selectAll();
            key(Qt.Key_C, c);
            key(Qt.Key_X, c);
            test("cut", f.text === (hidden ? value : ""));
            seed(clipboard, "");
            key(Qt.Key_V, c);
            test("copy", clipboard.text === (hidden ? "fixture" : value));
            for (const insert of [false, true]) {
                copy("א🙂  ");
                seed(f, "abc");
                f.selectAll();
                key(insert ? Qt.Key_Insert : Qt.Key_V, insert ? s : c);
                test(insert ? "insert" : "paste", f.text === "א🙂  ");
            }
            copy("ab\ncd  ");
            seed(f, "");
            key(Qt.Key_V, c);
            test("multiline paste", f.text === "abcd  ");
            seed(f, "");
            key(Qt.Key_Q);
            key(Qt.Key_Backspace, c);
            key(Qt.Key_Z, c);
            test("undo", f.text === (hidden ? "" : "q"));
            key(Qt.Key_Z, c | s);
            test("redo", f.text === "");
            seed(clipboard, "middle");
            t.mousePress(clipboard, 0, clipboard.height / 2, Qt.LeftButton);
            t.mouseMove(clipboard, clipboard.width / 2, clipboard.height / 2, 30, Qt.LeftButton);
            t.mouseRelease(clipboard, clipboard.width / 2, clipboard.height / 2, Qt.LeftButton);
            seed(f, "");
            t.mouseClick(f, f.width / 2, f.height / 2, Qt.MiddleButton);
            test("middle", f.text === "middle");
            if (hidden) {
                seed(f, value);
                key(Qt.Key_A, c);
                key(Qt.Key_Insert, c);
                key(Qt.Key_Delete, s);
                test("protected alternate shortcuts", f.text === value);
                seed(clipboard, "");
                t.mouseClick(clipboard, 0, clipboard.height / 2, Qt.MiddleButton);
                test("primary protected", clipboard.text !== value);
            }
            seed(f, "x".repeat(500));
            key(Qt.Key_Backspace, c);
            test("long", f.text === "");
            seed(f, value);
            t.wait(25);
            const y = f.height / 2, a = hidden ? f.width / 3 : f.positionToRectangle(1).x, b = hidden ? f.width * 2 / 3 : f.positionToRectangle(6).x;
            t.mouseDoubleClickSequence(f, a, y, Qt.LeftButton);
            test("double", f.selectionEnd - f.selectionStart === (hidden ? value.length : 3));
            t.mouseClick(f, a, y, Qt.LeftButton);
            test("triple", f.selectionEnd - f.selectionStart === value.length);
            t.wait(450);
            t.mousePress(f, a, y, Qt.LeftButton);
            t.mouseMove(f, b, y, 30, Qt.LeftButton);
            t.mouseRelease(f, b, y, Qt.LeftButton);
            test("drag", f.selectionEnd > f.selectionStart);
            seed(f, "");
        }
        Timer {
            running: true
            interval: 600
            onTriggered: {
                scene.requestActivate();
                t.wait(80);
                plain.take();
                scene.exercise(scene.activeFocusItem, "plain", false);
                search.take(false);
                scene.exercise(scene.activeFocusItem, "search", false);
                tag.take();
                scene.exercise(scene.activeFocusItem, "tag", false);
                Notifs.shareKnown = true;
                Notifs.dndMute = false;
                secret.take();
                scene.exercise(scene.activeFocusItem, "secret", true);
                const input = scene.activeFocusItem;
                scene.seed(input, "fixture", 4);
                input.select(2, 4);
                t.mouseClick(secret, secret.width - Theme.sp(18), secret.height / 2, Qt.LeftButton);
                scene.check("reveal", secret.revealed && input.echoMode === TextInput.NoEcho && input.activeFocus);
                scene.check("reveal selection", input.cursorPosition === 4 && input.selectionStart === 2 && input.selectionEnd === 4);
                Notifs.dndMute = true;
                scene.check("share hides", !secret.revealed);
                Notifs.dndMute = false;
                secret.clear();
                pill.focusField();
                scene.exercise(pill.inputField, "lock", true);
                scene.key(Qt.Key_Q);
                scene.key(Qt.Key_Escape);
                scene.check("lock escape", !fake.password && pill.fieldFocused);
                scene.key(Qt.Key_Q);
                scene.key(Qt.Key_Return);
                scene.check("submitted", scene.submits === 1);
                plain.take();
                fake.error = "Wrong password";
                fake.failures++;
                scene.check("failed focus", pill.fieldFocused && pill.line === fake.error && !fake.password);
                scene.key(Qt.Key_Z, Qt.ControlModifier);
                scene.check("failed undo", !fake.password);
                fake.error = "";
                fake.capsLock = true;
                scene.check("caps", pill.line.indexOf("Caps Lock") >= 0);
                search.take(false);
                scene.key(Qt.Key_Q);
                scene.key(Qt.Key_Escape);
                scene.check("search escape", !search.text && search.typing);
                console.log(scene.faults ? "UI_SMOKE_FAILED: field checks " + scene.faults : "UI_SMOKE_CAPTURED");
                Qt.quit();
            }
        }
    }
}
