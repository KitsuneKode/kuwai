pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Bluetooth
import Quickshell.Services.Pipewire
import Quickshell.Services.Mpris
import qs.config
import "outputs.mjs" as O

Singleton {
    id: root

    property bool pinned: false
    property var store: O.empty()
    property bool storeLoaded: false
    property var report: ({ presets: [], sinks: {}, readable: false, running: false, unit: false })
    property bool reportLoaded: false
    property var present: []
    property string playing: ""
    property bool armed: false
    property real now: Date.now()
    property var stagedRoute: null
    property string openRow: ""
    readonly property var route: pinned && stagedRoute ? stagedRoute : AudioRoute.summary

    readonly property var sinkNodes: PwState.nodes.filter(n => n && n.type === PwNodeType.AudioSink && !n.isStream && !O.isEffects(n.name))
    PwObjectTracker { objects: root.sinkNodes.concat([PwState.defaultSink, PwState.preferredSink]).filter(n => n) }

    readonly property var readySinks: sinkNodes.filter(n => n.ready)
    readonly property string transportSignature: readySinks.map(n => {
        const p = n.properties || {};
        return [p["api.bluez5.address"], p["api.bluez5.profile"], p["api.bluez5.codec"]].join("/");
    }).join(";")
    onTransportSignatureChanged: syncLive()
    property var live: []
    onLiveChanged: if (!pinned) settle.restart()
    function syncLive() {
        if (pinned) return;
        live = readySinks.map(n => describe(n));
    }
    onReadySinksChanged: syncLive()
    onReportChanged: syncLive()
    readonly property string liveDefault: PwState.defaultSink ? PwState.defaultSink.name || "" : ""
    onLiveDefaultChanged: if (!pinned) settle.restart()
    readonly property string configured: PwState.preferredSink ? PwState.preferredSink.name || "" : ""
    onConfiguredChanged: if (!pinned) settle.restart()
    Timer { id: settle; interval: Theme.handoffMs; onTriggered: root.take() }
    property var firstSeen: ({})

    function take() {
        if (pinned) return;
        const snap = live;
        const t = Date.now(), f = Object.assign({}, firstSeen);
        for (const d of snap) if (!(d.name in f)) f[d.name] = armed ? t : 0;
        firstSeen = f;
        const previous = dev(inUse);
        present = snap;
        defaultMoved();
        const held = interruption && interruption.player;
        if (armed) checkTransport(previous, dev(inUse));
        changed(held);
        anchor();
    }

    readonly property var rows: O.ordered(store, present, report)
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
            profile: String(p["api.bluez5.profile"] || ""), codec: String(p["api.bluez5.codec"] || ""),
            glyph: glyphs[look] || glyphs.other, image: art ? art.image : "",
            volume: n.audio ? n.audio.volume : null, muted: n.audio ? n.audio.muted : false,
            battery: bt && bt.batteryAvailable ? bt.battery : -1, address: String(p["api.bluez5.address"] || "").toUpperCase()
        };
    }
    function node(name) { return sinkNodes.find(n => n.name === name) || null; }
    function dev(name) { return present.find(p => p.name === name) || null; }
    function eqFor(name) {
        const auto = O.autoloadEq(report, name);
        if (auto !== null) return auto;
        const r = store.devices[name];
        return r ? r.eq : "";
    }
    function knows(name) { return !!store.devices[name]; }
    function routeNote(name) {
        const d = dev(name);
        const rt = route || {};
        const eq = rt.name === name && rt.eqOn ? rt.eqLine : "";
        return [eq, d ? O.codecLabel(d.codec) : ""].filter(x => x).join(" · ");
    }

    property string intent: ""
    property real intentAt: 0
    function choose(name) {
        const n = node(name);
        if (!n || pinned) return false;
        interruption = null;
        intent = name;
        intentAt = Date.now();
        Pipewire.preferredDefaultAudioSink = n;
        return true;
    }
    function play(name) {
        if (pinned) return;
        choose(name);
    }
    function anchor() {
        if (pinned) return;
        const to = O.anchor({ armed: armed, inUse: inUse, liveDefault: liveDefault, configured: configured, present: present.map(p => p.name) });
        if (!to) return;
        const n = node(to);
        if (n) Pipewire.preferredDefaultAudioSink = n;
    }

    property string inUse: ""
    property string wasInUse: ""
    property real inUseAt: 0
    function defaultMoved() {
        const next = liveDefault;
        if (!next || next === inUse) return;
        const names = present.map(p => p.name);
        const d = O.guard({ prev: inUse, next: next, intent: intent, intentAt: intentAt, now: Date.now(), freshAt: armed ? firstSeen : ({}),
                            store: store, present: names, kind: O.kindOf({}, next), behind: AudioRoute.target ? AudioRoute.target.name : "" });
        if (d === "revert") { quietUntil = Date.now() + 2500; choose(inUse); return; }
        if (d === "behind") { choose(AudioRoute.target.name); return; }
        if (O.isEffects(next)) return;
        wasInUse = inUse; inUse = next; inUseAt = Date.now();
        playing = next;
        if (armed) refresh();
    }

    property real quietUntil: 0
    property real spokeAt: 0
    function quiet() { return Date.now() < quietUntil; }
    function speaking() { return quiet() || Date.now() - spokeAt < 4000; }

    property var known: []
    property var lastPresent: []
    property var goneList: []
    function changed(held) {
        if (!armed || !storeLoaded) return;
        const names = present.map(p => p.name);
        const added = names.filter(n => known.indexOf(n) < 0);
        const gone = known.filter(n => names.indexOf(n) < 0);
        known = names;
        const t = Date.now();
        if (gone.length) goneList = O.recentGone(goneList, t).concat(gone.map(g => Object.assign({ name: g }, store.devices[g] || {}, lastPresent.find(p => p.name === g) || {}, { at: t })));
        lastPresent = present.slice();
        for (const g of gone) { left(g, held); store = O.gone(store, g, t); save(); }
        for (const a of added) arrived(dev(a));
        noteVolume();
    }
    function arrived(d) {
        if (!d) return;
        const st = (report.sinks || {})[d.name] || {};
        const r = O.appear(store, d, Date.now(), safeLevel, st.eq === O.FLAT ? "" : st.eq || st.legacy || undefined);
        store = r.store;
        save();
        if (r.volume !== null && d.name !== inUse) setVolume(d.name, r.volume);
        refresh(() => { if (O.needsFlat(root.report, d.name, r.isNew)) root.helper(["eq", d.name, ""], () => root.refresh()); });
        const waiting = expecting && (!expecting.address || expecting.address === d.address) ? expecting : null;
        if (waiting) { expecting = null; expectFor.stop(); }
        if (d.name === inUse) return;
        if (r.action === "switch") { spokeAt = Date.now(); play(d.name); return; }
        if (r.action === "ask" && O.freshConnect(d, goneList, Date.now())) { asking = d.name; askBattery = waiting ? waiting.battery : -1; spokeAt = Date.now(); askLater.restart(); return; }
        if (waiting && waiting.card) { spokeAt = Date.now(); Moments.showCard(Object.assign({}, waiting.card, { detail: "Sound stays on " + O.short((dev(inUse) || {}).title || "") }), 3400); }
    }
    property string asking: ""
    property real askBattery: -1
    Timer { id: askLater; interval: 700; onTriggered: root.ask() }
    function ask() {
        const d = dev(asking);
        if (!d || d.name === inUse || Saver.away) return;
        spokeAt = Date.now();
        const c = O.askCard(d);
        const b = d.battery >= 0 ? d.battery : askBattery;
        if (b >= 0) c.battery = b;
        c.act = { secondary: ["Not now", () => {}], primary: ["Play", () => root.play(c.name)] };
        Moments.showCard(c, 12000);
    }

    property var expecting: null
    function expect(card, address) {
        if (!armed || pinned) return false;
        const addr = String(address || "").toUpperCase();
        const here = addr ? present.find(p => p.address === addr) || null : null;
        if (here && here.name === inUse) return false;
        if (here) {
            if (!speaking()) { spokeAt = Date.now(); Moments.showCard(Object.assign({}, card, { detail: "Sound stays on " + O.short((dev(inUse) || {}).title || "") }), 3400); }
            return true;
        }
        expecting = { card: card, address: addr, battery: card && card.battery >= 0 ? card.battery : -1 };
        expectFor.restart();
        return true;
    }
    Timer {
        id: expectFor
        interval: 5000
        onTriggered: {
            const w = root.expecting;
            root.expecting = null;
            if (w && w.card && !root.speaking() && !Saver.away) Moments.showCard(w.card);
        }
    }

    function left(name, held) {
        const current = dev(inUse);
        if (current && current.address && goneList.some(g => g.name === name && g.address === current.address)) return;
        const used = name === inUse || (name === wasInUse && Date.now() - inUseAt < 3000);
        if (!used) return;
        const fb = O.fallback(store, name, present);
        if (!fb) return;
        spokeAt = Date.now();
        quietUntil = Date.now() + 2500;
        if (liveDefault !== fb) play(fb);
        armResume((dev(fb) || {}).kind || "", held);
        fellBack.to = fb;
        fellBack.restart();
    }
    Timer { id: fellBack; property string to: ""; interval: 400; onTriggered: root.sayFellBack(to) }
    function sayFellBack(to) {
        const d = dev(to);
        if (!d || Saver.away) return;
        spokeAt = Date.now();
        Moments.show(Object.assign(O.fallbackNote(d), { tone: Theme.textSecondary }), 2400);
    }

    property var interruption: null
    onPinnedChanged: interruption = null
    Timer { running: !!root.interruption; interval: 300000; onTriggered: root.interruption = null }
    function checkTransport(before, after) {
        const hold = interruption;
        const mode = O.btTransport(after);
        if (!mode || !before || before.address !== after.address || liveDefault !== inUse
                || route.name !== inUse || Saver.away || (configured && configured !== inUse)) {
            interruption = null;
            return;
        }
        const players = Mpris.players.values;
        const active = players.filter(p => p.playbackState === MprisPlaybackState.Playing);
        if (hold) {
            if (mode === "voice" && hold.address === after.address) return;
            interruption = null;
            const p = hold.player;
            if (mode === "music" && hold.address === after.address && hold.paused && !active.length
                    && players.includes(p) && p.canPlay && p.playbackState === MprisPlaybackState.Paused
                    && O.musicTrack(p) === hold.track && (!p.positionSupported || p.position === hold.position)) {
                p.play();
                Moments.show(Object.assign(O.handoffNote(after, "resumed"), { tone: Theme.textPrimary }), 2200);
            }
            return;
        }
        if (mode !== "voice" || O.btTransport(before) !== "music" || active.length !== 1) return;
        const p = active[0], track = O.musicTrack(p);
        if (!track || !p.canPause || !p.canPlay) return;
        resumeWatch = null;
        interruption = { player: p, track: track, address: after.address, at: Date.now(), paused: false };
        p.pause();
        Moments.show(Object.assign(O.handoffNote(after, "paused"), { tone: Theme.textSecondary }), 2600);
    }

    property var stoppedAt: ({})
    property var resumeWatch: null
    Variants {
        model: Mpris.players.values
        QtObject {
            required property var modelData
            readonly property bool playingNow: modelData.playbackState === MprisPlaybackState.Playing
            onPlayingNowChanged: root.notePlayer(modelData, playingNow)
            readonly property bool stopped: modelData.playbackState === MprisPlaybackState.Stopped
            onStoppedChanged: if (stopped && root.interruption && root.interruption.player === modelData) root.interruption = null
            readonly property var trackId: modelData.uniqueId
            onTrackIdChanged: if (root.interruption && root.interruption.player === modelData) root.interruption = null
        }
    }
    function playerKey(p) { return String(p.dbusName || p.identity || ""); }
    function notePlayer(p, on) {
        const hold = interruption;
        if (hold && (on || hold.player === p)) {
            if (!on && !hold.paused && p.playbackState === MprisPlaybackState.Paused
                    && Date.now() - hold.at <= O.RESUME_BEFORE_MS && O.musicTrack(p) === hold.track) {
                hold.paused = true;
                hold.position = p.positionSupported ? p.position : null;
            } else interruption = null;
            if (!on) return;
        }
        if (on) return;
        const s = Object.assign({}, stoppedAt);
        s[playerKey(p)] = Date.now();
        stoppedAt = s;
        if (!resumeWatch) return;
        console.info("[outputs] player stopped", playerKey(p), Date.now() - resumeWatch.at, "ms after the fallback");
        resumeCheck.restart();
    }
    function playerStates() {
        return Mpris.players.values.map(p => ({ name: playerKey(p), playing: p.playbackState === MprisPlaybackState.Playing,
                                                paused: p.playbackState === MprisPlaybackState.Paused, stoppedAt: stoppedAt[playerKey(p)] }));
    }
    function armResume(kind, held) {
        const states = playerStates().filter(p => !held || p.name !== playerKey(held));
        resumeWatch = O.resumeArm(states, Date.now(), kind);
        if (resumeWatch) resumeCheck.restart();
    }
    Timer { id: resumeCheck; interval: 300; onTriggered: root.resume() }
    function resume() {
        const w = resumeWatch;
        const names = O.toResume(w, playerStates(), Date.now());
        if (!names.length) return;
        resumeWatch = Object.assign({}, w, { names: w.names.filter(n => names.indexOf(n) < 0) });
        for (const p of Mpris.players.values) {
            if (names.indexOf(playerKey(p)) < 0 || !p.canPlay) continue;
            console.info("[outputs] resumed", playerKey(p), "after the fallback");
            p.play();
        }
    }

    function setVolume(name, v) {
        const n = node(name);
        if (!n || !n.audio || pinned) return;
        n.audio.volume = Math.max(0, Math.min(1, v));
    }
    readonly property var inUseNode: node(inUse)
    readonly property real inUseVolume: {
        if (inUseNode && inUseNode.audio && typeof inUseNode.audio.volume === "number") return inUseNode.audio.volume;
        const d = present.find(p => p.name === inUse);
        return d && typeof d.volume === "number" ? d.volume : -1;
    }
    onInUseVolumeChanged: if (armed) Qt.callLater(root.noteVolume)
    function noteVolume() {
        if (!armed || pinned || inUseVolume < 0 || !knows(inUse)) return;
        const cap = O.overLimit(store, inUse, inUseVolume);
        if (cap !== null) { setVolume(inUse, cap); return; }
        const s = O.noteVolume(store, inUse, inUseVolume);
        if (s !== store) { store = s; save(); }
    }

    function move(name, delta) { store = O.move(store, present, name, delta); save(); }
    function setPolicy(d, v) { store = O.setField(store, d, "onConnect", v); save(); }
    function setLimit(d, v) { store = O.setField(store, d, "limit", v); save(); if (d.name === inUse) noteVolume(); }
    function setEq(d, preset) {
        store = O.setField(store, d, "eq", preset);
        save();
        if (!dev(d.name) || pinned || !report.readable) return;
        const now = d.name === (route || {}).name && report.running;
        helper(["eq", d.name, preset].concat(now ? ["--now"] : []), () => root.refresh());
    }
    function forget(name) { if (dev(name)) return; store = O.forget(store, name); save(); }
    function startEq() {
        if (pinned || report.running || !report.unit) return;
        helper(["start"], () => startedEq.restart());
    }
    Timer { id: startedEq; interval: 3000; onTriggered: root.refresh() }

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
    function refresh(then) {
        if (!then && jobs.some(j => j.args[0] === "status" && !j.then)) return;
        helper(["status"], then);
    }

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

    Timer { running: Pipewire.ready && !root.pinned && !root.started; interval: 4000; onTriggered: root.start() }
    property bool started: false
    function start() {
        if (started || pinned || !storeLoaded || !Pipewire.ready) return;
        started = true;
        refresh(() => {
            root.present = root.live;
            let s = root.store;
            for (const d of root.present) {
                const st = (root.report.sinks || {})[d.name] || {};
                s = O.adopt(s, d, Date.now(), st.eq === O.FLAT ? "" : st.eq || st.legacy || undefined);
                if (typeof d.volume === "number" && s.devices[d.name].volume === null) s = O.noteVolume(s, d.name, d.volume);
            }
            root.store = s;
            root.save();
            const f = {};
            for (const d of root.present) f[d.name] = 0;
            root.firstSeen = f;
            root.known = root.present.map(p => p.name);
            root.lastPresent = root.present.slice();
            root.inUse = root.liveDefault;
            root.playing = root.liveDefault;
            root.armed = true;
            root.anchor();
        });
    }

    Timer { interval: 60000; repeat: true; running: (root.armed || root.pinned) && !Saver.screensOff && !Saver.locked; onTriggered: root.now = Date.now() }

    IpcHandler {
        target: "outputs"
        function state(): string { return JSON.stringify({ playing: root.playing, inUse: root.inUse, configured: root.configured, rows: root.rows, route: root.route }); }
    }
}
