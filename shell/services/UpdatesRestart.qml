import QtQuick
import Quickshell
import Quickshell.Io
import qs.config
import "restartNotice.mjs" as RestartNotice

Scope {
    id: root
    property bool kernelPending: false
    property string bootId: ""
    property var restartSaved: null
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
