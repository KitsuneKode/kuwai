import QtQuick
import Quickshell
import qs.components
import qs.config
import qs.services
import qs.modules.island

ShellRoot {
    Window {
        id: view
        title: "Launcher under test"
        visible: true
        x: 0; y: 0
        width: 1000; height: 700
        color: Theme.glassSolid
        readonly property var staged: ({ cpus: 16, ram: 16e9, units: [
            { key: "job:1:1", kind: "job", section: "server", label: "Staged server", project: "shop", cpu: 0, mem: 120e6, age: 7200, main: "node", pid: 999901, start: 1,
              ports: [{ port: 3000, host: "127.0.0.1", reach: "here" }], children: [{ pid: 999901, start: 1, comm: "node", cpu: 0, mem: 120e6 }] },
            { key: "app-staged.scope", kind: "unit", section: "app", label: "Staged editor", cpu: 0, mem: 90e6, procs: 2, guard: "ask", why: "windows", windows: 1, main: "editor", pid: 999902, start: 1,
              children: [{ pid: 999902, start: 1, comm: "editor", cpu: 0, mem: 90e6 }] },
            { key: "system:cups", kind: "system", section: "system", label: "Staged daemon", cpu: 0, mem: 8e6, guard: "no", why: "root", main: "cupsd", pid: 999903, start: 1, children: [] }
        ] })
        FocusScope {
            id: host
            Component.onCompleted: Announce.attach(host)
            anchors.fill: parent
            focus: true
            Loader {
                id: loader
                focus: true
                active: false
                sourceComponent: LauncherPanel {}
            }
        }
        Connections {
            target: Running
            function onWatchedChanged() { if (Running.watched) Running.show(view.staged); }
        }
        Timer {
            interval: 200
            running: true
            onTriggered: {
                Island.open("launcher", "", "key");
                loader.active = true;
                view.requestActivate();
                host.forceActiveFocus();
            }
        }
    }
}
