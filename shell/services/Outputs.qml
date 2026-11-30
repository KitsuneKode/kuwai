pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Bluetooth
import Quickshell.Services.Pipewire
import qs.config
import "outputs.mjs" as O

Singleton {
    id: root

    property bool pinned: false
    property var store: O.empty()
    property bool storeLoaded: false
    property var report: ({ presets: [], sinks: {}, readable: false })
    property bool reportLoaded: false
    property var present: []
    property string playing: ""
    property bool armed: false
    property real now: Date.now()
    property var stagedRoute: null
    property string openRow: ""
    readonly property var route: pinned && stagedRoute ? stagedRoute : AudioRoute.summary

    readonly property var sinkNodes: Pipewire.nodes.values.filter(n => n.type === PwNodeType.AudioSink && !n.isStream && !O.isEffects(n.name))
    readonly property var eeSink: Pipewire.nodes.values.find(n => n.name === "easyeffects_sink") || null
    PwObjectTracker { objects: root.sinkNodes.concat([root.eeSink, Pipewire.defaultAudioSink]).filter(n => n) }

    readonly property var live: sinkNodes.filter(n => n.ready).map(n => describe(n))
    onLiveChanged: if (!pinned) { present = live; changed(); }
    readonly property string liveDefault: Pipewire.defaultAudioSink ? Pipewire.defaultAudioSink.name || "" : ""
    onLiveDefaultChanged: if (!pinned) Qt.callLater(root.defaultMoved)
    readonly property var sinkNames: sinkNodes.map(n => n.name)
    onSinkNamesChanged: {
        const t = Date.now(), f = Object.assign({}, firstSeen);
        for (const n of sinkNames) if (!(n in f)) f[n] = armed ? t : 0;
        firstSeen = f;
    }
    property var firstSeen: ({})

    readonly property var rows: O.ordered(store, present)
    readonly property var presets: report.presets || []
    readonly property var playingDev: present.find(p => p.name === playing) || null
    readonly property real safeLevel: Math.max(0.05, Math.min(1, Settings.soundSafeLevel / 100))

    readonly property var glyphs: ({
        iem: "\u{f184f}", earbuds: "\u{f184f}", headphones: "\u{f02cb}", speaker: "\u{f04c3}",
        usb: "\u{f0553}", bluetooth: "\u{f00af}", builtin: "\u{f0322}", hdmi: "\u{f0379}", other: "\u{f04c3}"
    })
    function btDevice(p) {
        const addr = String(p["api.bluez5.address"] || "").toUpperCase();
        return addr ? Bluetooth.devices.values.find(d => String(d.address).toUpperCase() === addr) || null : null;
    }
    function describe(n) {
        const p = n.properties || {};
        const kind = O.kindOf(p, n.name);
        const bt = kind === "bluetooth" ? btDevice(p) : null;
        const nick = String(p["node.nick"] || n.nickname || "");
        const raw = (bt && bt.name) || String(p["device.description"] || n.description || n.name);
        const art = DeviceArt.lookup(raw) || (nick ? DeviceArt.lookup(nick) : null);
        const jack = ((report.sinks || {})[n.name] || {}).route === "Headphones";
        const title = kind === "builtin" ? (jack ? "Headphone Jack" : "Built-in Speakers")
                    : kind === "hdmi" ? (nick || "Display Audio")
                    : art ? (art.via || art.label) : (bt && bt.name) || nick || raw;
        const look = art && art.kind ? art.kind : kind === "bluetooth" ? "earbuds" : kind;
        return {
            name: n.name, kind: kind, title: title, detail: art && art.via ? art.label : "",
            codec: String(p["api.bluez5.codec"] || ""), glyph: glyphs[look] || glyphs.other, image: art ? art.image : "",
            volume: n.audio ? n.audio.volume : null, muted: n.audio ? n.audio.muted : false,
            battery: bt && bt.batteryAvailable ? bt.battery : -1
        };
    }
    function node(name) { return sinkNodes.find(n => n.name === name) || null; }
    function dev(name) { return present.find(p => p.name === name) || null; }
    function eqFor(name) {
        const r = store.devices[name];
        return r ? r.eq : "";
    }
    function knows(name) { return !!store.devices[name]; }
    function routeNote(name) {
        const d = dev(name);
        const eq = AudioRoute.output && AudioRoute.output.name === name && AudioRoute.summary.eqOn ? AudioRoute.summary.eq + " EQ" : "";
        return [eq, d ? O.codecLabel(d.codec) : ""].filter(x => x).join(" · ");
    }

    property string intent: ""
    property real intentAt: 0
    function choose(name) {
        const n = node(name);
        if (!n || pinned) return false;
        intent = name;
        intentAt = Date.now();
        Pipewire.preferredDefaultAudioSink = n;
        return true;
    }
    function play(name) {
        if (pinned) return;
        intent = name;
        intentAt = Date.now();
        const eq = eqFor(name);
        if (knows(name) && ((report.sinks || {})[name] || {}).eq !== (eq || report.flat || O.FLAT)) helper(["eq", name, eq], () => root.choose(name));
        else choose(name);
    }

    property string inUse: ""
    property string wasInUse: ""
    property real inUseAt: 0
    function defaultMoved() {
        const next = liveDefault;
        if (!next) return;
        const names = present.map(p => p.name);
        const d = O.guard({ prev: inUse, next: next, intent: intent, intentAt: intentAt, now: Date.now(), freshAt: armed ? firstSeen : ({}),
                            store: store, present: names, kind: O.kindOf({}, next), behind: AudioRoute.target ? AudioRoute.target.name : "" });
        if (d === "revert") { quietUntil = Date.now() + 2500; choose(inUse); return; }
        if (d === "behind") { choose(AudioRoute.target.name); return; }
        if (O.isEffects(next)) return;
        if (next !== inUse) { wasInUse = inUse; inUse = next; inUseAt = Date.now(); }
        playing = next;
    }

    property real quietUntil: 0
    property real spokeAt: 0
    function quiet() { return Date.now() < quietUntil; }
    function speaking() { return quiet() || Date.now() - spokeAt < 4000; }

    property var known: []
    function changed() {
        if (!armed || !storeLoaded) return;
        const names = present.map(p => p.name);
        const added = names.filter(n => known.indexOf(n) < 0);
        const gone = known.filter(n => names.indexOf(n) < 0);
        known = names;
        for (const g of gone) { left(g); store = O.gone(store, g, Date.now()); save(); }
        for (const a of added) arrived(dev(a));
        noteVolume();
    }
    function arrived(d) {
        if (!d) return;
        const st = (report.sinks || {})[d.name] || {};
        const r = O.appear(store, d, Date.now(), safeLevel, st.eq === O.FLAT ? "" : st.eq || st.legacy || undefined);
        store = r.store;
        save();
        if (r.volume !== null) setVolume(d.name, r.volume);
        if (!report.sinks || !report.sinks[d.name]) refresh(() => root.syncEq(d.name));
        else syncEq(d.name);
        if (d.name === inUse) return;
        if (r.action === "switch") { spokeAt = Date.now(); play(d.name); return; }
        if (r.action === "ask") { asking = d.name; spokeAt = Date.now(); askLater.restart(); }
    }
    property string asking: ""
    Timer { id: askLater; interval: 1500; onTriggered: root.ask() }
    function ask() {
        const d = dev(asking);
        if (!d || d.name === inUse || Saver.away) return;
        spokeAt = Date.now();
        const c = O.askCard(d, dev(inUse));
        if (d.battery >= 0) c.battery = d.battery;
        c.act = { secondary: ["Not now", () => {}], primary: ["Play", () => root.play(c.name)] };
        Moments.showCard(c, 12000);
    }
    function left(name) {
        const used = name === inUse || (name === wasInUse && Date.now() - inUseAt < 3000);
        if (!used) return;
        const was = store.devices[name];
        const fb = O.fallback(store, name, present);
        if (!fb) return;
        spokeAt = Date.now();
        quietUntil = Date.now() + 2500;
        if (liveDefault !== fb) play(fb);
        fellBack.gone = was ? was.title : "";
        fellBack.to = fb;
        fellBack.restart();
    }
    Timer { id: fellBack; property string gone: ""; property string to: ""; interval: 400; onTriggered: root.sayFellBack(gone, to) }
    function sayFellBack(goneTitle, to) {
        const d = dev(to);
        if (!d || Saver.away) return;
        spokeAt = Date.now();
        const others = O.ordered(store, present).filter(r => r.present && r.name !== to).map(r => dev(r.name)).filter(x => x);
        const c = O.fallbackCard(d, goneTitle, others);
        c.pick = name => { root.play(name); Moments.dropCard(); };
        Moments.showCard(c, 6000);
    }

    function setVolume(name, v) {
        const n = node(name);
        if (!n || !n.audio || pinned) return;
        n.audio.volume = Math.max(0, Math.min(1, v));
    }
    readonly property real inUseVolume: { const d = present.find(p => p.name === inUse); return d && typeof d.volume === "number" ? d.volume : -1; }
    onInUseVolumeChanged: noteVolume()
    function noteVolume() {
        if (!armed || pinned || inUseVolume < 0 || !knows(inUse)) return;
        const cap = O.overLimit(store, inUse, inUseVolume);
        if (cap !== null) { setVolume(inUse, cap); return; }
        const s = O.noteVolume(store, inUse, inUseVolume);
        if (s !== store) { store = s; save(); }
    }

    readonly property real eeVolume: eeSink && eeSink.audio ? eeSink.audio.volume : -1
    onEeVolumeChanged: Qt.callLater(root.unstack)
    function unstack() {
        if (!armed || pinned || eeVolume < 0 || (eeSink.audio && eeSink.audio.muted)) return;
        const out = AudioRoute.target ? node(AudioRoute.target.name) : null;
        if (!out || !out.audio) return;
        const f = O.fold(eeVolume, out.audio.volume);
        if (!f) return;
        out.audio.volume = f.device;
        eeSink.audio.volume = f.effects;
    }

    function move(name, delta) { store = O.move(store, present, name, delta); save(); }
    function setPolicy(d, v) { store = O.setField(store, d, "onConnect", v); save(); }
    function setLimit(d, v) { store = O.setField(store, d, "limit", v); save(); if (d.name === inUse) noteVolume(); }
    function setEq(d, preset) {
        store = O.setField(store, d, "eq", preset);
        save();
        if (dev(d.name)) syncEq(d.name);
    }
    function forget(name) { if (dev(name)) return; store = O.forget(store, name); save(); }
    function syncEq(name) {
        if (pinned || !knows(name) || !report.readable) return;
        const want = eqFor(name);
        const st = (report.sinks || {})[name];
        if (!st || st.eq === (want || report.flat || O.FLAT)) return;
        helper(["eq", name, want], () => root.refresh());
    }

    property var jobs: []
    function helper(args, then) {
        if (pinned) return;
        jobs = jobs.concat([{ args: args, then: then || null }]);
        if (!runner.running) next();
    }
    function next() {
        if (!jobs.length) return;
        runner.job = jobs[0];
        jobs = jobs.slice(1);
        runner.command = [Paths.bin + "/kuwai-sound"].concat(runner.job.args);
        runner.running = true;
    }
    Process {
        id: runner
        property var job: null
        stdout: StdioCollector { id: out }
        onExited: {
            const j = runner.job;
            runner.job = null;
            if (j && j.args[0] === "status") {
                try { const r = JSON.parse(out.text); if (r && typeof r === "object") { root.report = r; root.reportLoaded = true; } } catch (e) {}
            }
            if (j && j.then) j.then();
            root.next();
        }
    }
    function refresh(then) { helper(["status"], then); }

    FileView {
        id: file
        path: (Quickshell.env("XDG_CONFIG_HOME") || Quickshell.env("HOME") + "/.config") + "/kuwai/outputs.json"
        watchChanges: true
        atomicWrites: true
        printErrors: false
        onFileChanged: if (!saving.running) reload()
        onLoaded: { if (!root.pinned) root.store = O.parse(text()); root.storeLoaded = true; root.start(); }
        onLoadFailed: { root.storeLoaded = true; root.start(); }
    }
    Timer { id: saving; interval: 800; onTriggered: if (!root.pinned) file.setText(O.serialize(root.store)) }
    function save() { if (!pinned) saving.restart(); }

    Timer { running: Pipewire.ready && !root.pinned; interval: 4000; onTriggered: root.start() }
    property bool started: false
    function start() {
        if (started || pinned || !storeLoaded || !Pipewire.ready) return;
        started = true;
        helper(["migrate"]);
        refresh(() => {
            let s = root.store;
            for (const d of root.present) {
                const st = (root.report.sinks || {})[d.name] || {};
                s = O.adopt(s, d, Date.now(), st.eq === O.FLAT ? "" : st.eq || st.legacy || undefined);
                if (typeof d.volume === "number" && s.devices[d.name].volume === null) s = O.noteVolume(s, d.name, d.volume);
            }
            root.store = s;
            root.save();
            root.known = root.present.map(p => p.name);
            root.inUse = root.liveDefault;
            root.playing = root.liveDefault;
            root.armed = true;
            for (const d of root.present) root.syncEq(d.name);
            root.unstack();
        });
    }

    Timer { interval: 60000; repeat: true; running: root.armed || root.pinned; onTriggered: root.now = Date.now() }

    IpcHandler {
        target: "outputs"
        function state(): string { return JSON.stringify({ playing: root.playing, inUse: root.inUse, rows: root.rows, route: AudioRoute.summary }); }
    }
}
