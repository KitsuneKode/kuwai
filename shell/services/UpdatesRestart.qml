import QtQuick
import Quickshell
import Quickshell.Io
import qs.config
import "restartNotice.mjs" as RestartNotice

Scope {
    id: root
    property bool kernelPending: false
    property var result: null
    property string bootId: ""
    property var restartSaved: null
    property var restartedApps: []
    property var pendingApps: []
    readonly property bool restartingApps: stopApps.running
    readonly property var staleAppsNotice: RestartNotice.staleAppsNotice(result && result.restartApps, restartedApps)
    function clearRestarts() { restartedApps = []; pendingApps = []; }
    function restartStaleApps() {
        const notice = staleAppsNotice;
        if (!notice || stopApps.running) return;
        const pids = [];
        for (const a of notice.apps) {
            for (const p of (a.pids || [])) pids.push(String(p));
        }
        pendingApps = notice.apps.slice();
        stopApps.command = [Paths.bin + "/kuwai-update", "stop-stale", ...pids];
        stopApps.running = true;
    }
    Process {
        id: stopApps
        onExited: {
            const done = root.restartedApps.slice();
            for (const a of root.pendingApps) {
                const entry = DesktopEntries.byId(a.appId) || DesktopEntries.heuristicLookup(a.appId);
                if (entry) Apps.launch(entry);
                if (done.indexOf(a.appId) < 0) done.push(a.appId);
            }
            root.restartedApps = done;
            root.pendingApps = [];
        }
    }
    readonly property var restartPending: RestartNotice.pending(restartSaved, bootId)
        || (kernelPending && bootId ? { why: ["the kernel"], kernel: true } : null)
    readonly property bool restartReview: !!restartPending?.review
    readonly property string restartKey: bootId + ":" + (restartSaved?.boot === bootId ? (restartSaved.id || restartSaved.at || "kernel") : "kernel")
    property string deferredKey: ""
    readonly property bool restartDeferred: !!restartPending && !restartReview && deferredKey === restartKey
    FileView {
        id: laterFile
        path: Paths.stateHome + "/kuwai/restart-later"
        printErrors: false
        onLoaded: root.deferredKey = text().trim()
    }
    function deferRestart(id) {
        if (!bootId || restartReview) return;
        deferredKey = id ? bootId + ":" + id : restartKey;
        laterFile.setText(deferredKey + "\n");
    }
    readonly property string restartReasons: RestartNotice.reasons(restartPending)
    readonly property string restartSummary: RestartNotice.summary(restartPending)
    FileView {
        path: "/proc/sys/kernel/random/boot_id"
        printErrors: false
        onLoaded: root.bootId = text().trim()
    }
    FileView {
        path: Paths.stateHome + "/kuwai/restart-pending.json"
        printErrors: false
        watchChanges: true
        onFileChanged: reload()
        onLoaded: { try { root.restartSaved = JSON.parse(text()); } catch (e) { root.restartSaved = null; } }
        onLoadFailed: root.restartSaved = null
    }
}
