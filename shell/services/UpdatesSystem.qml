import QtQuick
import Quickshell
import Quickshell.Io
import qs.config

Scope {
    id: root

    property var systemDrift: null
    property bool systemSyncing: false
    readonly property var systemDriftedPieces: systemDrift && Array.isArray(systemDrift.drifted) ? systemDrift.drifted : []
    readonly property bool systemHasDrift: systemDriftedPieces.length > 0
    readonly property string systemDriftDetail: {
        if (!systemHasDrift) return "";
        const names = { greeter: "login screen", auth: "password prompt", units: "wake units", updater: "update helper" };
        const list = systemDriftedPieces.map(k => names[k] || k);
        const joined = list.length === 1 ? list[0] : list.slice(0, -1).join(", ") + " and " + list[list.length - 1];
        return "Your " + joined + (list.length === 1 ? " is" : " are") + " behind the desktop version. Asks for your password once.";
    }
    function checkSystem() {
        if (!systemChecker.running) systemChecker.running = true;
    }
    function syncSystem() {
        if (!systemHasDrift || systemSyncing) return;
        systemSyncing = true;
        const ch = systemDrift && systemDrift.target ? systemDrift.target.channel : "";
        const cmd = ch === "stable" ? [Paths.bin + "/kuwai", "system", "sync", "--stable"] : [Paths.bin + "/kuwai", "system", "sync"];
        Apps.run(cmd);
        systemRecheck.restart();
    }
    Process {
        id: systemChecker
        command: [Paths.bin + "/kuwai-system", "status", "--json"]
        stdout: StdioCollector {
            onStreamFinished: {
                try { root.systemDrift = JSON.parse(text); } catch (e) {}
                root.systemSyncing = false;
            }
        }
        onExited: code => { if (code !== 0) root.systemSyncing = false; }
    }
    Timer { id: systemRecheck; interval: Theme.panelPollMs; onTriggered: root.checkSystem() }
}
