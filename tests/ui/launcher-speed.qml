import QtQuick
import Quickshell
import qs.config
import qs.services
import qs.modules.island

ShellRoot {
    Window {
        id: view
        visible: true
        width: 720; height: 560
        color: Theme.glassSolid
        property var opens: []
        property var keys: []
        property var counts: []
        property int passes: 0
        property var frames: []
        property int round: 0
        property int at: 0
        property real t0: 0
        property string waiting: ""
        readonly property int rounds: 12
        readonly property var words: ["s", "se", "set", "sett", "", "sc", "scr", "scre", "screenshot", "", "wor", "workspace", "", "f", "fi", "fir", "", "super+shift+p", ""]
        Loader { id: loader; anchors.fill: parent; active: false; sourceComponent: LauncherPanel {} }
        onFrameSwapped: {
            if (!waiting) return;
            const took = Date.now() - t0;
            if (waiting === "open") { if (round > 1) opens.push(took); } else frames.push(took);
            waiting = "";
            next.restart();
        }
        function passed() { passes++; }
        function field(it) {
            for (const c of it.children) {
                if (c instanceof TextInput) return c;
                const d = field(c);
                if (d) return d;
            }
            return null;
        }
        function best(list, every) {
            const least = [];
            list.forEach((v, i) => { const k = i % every; least[k] = least[k] === undefined ? v : Math.min(least[k], v); });
            if (every > 1) console.log("SPEED each " + least.map((v, i) => (view.words[i] || "clear") + " " + v).join(", "));
            return least.reduce((a, b) => a + b, 0) / least.length;
        }
        function report(name, list, every) {
            const s = list.slice().sort((a, b) => a - b);
            console.log("SPEED " + name + " n=" + s.length + " median=" + s[Math.floor(s.length / 2)] + " p90=" + s[Math.floor(s.length * 0.9)]
                + " mean=" + (s.reduce((a, b) => a + b, 0) / s.length).toFixed(2) + " best=" + best(list, every).toFixed(2));
        }
        Timer {
            id: next
            interval: 30
            onTriggered: {
                if (view.round < view.rounds) {
                    if (loader.active) { loader.active = false; next.restart(); return; }
                    view.round++;
                    view.t0 = Date.now();
                    view.waiting = "open";
                    loader.active = true;
                    return;
                }
                if (view.at < view.words.length * 7) {
                    const f = view.field(loader.item);
                    view.t0 = Date.now();
                    loader.item.plainResultsChanged.connect(view.passed);
                    f.text = view.words[view.at % view.words.length];
                    loader.item.plainResultsChanged.disconnect(view.passed);
                    const took = Date.now() - view.t0;
                    if (view.at >= view.words.length) view.keys.push(took);
                    view.counts[view.at % view.words.length] = loader.item.results.length;
                    view.at++;
                    view.waiting = "key";
                    view.requestUpdate();
                    return;
                }
                console.log("SPEED found " + view.words.map((w, i) => (w || "clear") + " " + view.counts[i]).join(", "));
                console.log("SPEED passes " + (view.passes / view.at).toFixed(2));
                view.report("open", view.opens, 1);
                view.report("keystroke", view.keys, view.words.length);
                view.report("frame", view.frames, view.words.length);
                console.log("SPEED rows " + loader.item.results.length + " binds " + KeyBinds.entries.length + " apps " + loader.item.apps.length);
                Qt.quit();
            }
        }
        Component.onCompleted: Island.panel = "launcher"
        Timer { interval: 1200; running: true; onTriggered: { void KeyBinds.loaded; next.start(); } }
    }
}
