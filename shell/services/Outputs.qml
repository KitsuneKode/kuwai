pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Bluetooth
import Quickshell.Hyprland
import Quickshell.Services.Pipewire
import Quickshell.Services.Mpris
import qs.config
import "outputs.mjs" as O
import "volumeCurve.mjs" as Vol

Singleton {
    id: root

    property bool pinned: false
    property var store: O.empty()
    property bool storeLoaded: false
    property var report: ({ presets: [], sinks: {}, readable: false, running: false, unit: false, clock: { rate: 48000, allowedRates: [48000], forceRate: 0, mode: "smooth" }, btAutoswitch: null })
    property bool reportLoaded: false
    property var present: []
    property string playing: ""
    property bool armed: false
    property real now: Date.now()
    property var stagedRoute: null
    property var stagedIssue: null
    property var stagedCallState: null
    property string openRow: ""
    readonly property var missingUsb: O.missingPreferred(rows)
    readonly property var usbProfileOff: {
        const hit = (usbChecks || []).find(d => d && d.state === "profile" && d.cardName);
        return hit ? { title: hit.title || "USB audio", card: hit.cardName } : null;
    }
    readonly property var clock: report && report.clock ? report.clock : ({ rate: 48000, allowedRates: [48000], forceRate: 0, mode: "smooth" })
    readonly property var btAutoswitch: report && report.btAutoswitch !== undefined ? report.btAutoswitch : null
    property var usbChecks: []
    property bool usbCheckFailed: false
    readonly property bool checkingUsb: usbProbe.running
    readonly property string connectionKey: present.map(d => d.name).sort().join("\n")
    onConnectionKeyChanged: if (!pinned) { usbChecks = []; usbCheckFailed = false; routedSerials = ({}); if (armed) applySavedAppRoutes(); }
    function usbMessage(row) {
        if (!row || row.present || row.kind !== "usb") return "";
        if (checkingUsb) return "Checking the connection…";
        if (usbCheckFailed) return "Couldn’t check this output. Try again.";
        const key = Qt.md5(O.usbBase(row.name));
        const found = usbChecks.find(d => d.deviceKey === key || (pinned && d.title === row.title));
        if (found) return found.detail;
        if (present.some(d => O.usbBase(d.name) === O.usbBase(row.name))) return "Connected with another audio profile.";
        return usbChecks.length ? "No matching output found. Check the cable and try another port." : "";
    }
    function checkUsb() {
        if (pinned || checkingUsb) return;
        usbProbe.startedWith = connectionKey;
        usbProbe.running = true;
    }
    Process {
        id: usbProbe
        property string startedWith: ""
        command: ["setpriv", "--pdeathsig", "KILL", "--", Paths.bin + "/kuwai-sound", "doctor", "--json"]
        stdout: StdioCollector {
            onStreamFinished: {
                if (root.pinned || usbProbe.startedWith !== root.connectionKey) return;
                let result = null;
                try { result = JSON.parse(text); } catch (e) {}
                root.usbChecks = Array.isArray(result?.devices) ? result.devices : [];
                root.usbCheckFailed = !Array.isArray(result?.devices);
            }
        }
        onExited: code => {
            if (root.pinned || usbProbe.startedWith !== root.connectionKey) return;
            if (code !== 0) root.usbCheckFailed = true;
            else if (!root.usbCheckFailed) root.refresh();
        }
    }
    Timer { running: usbProbe.running; interval: 12000; onTriggered: if (usbProbe.running) usbProbe.signal(9) }
    readonly property var route: pinned && stagedRoute ? stagedRoute : AudioRoute.summary

    readonly property var sinkNodes: PwState.nodes.filter(n => n && n.type === PwNodeType.AudioSink && !n.isStream && O.validName(n.name))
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
        for (const name of Object.keys(f)) if (!snap.some(d => d.name === name)) delete f[name];
        firstSeen = f;
        const previous = dev(inUse);
        present = snap;
        defaultMoved();
        const held = interruption && interruption.player;
        if (armed) checkTransport(previous, dev(inUse));
        changed(held, previous);
        anchor();
    }

    readonly property var rows: O.ordered(store, present, report)
    readonly property var presets: report.presets || []
    readonly property var playingDev: present.find(p => p.name === playing) || null
    readonly property real safeLevel: Math.max(0.05, Math.min(1, Settings.soundSafeLevel / 100))

    readonly property var glyphs: ({
        iem: "ear", earbuds: "ear", headphones: "headphones", "hearing-aid": "ear",
        speaker: "speaker-high", car: "car", tv: "television",
        usb: "usb", bluetooth: "bluetooth", builtin: "speaker-high", hdmi: "television", other: "speaker-high"
    })
    function monitorModel() {
        const ext = Hyprland.monitors.values.filter(m => m && !/^(eDP|LVDS|DSI)-/.test(m.name || ""));
        if (ext.length !== 1) return "";
        const o = ext[0].lastIpcObject || {};
        return o.model || "";
    }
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
        const sinkRep = (report.sinks || {})[n.name] || {};
        const jack = sinkRep.route === "Headphones";
        const mon = kind === "hdmi" ? monitorModel() : "";
        const title = art ? (art.via || art.label)
                    : (bt && bt.name) ? bt.name
                    : O.cleanDeviceName(raw, { kind: kind, jack: jack, nick: nick, monitor: mon });
        const rec = store.devices[n.name];
        const formFactor = String(p["device.form-factor"] || "");
        const btIcon = bt ? String(bt.icon || "") : "";
        const names = [raw, nick, String(p["device.description"] || "")];
        const form = O.deviceType({
            kind: kind, names: names, art: art && art.kind ? art.kind : "", jack: jack,
            said: rec ? rec.worn || "" : "", form: rec ? rec.form || "" : "",
            formFactor: formFactor, icon: btIcon
        });
        return {
            name: n.name, kind: kind, title: title, jack: jack, art: art && art.kind ? art.kind : "",
            names: names, detail: art && art.via ? art.label : "", form: form, formFactor: formFactor, btIcon: btIcon,
            profile: String(p["api.bluez5.profile"] || ""), codec: String(p["api.bluez5.codec"] || ""),
            sampleRate: Number(sinkRep.sampleRate || 0), sampleFormat: String(sinkRep.sampleFormat || ""),
            glyph: O.deviceIcon(form), image: art ? art.image : "",
            volume: n.audio ? n.audio.volume : null, muted: n.audio ? n.audio.muted : false,
            battery: bt && bt.batteryAvailable ? bt.battery : -1, address: String(p["api.bluez5.address"] || "").toUpperCase()
        };
    }
    function node(name) { return sinkNodes.find(n => n.name === name) || null; }
    function dev(name) { return present.find(p => p.name === name) || null; }
    function deviceType(name) {
        const d = dev(name), r = store.devices[name];
        if (!d && !r) return "speaker";
        const names = d && Array.isArray(d.names) ? d.names : [d ? d.title : (r ? r.title : ""), name];
        return O.deviceType({
            kind: d ? d.kind : (r ? r.kind : ""),
            names: names,
            art: d ? d.art || "" : "", jack: !!(d && d.jack),
            said: r ? r.worn || "" : "", form: r ? r.form || "" : (d ? d.form || "" : ""),
            formFactor: d ? d.formFactor || "" : "", icon: d ? d.btIcon || "" : ""
        });
    }
    function deviceIcon(name) { return O.deviceIcon(deviceType(name)); }
    function deviceLabel(name) { return O.deviceLabel(deviceType(name)); }
    function limitFor(name) {
        const r = store.devices[name];
        return r && typeof r.limit === "number" && r.limit > 0 ? r.limit : 0;
    }
    function clampVolume(name, v) { return Vol.applyLimit(v, limitFor(name)); }
    function worn(name) {
        const d = dev(name), r = store.devices[name];
        if (!d) return false;
        const names = Array.isArray(d.names) ? d.names : [d.title || "", name];
        return O.wornOnEars({
            kind: d.kind, names: names, art: d.art || "", jack: !!d.jack,
            said: r ? r.worn || "" : "", form: r ? r.form || "" : "",
            formFactor: d.formFactor || "", icon: d.btIcon || ""
        });
    }
    function wasWarned(name) {
        const r = store.devices[name];
        return !!(r && typeof r.warnedAt === "number" && r.warnedAt > 0);
    }
    function setWarned(name) {
        if (!O.validName(name)) return;
        store = O.setField(store, dev(name) || { name: name }, "warnedAt", Date.now());
        save();
    }
    function setDeviceType(d, form) {
        if (!d || !O.isDeviceType(form)) return;
        store = O.setField(store, d, "form", form);
        save();
        syncLive();
    }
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
        return [eq, d ? O.codecLabel(d.codec) : "", d ? O.formatLabel(d.sampleRate, d.sampleFormat) : ""].filter(x => x).join(" · ");
    }

    readonly property var sourceNodes: PwState.nodes.filter(n => n && n.type === PwNodeType.AudioSource && !n.isStream)
    readonly property var sourceSummaries: sourceNodes.map(n => {
        const p = n.properties || {};
        const bus = String(p["device.bus"] || "");
        const internal = bus === "pci" || p["device.form-factor"] === "internal";
        const kind = p["device.api"] === "bluez5" || /^bluez_input\./.test(n.name || "") ? "bluetooth" : bus || "other";
        const raw = String(p["device.description"] || n.nickname || n.description || n.name || "");
        return { name: n.name || "", title: O.cleanMicName(raw, { internal: internal }), kind: kind, bus: bus, internal: internal, jack: false };
    })
    readonly property var activeSourceSummary: {
        const src = PwState.defaultSource;
        if (!src) return null;
        return sourceSummaries.find(s => s.name === src.name) || {
            name: src.name || "", title: O.cleanMicName(src.nickname || src.description || src.name || ""),
            kind: /^bluez_input\./.test(src.name || "") ? "bluetooth" : "other"
        };
    }
    readonly property var callState: {
        if (pinned && stagedCallState !== null) return stagedCallState;
        return O.callAudioState({
            activeOutput: playingDev,
            activeSource: activeSourceSummary,
            sources: sourceSummaries,
            micInUse: !!playingDev && playingDev.kind === "bluetooth" && Activities.micInUse
        });
    }

    property var lostUsb: null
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
    property var hand: null
    function play(name) {
        if (pinned) return;
        if (node(name)) hand = O.handPick(name, present.map(p => p.name));
        send(name);
    }
    function send(name) {
        if (pinned) return;
        lostUsb = null;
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
        const t = Date.now();
        const d = O.guard({ prev: inUse, next: next, intent: intent, intentAt: intentAt, now: t, freshAt: armed ? firstSeen : ({}), hand: hand,
                            store: store, present: names, kind: O.kindOf({}, next), behind: AudioRoute.target ? AudioRoute.target.name : "" });
        if (d === "revert") { quietUntil = Date.now() + 2500; choose(inUse); return; }
        if (d === "behind") { choose(AudioRoute.target.name); return; }
        if (!O.validName(next)) return;
        if (lostUsb && names.includes(lostUsb.to) && next !== lostUsb.to && next !== lostUsb.name) lostUsb = null;
        const elsewhere = armed && names.includes(inUse) && !(intent === next && t - intentAt < O.INTENT_MS) && t - (firstSeen[next] || 0) >= O.FRESH_MS;
        if (elsewhere) hand = O.handPick(next, names);
        wasInUse = inUse; inUse = next; inUseAt = t;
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
    function changed(held, previous) {
        if (!armed || !storeLoaded) return;
        const names = present.map(p => p.name);
        const added = names.filter(n => known.indexOf(n) < 0);
        const gone = known.filter(n => names.indexOf(n) < 0);
        known = names;
        const t = Date.now();
        if (gone.length) goneList = goneList.filter(g => t - g.at < O.USB_RESET_MS).concat(gone.map(g => Object.assign({ name: g }, store.devices[g] || {}, lastPresent.find(p => p.name === g) || {}, { at: t })));
        lastPresent = present.slice();
        for (const g of gone) {
            if (intent === g) { intent = ""; intentAt = 0; }
            if (hand && hand.name === g) hand = null;
            if (asking === g) { asking = ""; askLater.stop(); }
            Moments.dropCardByKey("output:" + g);
            left(g, held, previous);
            store = O.gone(store, g, t);
            save();
        }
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
        if (r.isNew) refresh(() => {
            if (root.dev(d.name) && !root.store.devices[d.name]?.eq && O.needsFlat(root.report, d.name, true))
                root.helper(["eq", d.name, ""], () => root.refresh());
        });
        else refresh();
        const waiting = expecting && (!expecting.address || expecting.address === d.address) ? expecting : null;
        if (waiting) { expecting = null; expectFor.stop(); }
        if (d.name === inUse) return;
        if (r.action === "ask" && O.returningUsb(lostUsb, d, inUse, Date.now()) && (liveDefault === inUse || liveDefault === d.name)) {
            if (asking && dev(asking)?.kind === "usb") {
                askLater.stop();
                Moments.dropCardByKey("output:" + asking);
                asking = "";
            }
            fellBack.stop();
            send(d.name);
            return;
        }
        const on = dev(intent) && Date.now() - intentAt < O.INTENT_MS ? intent : inUse;
        const wins = O.contest(store, on, d.name, hand);
        if (wins === "next" && !inCall()) { spokeAt = Date.now(); send(d.name); fellBack.to = d.name; fellBack.restart(); return; }
        if (r.action === "switch" && !wins) { spokeAt = Date.now(); send(d.name); return; }
        if (d.kind === "usb" && lostUsb && inUse === lostUsb.to && Date.now() - lostUsb.at < O.USB_RESET_MS
                && goneList.some(g => g.name === d.name && Math.abs(g.at - lostUsb.at) < O.CHURN_MS)) return;
        if (askLater.running && O.contest(store, asking, d.name) === "current") return;
        if (r.action !== "none" && O.freshConnect(d, goneList, Date.now())) { asking = d.name; askBattery = waiting ? waiting.battery : -1; spokeAt = Date.now(); askLater.restart(); return; }
        if (waiting && waiting.card) { spokeAt = Date.now(); Moments.showCard(Object.assign({}, waiting.card, { detail: "Sound stays on " + O.short((dev(inUse) || {}).title || "") }), 3400); }
    }
    function inCall() { const d = dev(inUse); return !!d && O.btTransport(d) === "voice"; }
    property string asking: ""
    property real askBattery: -1
    Timer { id: askLater; interval: 700; onTriggered: root.ask() }
    function ask() {
        const d = dev(asking);
        if (!d || d.name === inUse || Saver.away || O.policy(store, d.name, d.kind) === "never") return;
        spokeAt = Date.now();
        const c = O.askCard(d);
        const b = d.battery >= 0 ? d.battery : askBattery;
        if (b >= 0) c.battery = b;
        c.act = { secondary: ["Not now", () => {}], primary: ["Play", () => { if (root.dev(c.name) && O.policy(root.store, c.name, d.kind) !== "never") root.play(c.name); }] };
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

    function left(name, held, previous) {
        const current = dev(inUse);
        if (current && current.address && goneList.some(g => g.name === name && g.address === current.address)) return;
        const used = name === inUse || (name === wasInUse && Date.now() - inUseAt < 3000);
        if (!used) return;
        const fb = O.fallback(store, name, present);
        if (!fb) {
            if (!dev(inUse)) { inUse = ""; playing = ""; }
            lostUsb = null;
            return;
        }
        spokeAt = Date.now();
        quietUntil = Date.now() + 2500;
        const cascade = lostUsb && lostUsb.to === name && Date.now() - lostUsb.at < O.USB_RESET_MS ? lostUsb : null;
        if (liveDefault !== fb) send(fb);
        if (cascade) lostUsb = { name: cascade.name, at: cascade.at, to: fb };
        else if (previous?.kind === "usb" && previous.name === name) lostUsb = { name, at: Date.now(), to: fb };
        armResume((dev(fb) || {}).kind || "", held);
        fellBack.to = fb;
        fellBack.restart();
    }
    Timer { id: fellBack; property string to: ""; interval: 400; onTriggered: root.sayFellBack(to) }
    function sayFellBack(to) {
        const d = dev(to);
        if (!d || Saver.away || to !== liveDefault) return;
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
    function moveBluetooth(name, delta) { store = O.moveBluetooth(store, present, name, delta); save(); }
    function setPolicy(d, v) {
        store = O.setField(store, d, "onConnect", v);
        if (v !== "ask") Moments.dropCardByKey("output:" + d.name);
        if (lostUsb?.name === d.name) lostUsb = null;
        save();
    }
    function setLimit(d, v) { store = O.setField(store, d, "limit", v); save(); if (d.name === inUse) noteVolume(); }
    function setWorn(name, v) { store = O.setField(store, dev(name) || { name: name }, "worn", v); save(); syncLive(); }
    function setAppRoute(appKey, sinkName) {
        store = O.setAppRoute(store, appKey, sinkName);
        save();
    }
    function clearAppRoute(appKey) {
        store = O.clearAppRoute(store, appKey);
        save();
    }
    function appRouteFor(appKey) { return O.appRouteFor(store, appKey); }
    function restoreStereo(sinkName, micName) {
        if (pinned || !O.validName(sinkName)) return;
        const args = ["restore-stereo", sinkName].concat(micName && O.validName(micName) ? [micName] : []);
        helper(args, () => root.refresh());
    }
    function enableProfile(cardName) {
        if (pinned || !cardName) return;
        helper(["enable-profile", String(cardName)], () => { root.usbChecks = []; root.refresh(); });
    }
    function setBtAutoswitch(on) {
        if (pinned) return;
        helper(["bt-autoswitch", on ? "on" : "off"], () => root.refresh());
    }
    function setRateMode(mode) {
        if (pinned || ["smooth", "hires", "follow"].indexOf(mode) < 0) return;
        helper(["rate", mode], () => root.refresh());
    }
    function restartAudio() {
        if (pinned) return;
        helper(["fix-service"], () => startedEq.restart());
    }
    function setEq(d, preset) {
        store = O.setField(store, d, "eq", preset);
        save();
        if (!dev(d.name) || pinned || !report.readable) return;
        const now = d.name === (route || {}).name && report.running;
        helper(["eq", d.name, preset].concat(now ? ["--now"] : []), () => root.refresh());
    }
    readonly property var streamNodes: PwState.nodes.filter(n => n && n.type === PwNodeType.AudioOutStream)
    property var routedSerials: ({})
    onStreamNodesChanged: if (armed && !pinned) applySavedAppRoutes()
    function streamAppKey(n) {
        const p = (n && n.properties) || {};
        return O.normalizeAppKey(p["application.process.binary"] || p["application.name"] || n.name || "");
    }
    function applySavedAppRoutes() {
        if (!armed || pinned || !store.appRoutes || !Object.keys(store.appRoutes).length) return;
        const nextRouted = Object.assign({}, routedSerials);
        for (const st of streamNodes) {
            const p = st.properties || {};
            const serial = String(p["object.serial"] || "");
            if (!serial) continue;
            const target = O.appRouteFor(store, streamAppKey(st));
            if (!target || !dev(target)) continue;
            if (nextRouted[serial] === target) continue;
            nextRouted[serial] = target;
            Quickshell.execDetached(["pactl", "move-sink-input", serial, target]);
        }
        routedSerials = nextRouted;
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
        if (args[0] === "eq") jobs = jobs.filter(j => j.args[0] !== "eq" || j.args[1] !== args[1]);
        if (args[0] === "start" && (runner.job?.args[0] === "start" || jobs.some(j => j.args[0] === "start"))) return;
        jobs = jobs.concat([{ args: args, then: then || null }]);
        if (!runner.running) next();
    }
    function next() {
        if (!jobs.length || runner.job || runner.running) return;
        runner.job = jobs[0];
        jobs = jobs.slice(1);
        runner.command = ["setpriv", "--pdeathsig", "KILL", "--", Paths.bin + "/kuwai-sound"].concat(runner.job.args);
        runner.running = true;
    }
    Process {
        id: runner
        property var job: null
        stdout: StdioCollector { id: out }
        onExited: {
            const j = runner.job;
            if (j && j.args[0] === "status") {
                try { const r = JSON.parse(out.text); if (r && typeof r === "object") { root.report = r; root.reportLoaded = true; } } catch (e) {}
            }
            try { if (j && j.then) j.then(); }
            finally { runner.job = null; Qt.callLater(root.next); }
        }
    }
    Timer { running: runner.running; interval: 30000; onTriggered: if (runner.running) runner.signal(9) }
    function refresh(then) {
        const last = jobs[jobs.length - 1];
        if (last?.args[0] === "status") {
            if (then) last.callbacks.push(then);
            return;
        }
        const callbacks = then ? [then] : [];
        const job = { args: ["status"], callbacks, then: () => { for (const f of callbacks) f(); } };
        if (pinned) return;
        jobs = jobs.concat([job]);
        next();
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
            const current = root.liveDefault;
            root.inUse = O.isEffects(current) ? (AudioRoute.target?.name || "") : O.validName(current) ? current : "";
            root.playing = root.inUse;
            root.armed = true;
            root.anchor();
        });
    }

    TickListener { every: "minute"; running: root.armed || root.pinned; onTriggered: root.now = Date.now() }

    IpcHandler {
        target: "outputs"
        function state(): string { return JSON.stringify({ playing: root.playing, inUse: root.inUse, configured: root.configured, rows: root.rows, route: root.route }); }
    }
}
