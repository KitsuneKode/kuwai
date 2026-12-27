import QtQuick
import QtTest
import Quickshell
import qs.config
import qs.components
import qs.modules.clipboard
import qs.services

ShellRoot {
    ClipboardPanel { id: shelf }
    Window {
        id: scene
        visible: true
        width: 1024
        height: 700
        property int faults: 0
        TestCase { id: t; name: "FieldPanels"; when: false }
        Pull { id: drag }
        NotifItem { id: toast; app: "Sample"; title: "Example"; body: "Fixture" }
        Loader { id: panel; anchors.fill: parent }
        function check(ok, name, operation) {
            if (!ok) {
                faults++;
                console.log("FIELD_FAILURE", name, operation);
            }
        }
        function fields(node, found) {
            if (!node || !node.visible || !node.enabled) return;
            if (node.cursorPosition !== undefined && node.readOnly === false && typeof node.select === "function")
                found.push(node);
            for (const child of node.children) fields(child, found);
        }
        function exercise(f, name) {
            const secret = !!f.echoMode;
            const ctrl = Qt.ControlModifier;
            f.forceActiveFocus();
            check(f.activeFocus, name, "focus");
            check(f.Accessible.role === Accessible.EditableText && !!(f.Accessible.name || f.Accessible.description), name, "label");
            for (const k of [Qt.Key_Backspace, Qt.Key_Delete, Qt.Key_U, Qt.Key_W]) {
                f.text = "one two abc";
                f.cursorPosition = 7;
                t.keyClick(k, ctrl);
                const want = k === Qt.Key_Delete ? "one two" : secret || k === Qt.Key_U ? " abc" : "one  abc";
                check(f.text === want, name, "erase " + k);
            }
            f.text = "one two";
            t.keyClick(Qt.Key_End);
            t.keyClick(Qt.Key_Left, ctrl);
            check(f.cursorPosition === (secret ? 0 : 4), name, "word left");
            t.keyClick(Qt.Key_Right, ctrl | Qt.ShiftModifier);
            check(f.selectionEnd === 7 && f.selectionStart === (secret ? 0 : 4), name, "word selection");
            t.keyClick(Qt.Key_A, ctrl);
            check(f.selectionStart === 0 && f.selectionEnd === 7, name, "select all");
            t.keyClick(Qt.Key_Q);
            check(f.text === "q", name, "replace");
            t.keyClick(Qt.Key_Home);
            t.keyClick(Qt.Key_End, Qt.ShiftModifier);
            check(f.selectionEnd - f.selectionStart === 1, name, "extend");
            f.text = "";
            t.keyClick(Qt.Key_D);
            t.keyClick(Qt.Key_Backspace, ctrl);
            t.keyClick(Qt.Key_Z, ctrl);
            check(f.text === (secret ? "" : "d"), name, "undo");
            t.keyClick(Qt.Key_Z, ctrl | Qt.ShiftModifier);
            check(!f.text, name, "redo");
            f.text = "";
        }
        function run(path, props, count) {
            panel.setSource("modules/" + path + ".qml", props || {});
            t.wait(130);
            if (path === "island/ThemePanel") panel.item.openFilter("");
            const found = [];
            if (path === "clipboard/ClipboardShelf") found.push(shelf.naming ? shelf.nameField : shelf.searchField);
            else if (path === "island/SettingsPanel") found.push(panel.item.search);
            else fields(panel.item, found);
            if (props?.renaming) {
                const rename = found.find(f => f.Accessible.name === "Chat name");
                found.length = 0;
                if (rename) found.push(rename);
            }
            check(found.length >= (count || 1), path, "missing editor");
            for (const [i, f] of found.entries()) {
                try { exercise(f, path + " " + i); }
                catch (_) { check(false, path, "editor unavailable"); }
            }
            console.log("FIELD_PANEL", path, found.length);
            panel.source = "";
            t.wait(30);
        }
        function assistant() {
            const component = Qt.createComponent("modules/assistant/AssistantOverlay.qml");
            const overlay = component.createObject(scene);
            Settings.set("assistantOptIn", true);
            Assistant.open = true;
            t.wait(600);
            overlay.appLauncherOpen = true;
            t.wait(300);
            const found = [];
            for (const w of RehearsalWindows.store.list) {
                if (w?.visible && w.contentItem) fields(w.contentItem, found);
            }
            const app = found.find(f => f.Accessible.name === "Search apps to launch");
            check(!!app, "AssistantOverlay", "missing editor");
            if (app) {
                const row = app.parent;
                app.parent = scene.contentItem;
                scene.requestActivate();
                t.wait(90);
                exercise(app, "AssistantOverlay");
                app.parent = row;
                console.log("FIELD_PANEL assistant/AssistantOverlay", 1);
            }
            Assistant.open = false;
            overlay.destroy();
        }
        Timer {
            running: true
            interval: 600
            onTriggered: {
                scene.requestActivate();
                Notifs.shareKnown = true;
                Account.pwOpen = true;
                scene.run("island/AccountPassword", {}, 3);
                scene.run("notifications/WifiSignIn", {network: "Test", adapter: "fixture", stage: {mode: "personal"}});
                scene.run("notifications/WifiSignIn", {network: "", adapter: "fixture", stage: {mode: "enterprise"}}, 3);
                scene.run("notifications/WifiList", {
                    center: {query: "", matchesText: () => true, highlight: s => s}, open: true,
                    stage: {asking: "Test", networks: [{name: "Test", signalStrength: 0.6, connected: false, known: false, security: 3, state: 4, stateChanging: false}]}
                });
                scene.run("island/LauncherPanel");
                scene.run("island/launcher/LauncherAssign", {row: {kind: "app", name: "Sample", id: "sample"}, mode: "alias"});
                scene.run("island/KeysPanel");
                scene.run("island/CommandsPanel");
                scene.run("island/ShortcutsPage");
                scene.run("island/SettingsPanel");
                scene.run("island/PackagesView", {pinned: true});
                scene.run("island/KuraPanel");
                scene.run("island/ThemePanel", {mode: "themes"});
                scene.run("island/MediaPanel", {shazamOpen: true});
                Notifs.reading = {app: "Sample", title: "Example", leaving: false, severity: "normal", count: 1, nid: 1, body: "Fixture", time: Date.now(), actions: [], notification: {hasInlineReply: true, actions: []}};
                scene.run("island/ReadPanel");
                scene.run("notifications/CenterRow", {item: Notifs.reading, replying: true});
                scene.run("notifications/NotifCard", {
                    modelData: toast, replying: true, canReply: true,
                    stack: {engaged: toast, typing: 0, pinnedOpen: false, interacting: false},
                    lane: {live: [toast], expanded: false, open: true, name: "test"}
                });
                scene.run("clipboard/ClipboardShelf", {panel: shelf, pull: drag});
                shelf.mode = "naming";
                scene.run("clipboard/ClipboardShelf", {panel: shelf, pull: drag});
                shelf.mode = "edit";
                scene.run("clipboard/QuickLook", {panel: shelf});
                shelf.mode = "browse";
                scene.run("assistant/ai/ChatSidebar");
                OllamaService.sessions = [{id: "fixture", count: 1, title: "Sample", updatedAt: Date.now()}];
                scene.run("assistant/ai/ChatSidebar", {renaming: "fixture"});
                scene.run("assistant/ai/ChatMessage", {msg: {role: "user", text: "Sample"}, editing: true});
                scene.run("assistant/ai/PromptInput");
                try { scene.assistant(); }
                catch (_) { scene.check(false, "AssistantOverlay", "unavailable"); }
                console.log(scene.faults ? "UI_SMOKE_FAILED: field panels " + scene.faults : "UI_SMOKE_CAPTURED");
                Qt.quit();
            }
        }
    }
}
