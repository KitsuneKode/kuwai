pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import qs.config
import "appSync.mjs" as AppSync

Singleton {
    id: root

    readonly property string bin: Paths.bin + "/kuwai-look"
    property var themes: []
    property var wallpapers: []
    property var state: ({})
    property var apps: []
    property string restartNotice: ""
    property bool appsLoaded: false
    property bool appsPinned: false
    property bool busy: runner.running
    property string error: ""
    property bool loaded: false
    signal changed()

    function refresh() {
        if (!lister.running) lister.running = true;
        if (!statProc.running) statProc.running = true;
    }

    function refreshApps() {
        if (root.appsPinned) return;
        if (!statProc.running) statProc.running = true;
    }

    function setAppFollow(id, on) {
        const key = String(id || "");
        if (!key) return false;
        const next = AppSync.setEnabledLocal(root.apps, key, Boolean(on));
        root.apps = next;
        root.restartNotice = AppSync.restartLine(next);
        if (root.appsPinned) return true;
        if (appProc.running) return false;
        appProc.command = [bin, "app", key, on ? "on" : "off"];
        appProc.running = true;
        return true;
    }

    function runCmd(args) {
        if (runner.running) return false;
        error = "";
        runner.command = [bin].concat(args);
        runner.running = true;
        return true;
    }

    function setWallpaper(path, mode) {
        const args = ["set-wallpaper", String(path)];
        if (mode) args.push("--mode", String(mode));
        return runCmd(args);
    }

    function setTheme(name) {
        return runCmd(["theme", String(name)]);
    }

    function setMode(mode) {
        return runCmd(["mode", String(mode)]);
    }

    function undo() {
        return runCmd(["undo"]);
    }

    Process {
        id: lister
        command: [root.bin, "list"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const d = JSON.parse(text);
                    if (Array.isArray(d.themes)) root.themes = d.themes;
                    if (Array.isArray(d.wallpapers)) root.wallpapers = d.wallpapers;
                    root.loaded = true;
                } catch (e) {}
            }
        }
    }

    Process {
        id: statProc
        command: [root.bin, "status", "--json"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const d = JSON.parse(text);
                    if (d && d.state) root.state = d.state;
                    if (!root.appsPinned && d && Array.isArray(d.apps)) {
                        root.apps = AppSync.visibleApps(d.apps);
                        root.restartNotice = typeof d.restartNotice === "string" ? d.restartNotice : AppSync.restartLine(root.apps);
                        root.appsLoaded = true;
                    }
                } catch (e) {}
            }
        }
    }

    Process {
        id: appProc
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const d = JSON.parse(text);
                    if (!root.appsPinned && d && Array.isArray(d.apps)) {
                        root.apps = AppSync.visibleApps(d.apps);
                        root.restartNotice = typeof d.restartNotice === "string" ? d.restartNotice : AppSync.restartLine(root.apps);
                        root.appsLoaded = true;
                    }
                } catch (e) {}
            }
        }
    }

    Process {
        id: runner
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const d = JSON.parse(text);
                    if (d && d.state) root.state = d.state;
                } catch (e) {}
                Theme.reloadLook();
                root.changed();
                root.refresh();
            }
        }
        stderr: StdioCollector {
            onStreamFinished: {
                const msg = text.trim();
                if (msg) root.error = msg;
            }
        }
    }

    IpcHandler {
        target: "look"
        function reload(): void {
            Theme.reloadLook();
            root.changed();
            root.refresh();
        }
    }
}
