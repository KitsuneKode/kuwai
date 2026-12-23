pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import "omarchy.mjs" as Contract

Singleton {
    id: root

    readonly property bool active: Platform.omarchy
    readonly property string label: "Omarchy"
    readonly property string indicators: Contract.indicators(Quickshell.env("HOME"))

    property bool stayAwake: false
    FileView {
        id: awake
        path: root.active ? root.indicators + "/stay-awake" : ""
        blockLoading: true
        printErrors: false
        watchChanges: true
        onLoaded: root.stayAwake = true
        onLoadFailed: root.stayAwake = false
        onFileChanged: reload()
    }
    FileView {
        path: root.active ? root.indicators : ""
        printErrors: false
        watchChanges: true
        onFileChanged: awake.reload()
    }

    FileView { id: pamOwn; path: "/etc/pam.d/kuwai-lock"; blockLoading: true; printErrors: false; watchChanges: true; onFileChanged: reload() }
    FileView { id: pamPassword; path: root.active ? "/etc/pam.d/omarchy-lock-password" : ""; blockLoading: true; printErrors: false }
    FileView { id: pamFinger; path: root.active ? "/etc/pam.d/omarchy-lock-fingerprint" : ""; blockLoading: true; printErrors: false }
    FileView {
        path: root.active ? "/etc/pam.d" : ""
        printErrors: false
        watchChanges: true
        onFileChanged: root.refreshPam()
    }
    readonly property var lockPam: Contract.lockPam(pamPassword.loaded, pamFinger.loaded, pamOwn.loaded)
    function refreshPam() {
        pamOwn.reload();
        if (!active) return;
        pamPassword.reload();
        pamFinger.reload();
    }

    function adaptNotif(hints, out) {
        const x = Contract.notifExtras(hints);
        if (x.glyph && !out.statusGlyph) out.statusGlyph = x.glyph;
        out.extraActions = x.actions.map(a => ({ id: a.id, text: a.text }));
        out.clickArgv = x.click;
        return out;
    }
    function clickArgv(hints) { return active ? Contract.notifExtras(hints).click : null; }
    function actionArgv(hints, id) { return active ? Contract.actionArgv(hints, id) : null; }
}
