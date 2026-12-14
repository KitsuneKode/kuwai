import QtQuick
import Quickshell
import Quickshell.Io
import qs.config
import "code.mjs" as C

Scope {
    id: root

    property var store: C.store(300, 2000000)
    property var queue: []
    property var waiting: ({})
    property var flight: ({})
    property string payload: ""
    property real brokenAt: 0
    property int seq: 0
    property int runs: 0
    property real lastRunMs: 0
    property real startedAt: 0
    signal ready(string key)

    function clear() {
        settle.stop();
        store = C.store(300, 2000000);
        queue = [];
        waiting = ({});
        flight = ({});
        payload = "";
    }
    function look(key) {
        return C.get(store, key);
    }
    function want(key, lang, text) {
        if (!key || C.has(store, key) || waiting[key]) return;
        if (text.length > C.LIMIT || Date.now() - brokenAt < 60000) return;
        waiting[key] = true;
        queue.push({ key: key, lang: lang, text: text });
        settle.restart();
    }
    function take(lang, text, shade) {
        const key = C.keyOf(lang, text);
        if (shade && C.safe(shade.html) && C.shownText(shade.html) === text) C.put(store, key, shade);
        ready(key);
    }

    Timer {
        id: settle
        interval: Theme.kickMs
        onTriggered: root.flush()
    }
    function flush() {
        if (proc.running || !queue.length) return;
        const b = C.batch(queue);
        queue = b.rest;
        const asks = [];
        const map = {};
        for (const a of b.take) {
            const id = (++seq).toString(36);
            map[id] = a;
            asks.push({ id: id, lang: a.lang, text: a.text });
        }
        flight = map;
        payload = C.requests(asks);
        startedAt = Date.now();
        proc.stdinEnabled = true;
        proc.running = true;
    }
    function landed(line) {
        const r = C.reply(line);
        if (!r) return;
        const a = flight[r.id];
        if (!a) return;
        if (r.image) {
            C.put(store, a.key, { image: r.image });
            delete waiting[a.key];
            a.answered = true;
            ready(a.key);
            return;
        }
        const html = r.html !== undefined && C.shownText(r.html) === a.text ? r.html : "";
        C.put(store, a.key, { name: r.name || "", html: html });
        delete waiting[a.key];
        a.answered = true;
        ready(a.key);
    }
    function finished(code) {
        let answered = 0;
        for (const id in flight) {
            const a = flight[id];
            if (a.answered) { answered++; continue; }
            delete waiting[a.key];
            if (!C.has(store, a.key)) C.put(store, a.key, { name: "", html: "" });
            ready(a.key);
        }
        if (!answered && code !== 0) brokenAt = Date.now();
        flight = ({});
        runs++;
        lastRunMs = Date.now() - startedAt;
        if (queue.length) settle.restart();
    }

    Process {
        id: proc
        command: ["setpriv", "--pdeathsig", "KILL", "--", Paths.bin + "/kuwai-render", "--code"]
        stdinEnabled: true
        onStarted: {
            write(root.payload);
            root.payload = "";
            stdinEnabled = false;
        }
        stdout: SplitParser {
            splitMarker: "\n"
            onRead: line => root.landed(line)
        }
        onExited: code => root.finished(code)
    }
}
