import QtQuick
import QtQuick.Window
import QtTest
import Quickshell
import qs.config
import qs.components.ui as Ui
import qs.services
import qs.modules.island

ShellRoot {
    Window {
        id: scene
        visible: true
        width: 520; height: 320
        color: Theme.glassSolid
        property string answered: ""
        OutputCard {
            id: output
            visible: false
            width: 480; height: implicitHeight
            bar: null
            item: ({ key: "output:fixture", title: "Play on headphones?",
                     act: { secondary: ["Not now", () => scene.answered = "keep"], primary: ["Play", () => scene.answered = "play"] } })
        }
        DeviceCard {
            id: drive
            visible: false
            width: 480
            bar: null
            item: ({ key: "drive:/dev/fixture", title: "PHOTOS", state: "Connected", battery: -1, open: () => scene.answered = "open",
                     act: { name: "Eject PHOTOS", icon: "eject", run: () => scene.answered = "eject" } })
        }
        AlarmCard {
            id: alarm
            width: 480; height: 96; y: 8
            bar: null
            item: ({ id: 1, key: "a", kind: "alarm", title: "Wake up", sub: "07:30 · Alarm",
                     act: { secondary: ["Snooze", () => scene.answered = "snooze"], primary: ["Stop", () => scene.answered = "stop"] } })
        }
        NotifPeek {
            id: peek
            width: 480; height: 96; y: 120
            bar: null
            item: ({ id: 9002, app: "Fixture", title: "A message", body: "Hello", time: Date.now(), actions: [], status: "", statusGlyph: "", statusTone: "", severity: "normal" })
        }
        Ui.DeclarativePanel {
            id: projects
            visible: false
            width: 490
            model: ({kuwaiPanelSchema: 1, id: "sweep", title: "Idle projects", state: "ready", rows:
                ["First", "Second"].map((title, index) => ({id:"p"+index, title, actionId:"reviewProject", holdId:"trashProject"}))})
            onIntent: scene.answered = "unexpected hold"
        }
        Loader {
            id: asks
            active: false
            sourceComponent: ActConfirmCard {
                width: 480; height: implicitHeight
                keyboard: true
                prompt: ({ id: "short", principal: "agent:claude", targets: [scene.step(1)] })
                onAnswer: (id, allow) => scene.answered = id + ":" + allow
            }
        }
        function step(n) { return { target: "Private desktop k3p7", summary: "Press", ref: "button " + n, confirmText: "Once within 30 seconds. No automatic undo." }; }
        TestCase { id: t; name: "CardKeys"; when: false }
        function fail(reason) { console.log("UI_SMOKE_FAILED: " + reason); Qt.quit(); }
        Timer {
            interval: 600; running: true
            onTriggered: {
                if (scene.activeFocusItem && scene.activeFocusItem !== scene.contentItem && scene.activeFocusItem.activeFocusOnTab) { scene.fail("a card took the keyboard unasked"); return; }
                alarm.visible = true; peek.visible = false;
                Island.cardKeys = true;
                t.wait(100);
                if (!scene.activeFocusItem || scene.activeFocusItem.Accessible.name !== "Stop") { scene.fail("the alarm's Stop did not take the keyboard (" + (scene.activeFocusItem && scene.activeFocusItem.Accessible.name) + ")"); return; }
                t.keyClick(Qt.Key_Left);
                if (scene.activeFocusItem.Accessible.name !== "Snooze") { scene.fail("← did not reach Snooze"); return; }
                t.keyClick(Qt.Key_Return);
                if (scene.answered !== "snooze" || Island.cardKeys) { scene.fail("↵ on Snooze did not answer and give the keyboard back (" + scene.answered + ")"); return; }
                alarm.visible = false; peek.visible = true;
                Island.cardKeys = true;
                t.wait(100);
                if (!scene.activeFocusItem || scene.activeFocusItem.Accessible.name !== "Read") { scene.fail("the peek's Read (it opens nothing) did not take the keyboard (" + (scene.activeFocusItem && scene.activeFocusItem.Accessible.name) + ")"); return; }
                t.keyClick(Qt.Key_Left);
                if (scene.activeFocusItem.Accessible.name !== "Dismiss") { scene.fail("← did not reach Dismiss"); return; }
                t.keyClick(Qt.Key_Escape);
                if (Island.cardKeys) { scene.fail("Esc did not give the keyboard back"); return; }
                peek.visible = false; output.visible = true;
                Island.cardKeys = true;
                t.wait(100);
                if (!output.shortcut || !scene.activeFocusItem || scene.activeFocusItem.Accessible.name !== "Play on the new audio output")
                    return scene.fail("Play did not receive focus: " + scene.activeFocusItem?.Accessible.name);
                t.keyClick(Qt.Key_Left);
                t.keyClick(Qt.Key_Left);
                t.keyClick(Qt.Key_Return);
                if (scene.answered !== "keep" || Island.cardKeys) return scene.fail("Left did not choose Not now");
                Island.cardKeys = true;
                t.wait(100);
                t.keyClick(Qt.Key_Return);
                if (scene.answered !== "play" || Island.cardKeys) return scene.fail("Enter did not select Play");
                output.visible = false; drive.visible = true;
                Island.cardKeys = true;
                t.wait(100);
                t.keyClick(Qt.Key_Tab);
                if (scene.activeFocusItem?.Accessible.name !== "Eject PHOTOS") return scene.fail("Tab did not reach Eject: " + scene.activeFocusItem?.Accessible.name);
                t.keyClick(Qt.Key_Return);
                if (scene.answered !== "eject" || Island.cardKeys) return scene.fail("Enter on Eject said " + scene.answered);
                Island.cardKeys = true;
                t.wait(100);
                drive.forceActiveFocus(Qt.TabFocusReason);
                t.keyClick(Qt.Key_Return);
                if (scene.answered !== "open" || Island.cardKeys) return scene.fail("Enter on the drive said " + scene.answered);
                drive.visible = false;
                Updates.bootId = "fixture";
                Updates.restartSaved = { boot: "fixture", kernel: true, id: "abc" };
                alarm.item = { id: 2, key: "update-done", kind: "update", title: "System updated", sub: "Ready to restart?",
                    act: { primary: ["Later", () => Updates.deferRestart("abc")], secondary: ["Restart…", () => scene.answered = "restart"] } };
                alarm.visible = true;
                Island.cardKeys = true;
                t.wait(120);
                if (scene.activeFocusItem?.Accessible.name !== "Later") return scene.fail("Update did not default to Later");
                t.keyClick(Qt.Key_Return);
                if (scene.answered === "restart" || !Updates.restartDeferred || !Updates.restartPending)
                    return scene.fail("Later must keep the reminder in Updates and dismiss it from the island");
                Updates.restartSaved = { boot: "fixture", kernel: true, id: "def" };
                if (Updates.restartDeferred) return scene.fail("A new kernel inherited Later");
                Updates.bootId = "after";
                if (Updates.restartPending) return scene.fail("Old receipt survived a reboot");
                alarm.visible = false;
                projects.visible = true;
                projects.forceActiveFocus(Qt.TabFocusReason);
                projects.sel = 0;
                t.wait(120);
                t.keyPress(Qt.Key_Delete);
                if (!projects.activeHold?.keyHolding) return scene.fail("Project hold did not begin");
                const pressed = projects.activeHold;
                t.keyClick(Qt.Key_Down);
                t.keyRelease(Qt.Key_Delete);
                if (pressed.keyHolding || projects.activeHold || scene.answered === "unexpected hold")
                    return scene.fail("The original project hold survived selection change");
                projects.visible = false;
                asks.active = true;
                const confirm = asks.item;
                t.wait(Theme.settleMs + 100);
                confirm.respond(true);
                if (scene.answered !== "short:true") return scene.fail("Allow did not allow a request that is all on screen: " + scene.answered);
                scene.answered = "";
                confirm.prompt = { id: "long", principal: "agent:claude", targets: Array.from({ length: 12 }, (_, i) => scene.step(i + 1)) };
                t.wait(Theme.settleMs + 100);
                if (confirm.seen) return scene.fail("Twelve steps count as seen before anyone scrolled");
                confirm.respond(true);
                if (scene.answered) return scene.fail("Allow answered for steps nobody had seen");
                for (let i = 0; i < 20 && !confirm.seen; i++) confirm.respond(true);
                if (!confirm.seen || scene.answered) return scene.fail("Allow did not walk to the last step first: " + scene.answered);
                confirm.respond(true);
                if (scene.answered) return scene.fail("The press that showed the last step also allowed it");
                t.wait(Theme.settleMs + 100);
                confirm.respond(true);
                if (scene.answered !== "long:true") return scene.fail("Allow did not allow a request that was read: " + scene.answered);
                confirm.prompt = { id: "refuse", principal: "agent:claude", targets: Array.from({ length: 12 }, (_, i) => scene.step(i + 1)) };
                t.wait(100);
                if (confirm.seen) return scene.fail("A new request started as seen");
                confirm.respond(false);
                if (scene.answered !== "refuse:false") return scene.fail("Deny did not answer at once: " + scene.answered);
                console.log("UI_SMOKE_CAPTURED");
                Qt.quit();
            }
        }
    }
}
