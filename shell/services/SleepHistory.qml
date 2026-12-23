pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import qs.config
import "sleepHistory.mjs" as Logic

Singleton {
    id: root
    property string path: Quickshell.env("KUWAI_SLEEP_HISTORY") || "/var/lib/kuwai/sleep-history.tsv"
    property var sleeps: []
    readonly property string last: Logic.lastLine(sleeps)
    property var waiting: null
    property bool ready: false

    function look() {
        if (!ready || !Battery.present) return;
        const n = Logic.news(sleeps, prefs.at, Date.now() / 1000);
        if (!n) return;
        waiting = n;
        tell();
    }
    function tell() {
        if (!waiting || Saver.locked) return;
        const n = waiting;
        waiting = null;
        prefs.at = n.at;
        Moments.showCard({ key: "sleep", kind: "update", id: n.at, ok: false, icon: "battery-low", title: n.title, sub: n.sub,
                           act: { secondary: ["See battery", () => { Island.systemTab = "detail:battery"; Island.open("system", "", "pointer"); }], primary: ["Close", () => {}] } }, 12000);
    }
    Connections { target: Saver; function onLockedChanged() { root.tell(); } }
    FileView {
        path: root.path
        printErrors: false
        watchChanges: true
        onFileChanged: reload()
        onLoaded: { root.sleeps = Logic.parse(text()); root.look(); }
    }
    FileView {
        path: Paths.stateHome + "/kuwai/sleep-told.json"
        printErrors: false
        onAdapterUpdated: writeAdapter()
        onLoadFailed: { root.ready = true; root.look(); }
        onLoaded: { root.ready = true; root.look(); }
        JsonAdapter {
            id: prefs
            property real at: 0
        }
    }
}
