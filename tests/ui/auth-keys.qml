import QtQuick
import QtTest
import Quickshell
import qs.config
import qs.components

ShellRoot {
    Window {
        id: scene
        width: 1366
        height: 768
        visible: true
        TestCase { id: t; name: "AuthKeys"; when: false }
        QtObject {
            id: fake
            property int submitted: 0
            property int cancelled: 0
            property int tucked: 0
        }
        AuthCard {
            id: card
            width: implicitWidth
            height: implicitHeight
            room: scene.height - Theme.s5
            actionId: "org.freedesktop.policykit.exec"
            facts: ({ argv: ["pkexec", "/usr/bin/echo", "sample argument ".repeat(120)], user: "root" })
            who: "Ada"
            onSubmitted: value => { if (value.length === 2) fake.submitted++; busy = true; }
            onCapsPressed: caps = !caps
            onCancelled: { fake.cancelled++; reset(); }
            onTucked: { fake.tucked++; showing = false; }
        }
        property string issue: ""
        function want(ok, failure) { if (!ok) issue += " " + failure; }
        function key(k, next, mods) {
            t.keyClick(k, mods || Qt.NoModifier);
            t.wait(40);
            if (next) want(activeFocusItem && activeFocusItem.Accessible.name === next, "Expected focus on " + next);
        }
        function journey() {
            const full = Qt.createComponent("shell.qml", Component.PreferSynchronous);
            want(full.status === Component.Ready, full.errorString());
            const field = activeFocusItem;
            want(field && field.echoMode === TextInput.NoEcho && card.question === "Password for Ada", "No field focus");
            want(Theme.textScale === Number(Quickshell.env("KUWAI_UI_TEXT_SCALE")), "Scale");
            key(Qt.Key_CapsLock);
            want(card.caps, "Caps Lock");
            key(Qt.Key_CapsLock);
            const h = card.height;
            const y = field.mapToItem(card, 0, 0).y;
            key(Qt.Key_A);
            key(Qt.Key_B);
            want(card.filled && field.echoMode === TextInput.NoEcho, "Mask");
            key(Qt.Key_Tab, "Show password");
            key(Qt.Key_Space);
            want(field.activeFocus, "Focus after reveal");
            want(card.revealed, "Reveal");
            key(Qt.Key_Tab, "Hide password");
            key(Qt.Key_Return);
            want(!card.revealed, "Hide");
            key(Qt.Key_Tab);
            key(Qt.Key_Tab, "Show details");
            key(Qt.Key_Space, "Hide details");
            t.wait(350);
            want(card.details && card.height > h && card.height < height, "Details height");
            want(field.mapToItem(card, 0, 0).y === y && card.filled, "Details moved field");
            key(Qt.Key_Tab, "Cancel");
            key(Qt.Key_Tab, "Continue");
            key(Qt.Key_Tab, "Request details");
            key(Qt.Key_End);
            const detail = activeFocusItem;
            want(detail.parent.parent.contentY > 0, "End scroll");
            key(Qt.Key_Home);
            key(Qt.Key_A, null, Qt.ControlModifier);
            want(detail.selectedText && detail.selectedText.endsWith('"org.freedesktop.policykit.exec"'), "Select all");
            key(Qt.Key_Backtab, "Continue", Qt.ShiftModifier);
            key(Qt.Key_Backtab, "Cancel", Qt.ShiftModifier);
            key(Qt.Key_Backtab, "Hide details", Qt.ShiftModifier);
            key(Qt.Key_Return);
            t.wait(350);
            want(!card.details && card.height === h, "Closed height");
            field.forceActiveFocus();
            key(Qt.Key_Return);
            want(fake.submitted === 1 && !card.filled && h === card.height, "Submission");
            card.busy = false;
            card.wrong = true;
            card.tries = 1;
            want(h === card.height && field.activeFocus, "Wrong password");
            key(Qt.Key_A);
            card.sharing = true;
            key(Qt.Key_Tab, "Show details");
            key(Qt.Key_Escape);
            want(fake.cancelled === 1 && !card.filled, "Escape");
            key(Qt.Key_A);
            key(Qt.Key_Backtab, "Hide in notch", Qt.ShiftModifier);
            key(Qt.Key_Space);
            want(fake.tucked === 1 && !card.filled, "Tuck");
            card.showing = true;
            key(Qt.Key_A);
            card.reset();
            want(!card.filled && !card.revealed && field.activeFocus, "Next request");
        }
        Timer {
            running: true
            interval: 500
            onTriggered: {
                scene.requestActivate();
                t.wait(100);
                try { scene.journey(); } catch (e) { scene.want(false, String(e)); }
                console.log(scene.issue ? "UI_SMOKE_FAILED " + scene.issue : "UI_SMOKE_CAPTURED");
                Qt.quit();
            }
        }
    }
}
