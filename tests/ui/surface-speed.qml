import QtQuick
import QtQuick.Window
import Quickshell
import Quickshell.Io
import qs.config
import qs.services
import qs.modules.island

ShellRoot {
    Window {
        id: view
        visible: true
        width: 1120; height: 640
        color: Theme.glassSolid
        readonly property var cases: CASES_HERE
        readonly property int rounds: ROUNDS_HERE
        property int at: -1
        property int round: 0
        property var spec: null
        property bool counting: false
        property bool watching: false
        property real t0: 0
        property real lastBeat: 0
        property real block: 0
        property real quietAt: 0
        property real sync: 0
        property real first: -1
        property var texts: []
        property var got: []
        property int idleItems: 0
        property var memBefore: null
        property var memNext: null
        property var hosted: null

        function service(name) {
            switch (name) {
            case "SERVICES_HERE": return null;
            }
            return null;
        }
        Loader { id: loader; anchors.fill: parent; focus: true }

        function count(it) {
            let n = 1;
            const kids = it.children, more = it.resources;
            for (let i = 0; i < kids.length; i++) n += count(kids[i]);
            if (more) n += more.length;
            return n;
        }
        function textsShown(it, bottom) {
            if (!it.visible || it.opacity < 0.02) return 0;
            let n = it instanceof Text && it.text !== "" && it.mapToItem(null, 0, 0).y < bottom ? 1 : 0;
            const kids = it.children;
            for (let i = 0; i < kids.length; i++) n += textsShown(kids[i], bottom);
            return n;
        }
        function mem(then) { memNext = then; gc(); memProc.running = true; }
        Process {
            id: memProc
            command: ["sh", "-c", "sleep 1.3; awk '/^[0-9a-f]+-/{js = /JSGCHeap/} /^Pss:/{all += $2; if (js) heap += $2} END{print all, heap}' /proc/$PPID/smaps"]
            stdout: StdioCollector {
                onStreamFinished: {
                    const kb = text.trim().split(" ").map(Number);
                    const then = view.memNext;
                    view.memNext = null;
                    then({ pss: kb[0] / 1024, js: kb[1] / 1024 });
                }
            }
        }
        FrameAnimation {
            running: view.watching
            onTriggered: {
                const now = Date.now();
                if (view.lastBeat > 0) view.block = Math.max(view.block, now - view.lastBeat);
                view.lastBeat = now;
            }
        }
        onFrameSwapped: {
            if (!watching) return;
            const took = Date.now() - t0;
            if (first < 0) first = took;
            if (counting && took < 1500) texts.push([took, textsShown(contentItem, height)]);
        }
        function apply(list) {
            for (const one of list) {
                if (one[0] === "@setting") { Settings.set(one[1], one[2]); continue; }
                const svc = service(one[0]);
                if (one[1] === "call") svc[one[2]].apply(svc, one[3] || []);
                else svc[one[1]] = one[2];
            }
        }
        function props() {
            const out = {};
            for (const k in (spec.props || {})) { const v = spec.props[k]; out[k] = typeof v === "string" && v.indexOf("@date:") === 0 ? new Date(v.slice(6)) : v; }
            return out;
        }
        function go() {
            watching = false;
            block = 0; first = -1; texts = []; lastBeat = 0;
            watching = true;
            warm.restart();
        }
        function act() {
            t0 = Date.now();
            lastBeat = t0;
            if (spec.page) loader.item.goTo(spec.page);
            else loader.setSource(Qt.resolvedUrl("modules/island/" + spec.panel + ".qml"), props());
            sync = Date.now() - t0;
            settle.restart();
        }
        Timer { id: warm; interval: 120; onTriggered: { view.block = 0; view.act(); } }
        Timer {
            id: settle
            interval: 1700
            onTriggered: {
                view.watching = false;
                if (!loader.item) { console.log("SPEED_FAIL " + view.spec.id); Qt.quit(); return; }
                if (view.counting) {
                    const end = view.texts.length ? view.texts[view.texts.length - 1][1] : 0;
                    const full = view.texts.find(x => x[1] >= end * 0.95);
                    view.got[view.got.length - 1].full = full ? full[0] : -1;
                    view.got[view.got.length - 1].texts = end;
                    const seen = view.texts.map(x => x[1]);
                    view.got[view.got.length - 1].least = Math.min.apply(null, seen);
                } else {
                    view.got.push({ sync: view.sync, first: view.first, block: view.block, items: view.count(loader.item) });
                }
                view.leave();
            }
        }
        function leave() {
            const last = counting && round >= rounds;
            if (last) {
                mem(open => {
                    if (spec.page) loader.item.goTo("clock"); else loader.source = "";
                    settleClosed.then = () => mem(shut => {
                        console.log("SPEED_CASE " + JSON.stringify({ id: spec.id, runs: got, idle: idleItems, before: memBefore, open: open, shut: shut, left: loader.item ? count(loader.item) : 0 }));
                        nextCase();
                    });
                    settleClosed.restart();
                });
                return;
            }
            if (spec.page) loader.item.goTo("clock"); else loader.source = "";
            settleClosed.then = () => { if (counting) round++; counting = !counting; go(); };
            settleClosed.restart();
        }
        Timer { id: settleClosed; interval: 350; property var then: null; onTriggered: then() }
        function nextCase() {
            loader.source = "";
            if (++at >= cases.length) { console.log("SPEED_DONE"); Qt.quit(); return; }
            spec = cases[at];
            got = [];
            round = 1;
            counting = false;
            apply([["Island", "panel", spec.name]].concat(spec.set || []));
            if (spec.page) loader.setSource(Qt.resolvedUrl("modules/island/SettingsPanel.qml"), { initialPage: "clock" });
            ready.restart();
        }
        Timer { id: ready; interval: 700; onTriggered: view.mem(m => { view.memBefore = m; view.idleItems = loader.item ? view.count(loader.item) : 0; view.go(); }) }
        Timer { interval: 1500; running: true; onTriggered: view.nextCase() }
    }
}
