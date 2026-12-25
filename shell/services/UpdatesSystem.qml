import QtQuick
import Quickshell
import Quickshell.Io
import qs.config

Scope {
    id: root

    property var systemDrift: null
    property bool systemSyncing: false
    property bool systemFailed: false
    readonly property var systemDriftedPieces: systemDrift && Array.isArray(systemDrift.drifted) ? systemDrift.drifted : []
    readonly property bool systemHasDrift: systemDriftedPieces.length > 0
    readonly property string systemDriftDetail: {
        if (!systemHasDrift) return "";
        if (systemFailed) return "The last sync didn't finish. Sync again, or run kuwai system sync in a terminal to see why.";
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
        systemFailed = false;
        const ch = systemDrift && systemDrift.target ? systemDrift.target.channel : "";
        const cmd = ch === "stable" ? [Paths.bin + "/kuwai", "system", "sync", "--stable"] : [Paths.bin + "/kuwai", "system", "sync"];
        Apps.run(cmd);
        systemRecheck.restart();
    }
    function takeStatus(text) {
        let seen = null;
        try { seen = JSON.parse(text); } catch (e) {}
        if (!seen) { systemSyncing = false; return; }
        if (!seen.error) systemDrift = seen;
        if (seen.syncing) { systemSyncing = true; systemRecheck.restart(); return; }
        systemFailed = systemHasDrift && (systemSyncing || systemFailed);
        systemSyncing = false;
    }
    Process {
        id: systemChecker
        command: [Paths.bin + "/kuwai-system", "status", "--json"]
        stdout: StdioCollector { onStreamFinished: root.takeStatus(text) }
    }
    Timer { id: systemRecheck; interval: Theme.panelPollMs; onTriggered: root.checkSystem() }
}
