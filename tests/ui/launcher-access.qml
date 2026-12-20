import QtQuick
import Quickshell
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
        readonly property var staged: ({
            "! staged": [
                { pid: 999901, mine: true, group: 2, app: "Staged editor", name: "staged", memMB: 120 },
                { pid: 999902, mine: false, name: "Staged daemon", memMB: 8 }
            ],
            "! nothing": []
        })
        FocusScope {
            id: host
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
            target: loader.item
            function onQueryChanged() {
                const panel = loader.item;
                const hits = view.staged[panel.query];
                if (hits === undefined) return;
                panel.procStaged = true;
                panel.procNote = "";
                panel.procHits = hits;
                panel.procLoaded = true;
            }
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
