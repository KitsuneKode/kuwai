import QtQuick
import QtTest
import Quickshell
import qs.services
import qs.config
import qs.modules.island

ShellRoot {
    Window {
        id: scene
        visible: true
        width: 900
        height: 720
        TestCase { id: t; name: "LauncherTodos"; when: false }
        Loader {
            id: view
            focus: true
            active: false
            sourceComponent: LauncherPanel {}
        }
        function waitFor(fn) {
            for (let i = 0; i < 60; i++) {
                if (fn()) return true;
                t.wait(40);
            }
            return false;
        }
        function exercise() {
            Island.open("launcher", "", "key");
            view.active = true;
            scene.requestActivate();
            const panel = view.item;
            const current = () => panel.results[panel.current];
            t.wait(350);
            panel.focusField();
            t.keyClick(Qt.Key_Period, Qt.ControlModifier);
            if (!waitFor(() => scene.activeFocusItem?.Accessible.name === "New to-do…")) return "quick actions not available";
            t.keyClick(Qt.Key_Return);
            if (!waitFor(() => panel.query === "todo add ")) return "new task did not return to input";
            panel.enterMode("todo Review the launch");
            if (!waitFor(() => current()?.kind === "todoAdd")) return "could not add";
            t.keyClick(Qt.Key_Return);
            if (!waitFor(() => current()?.kind === "todoDone")) return "task was not saved";
            t.keyClick(Qt.Key_Period, Qt.ControlModifier);
            if (!waitFor(() => scene.activeFocusItem?.Accessible.name === "Complete")) return "Actions was not focused";
            t.keyClick(Qt.Key_Escape);
            t.wait(120);
            if (!panel.todoMode) return "menu dismissed the launcher";
            panel.enterMode("todo Review the launch");
            if (current()?.kind !== "todoSwitch") return "duplicate entry could change a task";
            panel.enterMode("todo");
            t.keyClick(Qt.Key_Return);
            if (!waitFor(() => current()?.kind === "todoSwitch")) return "no completed list";
            t.keyClick(Qt.Key_Return);
            if (!waitFor(() => current()?.kind === "todoReopen")) return "completion not recorded";
            t.keyClick(Qt.Key_Return);
            if (!waitFor(() => current()?.kind === "todoSwitch")) return "task not reopened";
            panel.enterMode("todo");
            let appended = false;
            Notes.request("append", Notes.file, "External edit\n", ok => appended = ok);
            if (!waitFor(() => appended)) return "could not stage conflict";
            t.keyClick(Qt.Key_Return);
            if (!waitFor(() => current()?.kind === "todoRetry")) return "did not report a changed file";
            t.keyClick(Qt.Key_Return);
            if (!waitFor(() => current()?.kind === "todoDone")) return "retry did not reload tasks";
            let content = "";
            Notes.readNote(Notes.file, text => content = text);
            if (!waitFor(() => content === "- [ ] Review the launch\nExternal edit\n")) return "inbox edits lost";
            panel.enterMode("");
            const apps = panel.apps.slice(0,3);
            if (apps.length !== 3) return "missing app fixtures";
            const ids = apps.map(a => a.id);
            Settings.set("launcherPins",ids);
            if (!waitFor(() => !Settings.pending && Settings.launcherPins.length === 3)) return "pins did not save";
            panel.reopened();
            t.wait(200);
            if (!panel.onDock || !panel.dockRow || panel.dockRow.items[0].entry.id !== ids[0]) return "pinned order changed";
            t.keyClick(Qt.Key_Right);
            t.keyClick(Qt.Key_Period, Qt.ControlModifier);
            t.wait(180);
            const onUnpin = () => scene.activeFocusItem?.Accessible.name === "Unpin from launcher";
            for (let i = 0; i < 8 && !onUnpin(); i++) { t.keyClick(Qt.Key_Down); t.wait(60); }
            if (!onUnpin()) return "dock action unavailable";
            t.keyClick(Qt.Key_Return);
            if (!waitFor(() => !Settings.pending && Settings.launcherPins.length === 2)) return "unpin failed";
            if (Settings.launcherPins.includes(ids[1]) || panel.dockRow.items[1].entry.id !== ids[1]) return "wrong tile unpinned or moved";
            panel.enterMode("worktree ");
            if (!waitFor(() => current()?.kind === "worktree" && current().name === "Sample · main")) return "worktree discovery failed";
            panel.enterMode("worktree missing");
            if (!waitFor(() => panel.results[0]?.sub === "No matching worktrees")) return "worktree filter failed";
            panel.enterMode("worktree main");
            if (!waitFor(() => current()?.path === "/repo")) return "worktree filter lost the checkout";
            t.keyPress(Qt.Key_Return, Qt.ControlModifier);
            if (!waitFor(() => panel.results[0]?.kind === "header" && panel.results.some(r => r.agent === "codex"))) return "project review failed";
            t.wait(650);
            t.keyRelease(Qt.Key_Return, Qt.ControlModifier);
            if (current() || !panel.showing) return "held shortcut approved a project";
            t.keyClick(Qt.Key_Down);
            if (current()?.kind !== "projectStart" || current().agent) return "agent selected by default";
            t.keyClick(Qt.Key_Down);
            if (current()?.agent !== "codex") return "agent selection failed";
            t.keyClick(Qt.Key_Escape);
            if (!waitFor(() => current()?.path === "/repo")) return "review lost the original row";
            panel.openProject(current(), true);
            if (!waitFor(() => current()?.kind === "projectStart" && !current().agent)) return "deliberate review lost Open";
            t.keyClick(Qt.Key_Return, Qt.ControlModifier);
            if (!panel.showing || current()?.kind !== "projectStart") return "shortcut confirmed review";
            t.keyClick(Qt.Key_Escape);
            if (!waitFor(() => current()?.path === "/repo")) return "review lost the checkout";
            t.keyClick(Qt.Key_Return, Qt.ControlModifier);
            panel.enterMode("worktree missing");
            if (!waitFor(() => panel.results[0]?.sub === "No matching worktrees")) return "stale project review";
            Island.close();
            if (!waitFor(() => !panel.results.length)) return "closed launcher retained worktree results";
            return "";
        }
        Timer {
            interval: 500
            running: true
            onTriggered: {
                const reason = scene.exercise();
                console.log(reason ? "UI_SMOKE_FAILED: " + reason : "UI_SMOKE_CAPTURED");
                Qt.quit();
            }
        }
    }
}
