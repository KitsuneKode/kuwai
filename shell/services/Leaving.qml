pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Hyprland
import qs.config
import "leaving.mjs" as Leave

Singleton {
    id: root
    property string phase: ""
    property string kind: ""
    property var cmd: []
    property bool held: false
    readonly property var windows: phase === "" ? [] : read()
    onWindowsChanged: if (phase !== "") Qt.callLater(look)

    function read() {
        return Leave.open(Hyprland.toplevels.values.map(t => {
            const cls = t && t.lastIpcObject ? t.lastIpcObject["class"] || "" : "";
            const app = cls ? DesktopEntries.heuristicLookup(cls) : null;
            return { address: String(t.address || "").replace(/^0x/i, ""), cls, name: app ? app.name : cls };
        }));
    }
    function start(what, command) {
        if (Goodbye.kind) return;
        if (phase !== "") { kind = what; cmd = command; look(); return; }
        if (!Leave.ends(what) || !Settings.closeAppsFirst || Saver.locked || Quickshell.env("KUWAI_DRYRUN") === "1" || !read().length) {
            Goodbye.run(what, command);
            return;
        }
        kind = what;
        cmd = command;
        phase = "closing";
        held = true;
        Hyprland.dispatch("kuwai.session_leave()");
        grace.restart();
    }
    function look() {
        if (phase === "") return;
        if (!windows.length) { go(); return; }
        if (phase === "waiting") Moments.showCard(Leave.card(kind, windows, go, cancel), Leave.GIVE_UP_MS);
    }
    function rest() {
        phase = "";
        grace.stop();
        giveUp.stop();
        Moments.dropCardByKey("leaving");
    }
    function go() {
        rest();
        Goodbye.run(kind, cmd);
    }
    function cancel() {
        rest();
        stay();
    }
    function stay() {
        held = false;
        Hyprland.dispatch("kuwai.session_stay()");
    }
    Timer {
        id: grace
        interval: Leave.GRACE_MS
        onTriggered: {
            Hyprland.refreshToplevels();
            root.phase = "waiting";
            if (root.windows.length) Switcher.focus(root.windows[0].address);
            giveUp.restart();
            root.look();
        }
    }
    Timer { id: giveUp; interval: Leave.GIVE_UP_MS; onTriggered: root.cancel() }
    Connections {
        target: Goodbye
        function onKindChanged() { if (Goodbye.kind === "" && root.held) root.stay(); }
    }
}
