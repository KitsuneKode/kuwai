// Glass HUD for brightness, volume and microphone (ported from
// ~/.config/quickshell/glass-osd, now one module of kuwai).
//
// Brightness arrives as events from bin/kuwai-brightness (`watch --part
// osd`), so the HUD shows the requested value on the screen being changed
// before the slow DDC/CI write finishes. Volume and mic are read straight
// from PipeWire, so any change (keys, Waybar scroll, pavucontrol) shows up,
// and the output device is named and drawn by type: earbuds, headphones,
// speaker, display, laptop, with Bluetooth battery when BlueZ reports it.
//
// Motion: critically damped, no overshoot (nothing here is flicked). The
// card drops out from under the bar and leaves back up the same path; the
// level fill chases its target so held keys glide instead of stepping; a
// brightness key pressed at 0/100 stretches the track like a rubber band.
//
// It is also a control: while the pointer rests on it, it stays. Scroll or
// drag the track to set the level, click the glyph to mute (or the mic, or
// Do Not Disturb), click anywhere else to open the full page in the center
// (Sound: outputs, inputs, the microphone; Controls for brightness).
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Hyprland
import Quickshell.Services.Pipewire
import Quickshell.Bluetooth
import qs.config
import qs.components.ui
import qs.components
import qs.services
import "state.mjs" as OsdState
import "../island/panelSwipe.mjs" as PanelSwipe
import "../../services/outputs.mjs" as O
import "../../services/volumeCurve.mjs" as Vol

Scope {
    id: root

    // ── What the card is showing ─────────────────────────────────────────
    property string glyph: ""
    property string title: ""
    property string subtitle: ""
    property string artImage: ""          // the device's photo (DeviceArt), in place of the glyph
    property real accessoryLevel: -1
    property string linkGlyph: ""         // how it's attached: Bluetooth or USB
    property real level: 0                // 0..1
    property string valueText: ""
    property bool muted: false
    property bool showTrack: true
    property string kind: ""              // volume | mic | brightness | dnd
    property string output: ""            // the brightness event's output

    // ── Brightness: event stream from the controller ─────────────────────
    // The shell holds the controller's socket itself (it was a Python relay,
    // `kuwai-brightness watch --part osd`, 13 MB for the shell's life):
    // `kuwai-brightness socket` checks the private directory, starts the
    // controller if needed and says where its socket is; then one line asks
    // for the HUD's events and each event is a line. Held for good: with no
    // HUD subscribed the controller falls back to a notification.
    property string brightnessSock: ""
    property int feedBackoffMs: 250
    function scheduleFeedRestart() {
        if (feedRestart.running) return;
        feedRestart.interval = feedBackoffMs;
        feedBackoffMs = Math.min(2000, feedBackoffMs * 2);
        feedRestart.start();
    }
    Process {
        id: brightnessFind
        running: true
        command: [Paths.bin + "/kuwai-brightness", "socket"]
        stdout: StdioCollector {
            onStreamFinished: {
                const p = text.trim();
                if (!p.startsWith("/")) return;
                root.brightnessSock = p;
                brightnessFeed.connected = true;
            }
        }
        onExited: code => { if (code !== 0) root.scheduleFeedRestart(); }
    }
    Socket {
        id: brightnessFeed
        path: root.brightnessSock
        onConnectedChanged: {
            if (connected) { root.feedBackoffMs = 250; write('{"action":"watch","part":"osd"}\n'); flush(); }
            else root.scheduleFeedRestart();
        }
        onError: root.scheduleFeedRestart()
        parser: SplitParser {
            onRead: line => {
                let ev;
                try { ev = JSON.parse(line); } catch (e) { return; }
                if (ev.kind === "brightness") root.showBrightness(ev);
            }
        }
    }
    Timer { id: feedRestart; interval: 250; onTriggered: if (!brightnessFeed.connected && !brightnessFind.running) brightnessFind.running = true }

    function brightnessGlyph(v) {
        return OsdState.brightnessGlyph(v);
    }

    // The center's Sound / Display tab is the control itself: no HUD on top.
    function quietFor(tab) { return Notifs.centerOpen && Notifs.centerTab === tab; }

    function showBrightness(ev) {
        if (Saver.locked || quietFor("controls")) return;
        const v = ev.value;
        kind = "brightness";
        output = ev.output || "";
        glyph = brightnessGlyph(v);
        title = ev.label;
        accessoryLevel = -1; linkGlyph = "";
        muted = false;
        if (ev.error || v === null) {
            showTrack = false;
            subtitle = ev.error || "Brightness unavailable";
        } else {
            showTrack = true;
            subtitle = "";
            level = v / 100;
            valueText = String(v);
            if (ev.limit) hud.stretch(v >= 100 ? 1 : -1);
        }
        hud.present(ev.output, 0, true);
    }

    // ── Volume / mic: PipeWire ───────────────────────────────────────────
    readonly property var sink: PwState.defaultSink
    readonly property var source: PwState.defaultSource
    // The device that plays (AudioRoute): the DAC behind EasyEffects, not
    // "Easy Effects Sink". Volume is still the default's (the keys change it).
    readonly property var outNode: AudioRoute.output
    PwObjectTracker { objects: [root.sink, root.source, root.outNode].filter(n => n) }

    // Ignore the burst of property changes while PipeWire binds at startup,
    // and right after the default sink switches (handled as "connected").
    property bool armed: false
    property bool keysArmed: false
    property string lastSinkName: ""
    readonly property bool sinkReadyNow: !!sink && !!sink.ready && !!sink.audio
    onSinkReadyNowChanged: if (sinkReadyNow && !keysArmed) keysArmDelay.restart()
    Timer { id: keysArmDelay; running: Pipewire.ready && !root.keysArmed; interval: 400; onTriggered: root.keysArmed = true }
    Timer { running: Pipewire.ready; interval: 3000; onTriggered: { root.keysArmed = true; root.armed = true; root.remember(); } }
    property real sinkSwitchedAt: 0

    readonly property bool sourceNeedsFallback: !!source && !source.audio
    readonly property bool sinkNeedsFallback: !!sink && !sink.audio
    property bool fallbackMicMuted: false
    property real fallbackMicVol: 1
    property bool fallbackMicReady: false
    property bool fallbackSinkMuted: false
    property real fallbackSinkVol: 0.5
    property bool fallbackSinkReady: false
    onSourceNeedsFallbackChanged: {
        fallbackMicReady = false;
        if (sourceNeedsFallback) srcPoll.restart();
    }
    onSinkNeedsFallbackChanged: {
        fallbackSinkReady = false;
        if (sinkNeedsFallback) sinkPoll.restart();
    }
    Timer { id: srcPoll; interval: 40; onTriggered: if (root.sourceNeedsFallback && !srcRead.running) srcRead.running = true }
    Timer { id: sinkPoll; interval: 40; onTriggered: if (root.sinkNeedsFallback && !sinkRead.running) sinkRead.running = true }
    Process {
        id: srcRead
        command: ["wpctl", "get-volume", "@DEFAULT_AUDIO_SOURCE@"]
        stdout: StdioCollector {
            onStreamFinished: {
                const r = OsdState.parseWpctlVolume(text);
                if (!r) return;
                root.fallbackMicVol = r.volume;
                root.fallbackMicMuted = r.muted;
                root.fallbackMicReady = true;
            }
        }
    }
    Process {
        id: sinkRead
        command: ["wpctl", "get-volume", "@DEFAULT_AUDIO_SINK@"]
        stdout: StdioCollector {
            onStreamFinished: {
                const r = OsdState.parseWpctlVolume(text);
                if (!r) return;
                root.fallbackSinkVol = r.volume;
                root.fallbackSinkMuted = r.muted;
                root.fallbackSinkReady = true;
            }
        }
    }

    readonly property real sinkVolume: sink && sink.audio ? sink.audio.volume : (sinkNeedsFallback && fallbackSinkReady ? fallbackSinkVol : -1)
    readonly property bool sinkMuted: sink && sink.audio ? sink.audio.muted : (sinkNeedsFallback ? fallbackSinkMuted : false)
    readonly property bool micMuted: source && source.audio ? source.audio.muted : (sourceNeedsFallback ? fallbackMicMuted : false)
    readonly property real micVolume: source && source.audio ? source.audio.volume : fallbackMicVol

    // A device being unplugged drops to 0 just before it goes: wait a moment
    // on a fall to 0, and say nothing if the output changed meanwhile.
    onSinkVolumeChanged: {
        const d = OsdState.volumeDecision({ armed: root.keysArmed, sinkSwitchedAt: root.sinkSwitchedAt }, sinkVolume, Date.now());
        if (d === "holdZero") zeroHold.restart();
        else if (d === "show") showVolume(false);
    }
    Timer { id: zeroHold; interval: OsdState.ZERO_HOLD_MS; onTriggered: if (OsdState.shouldFireZeroHold({ armed: root.keysArmed, sinkSwitchedAt: root.sinkSwitchedAt }, root.sinkVolume, Date.now())) root.showVolume(false) }
    onSinkMutedChanged: if (OsdState.shouldShowMute({ armed: root.keysArmed, sinkSwitchedAt: root.sinkSwitchedAt }, Date.now()) && (!sinkNeedsFallback || fallbackSinkReady)) showVolume(false)
    onMicMutedChanged: if (keysArmed && (!sourceNeedsFallback || fallbackMicReady)) showMic()
    onSinkChanged: {
        const name = sink ? (sink.name || "") : "";
        if (name !== lastSinkName) {
            lastSinkName = name;
            sinkSwitchedAt = Date.now();
        }
    }
    // The sound moved to another device: the default changed, or EasyEffects
    // was pointed at the other DAC. The default changing to EasyEffects in
    // front of the same DAC is no move.
    readonly property string outName: outNode ? outNode.name : ""
    onOutNameChanged: {
        if (!outName) return;
        sinkSwitchedAt = Date.now();
        leftOut = lastOut;
        if (armed) { sinkTries = 0; sinkConnected.restart(); }
    }
    // The output sound was on, and the one it just left: if that was wired
    // gear and its node is gone, it was unplugged (not just switched away).
    property var lastOut: null        // { name, key, title, glyph, image, wired }
    property var leftOut: null
    function remember() {
        if (!outNode || !sink || !sink.audio) return;
        lastOut = outInfo(outNode);
        Moments.output = lastOut;
    }
    function outInfo(node) {
        const props = node.properties || {};
        const dev = bluetoothDevice(props);
        const bt = props["device.api"] === "bluez5" || !!props["api.bluez5.address"];
        const kind = O.kindOf(props, node.name);
        const rawLabel = (dev && dev.name) || props["device.description"] || node.description || "";
        const art = DeviceArt.lookup(rawLabel) || DeviceArt.lookup(props["device.description"] || "");
        const rec = Outputs.store && Outputs.store.devices ? Outputs.store.devices[node.name] : null;
        const jack = (((Outputs.report || {}).sinks || {})[node.name] || {}).route === "Headphones";
        const form = O.deviceType({
            kind: kind, names: [rawLabel, props["node.nick"] || node.nickname || "", props["device.description"] || ""],
            art: art && art.kind ? art.kind : "", jack: jack,
            said: rec ? rec.worn || "" : "", form: rec ? rec.form || "" : "",
            formFactor: String(props["device.form-factor"] || ""), icon: dev ? String(dev.icon || "") : ""
        });
        return { name: node.name, key: rawLabel.toLowerCase(), title: art ? art.label : sinkLabel(kind, props, dev, node),
                 glyph: O.deviceIcon(form), image: art ? art.image : "",
                 wired: !bt && (kind === "usb" || props["device.bus"] === "usb" || !!art), bt: bt };
    }
    function unplugged(o) {
        return OsdState.isUnplugged(o, outNode ? outNode.name : "", PwState.nodes.filter(n => n).map(n => n.name));
    }
    // Wait for the new node to bind its properties before naming it. A
    // device just plugged in (a DAC) is a new node and can take a few
    // seconds; one already known is ready at the first look.
    property int sinkTries: 0
    Timer {
        id: sinkConnected
        interval: 350; repeat: true
        onTriggered: {
            if (root.sink && root.sink.ready && root.sink.audio && root.outNode && root.outNode.ready) {
                stop();
                if (Outputs.quiet()) { root.leftOut = null; root.remember(); return; }
                const now = Date.now();
                root.sinkSwitchedAt = now;
                const o = root.outInfo(root.outNode);
                const res = OsdState.resolveOutputSwitch({
                    bar: Settings.bar,
                    leftOut: root.leftOut,
                    currentOut: o,
                    currentOutName: root.outNode.name,
                    nodeNames: PwState.nodes.filter(n => n).map(n => n.name),
                    firstSeen: root.firstSeen,
                    now: now,
                    quietSound: root.quietFor("sound")
                });
                if (res.notifyGone) Moments.wiredGone(root.leftOut);
                root.leftOut = null;
                if (res.action === "inputCard")
                    Moments.inputCard({ key: o.key, glyph: o.glyph, image: o.image, title: o.title, link: "usb", gone: false, detail: "Sound is on it" });
                else root.showVolume(true);
            }
            else if (++root.sinkTries > OsdState.MAX_SINK_TRIES) stop();
        }
    }

    // When each device's node first appeared: one that just did was plugged
    // in (or connected); one that's been there was chosen in Sound.
    property var firstSeen: ({})
    // Bound, so their kind and properties are known (a dozen nodes; streams aren't).
    PwObjectTracker { objects: PwState.nodes.filter(n => n && !n.isStream) }
    readonly property var deviceNodes: PwState.nodes.filter(n => n && !n.isStream && n.audio).map(n => n.name)
    onDeviceNodesChanged: firstSeen = OsdState.updateFirstSeen(firstSeen, deviceNodes, armed, Date.now())
    function fresh(name) { return OsdState.isFreshNode(firstSeen, name, Date.now()); }

    // ── Inputs: a USB microphone (the Boya) plugged in or out, or the
    // input chosen in Sound. Bluetooth headsets' mics come with their card.
    readonly property var externalIns: PwState.nodes.filter(n => n && !n.isStream && /^Audio\/Source/.test((n.properties || {})["media.class"] || "")
                                                                     && (n.properties || {})["device.bus"] === "usb")
    property var knownIns: []         // [{ name, key, title, image }]
    onExternalInsChanged: insSettle.restart()
    Timer { id: insSettle; interval: 500; onTriggered: root.diffIns() }
    property real insChangedAt: 0
    // The built-in card's input is whatever is on its port: with something in
    // the 3.5 mm jack (the Boya) that's the jack, and the card ("Built-in
    // Audio Analog Stereo") is not what you're talking into.
    readonly property string jackIn: {
        const j = jackPorts || {};
        if (j["analog-input-mic"] === "available") return Settings.jackMicName || "Jack microphone";
        if (Object.keys(j).some(k => /^analog-input-(headset|headphone)-mic/.test(k) && j[k] === "available")) return "Headset microphone";
        return "";
    }
    function onJack(n) {
        const p = (n && n.properties) || {};
        return jackIn !== "" && (p["device.bus"] === "pci" || p["device.form-factor"] === "internal") && !/hdmi|displayport/i.test(n.name || "");
    }
    function inTitle(n) {
        if (n && n.name === "easyeffects_source") {
            const hw = PwState.nodes.find(x => x && !x.isStream && x.name !== "easyeffects_source" && x.name !== "kuwai_dictation_mic"
                && /^Audio\/Source/.test((x.properties || {})["media.class"] || ""));
            if (hw) return inTitle(hw);
            return { raw: "Microphone", title: "Microphone", image: "", jack: false, hasArt: false };
        }
        const p = n.properties || {};
        if (onJack(n)) {
            const jart = DeviceArt.lookup(jackIn);
            return { raw: jackIn, title: jart ? jart.label : jackIn, image: jart ? jart.image : "", jack: true, hasArt: !!jart };
        }
        const raw = p["device.description"] || n.description || n.nickname || n.name || "Microphone";
        const art = DeviceArt.lookup(raw);
        const internal = p["device.form-factor"] === "internal" || p["device.bus"] === "pci";
        if (!art && internal) return { raw: raw, title: "Built-in Microphone", image: "", hasArt: false };
        return { raw: raw, title: art ? art.label : O.cleanMicName(raw, { internal: internal }),
                 image: art ? art.image : "", hasArt: !!art };
    }
    readonly property string micGlyph: "microphone"
    readonly property string externalMicGlyph: "microphone"
    function diffIns() {
        const current = externalIns.map(n => { const t = inTitle(n); return { name: n.name, key: t.raw.toLowerCase(), title: t.title, image: t.image }; });
        const diff = OsdState.diffExternalInputs(knownIns, current, {
            armed: armed,
            bar: Settings.bar,
            now: Date.now(),
            prevChangedAt: insChangedAt,
            externalMicGlyph: externalMicGlyph
        });
        knownIns = diff.knownIns;
        insChangedAt = diff.insChangedAt;
        for (let i = 0; i < diff.baselineKeys.length; i++) Moments.noteDevice(diff.baselineKeys[i], true);
        if (diff.pendingCard) {
            inCard.pending = diff.pendingCard;
            inCard.restart();
        }
    }
    // A moment later: the default input has followed (or not), say which it is.
    Timer {
        id: inCard
        property var pending: null
        interval: 700
        onTriggered: {
            const c = pending; pending = null;
            if (!c) return;
            const src = root.source;
            const resolved = OsdState.resolveInputCard(c, src ? root.inTitle(src) : null);
            if (resolved) Moments.inputCard(resolved);
        }
    }
    // Picked in the center's Sound tab: the list shows it while it's open, so
    // nothing is said then. When it closes, if the output or input you
    // left with isn't the one you came in with, the card says which it is now.
    readonly property bool soundOpen: quietFor("sound")
    property string soundOutWas: ""
    property string soundInWas: ""
    onSoundOpenChanged: {
        if (soundOpen) { soundOutWas = outName; soundInWas = source ? source.name : ""; return; }
        const act = OsdState.resolveSoundClose({
            armed: armed,
            outName: outName,
            soundOutWas: soundOutWas,
            sourceName: source ? source.name : "",
            soundInWas: soundInWas
        });
        if (act === "showVolume") showVolume(true);
        else if (act === "inSwitch") inSwitch.restart();
    }
    // Chosen in Sound (not plugged in or out): which input it is now.
    property string inWas: ""
    onSourceChanged: { if (!armed && source) inWas = source.name; else if (armed && Settings.bar === "island") inSwitch.restart(); }
    Timer {
        id: inSwitch
        interval: 900
        onTriggered: {
            const src = root.source;
            if (!OsdState.shouldAnnounceInputSwitch({
                sourceName: src ? src.name : "",
                inWas: root.inWas,
                now: Date.now(),
                insChangedAt: root.insChangedAt,
                quietSound: root.quietFor("sound")
            })) return;
            root.inWas = src.name;
            const t = root.inTitle(src);
            const ext = (src.properties || {})["device.bus"] === "usb";
            Moments.inputCard({ key: t.raw.toLowerCase(), glyph: ext || t.jack ? root.externalMicGlyph : root.micGlyph, image: t.image,
                                title: t.title, link: ext ? "usb" : t.jack ? "jack" : "", gone: false, quiet: true, detail: "" });
        }
    }

    // Once per login, after hello: a named or external default mic (DeviceArt, USB, Bluetooth)
    // gets the same device card as a wired connect. A plain built-in mic stays quiet.
    property bool loginMicShown: false
    Timer {
        id: loginMic
        interval: 6400
        repeat: false
        running: !root.loginMicShown && root.armed && Moments.freshLogin && Settings.bar === "island"
        onTriggered: {
            root.loginMicShown = true;
            const src = root.source;
            if (!src) return;
            const t = root.inTitle(src);
            const p = src.properties || {};
            const bus = p["device.bus"] || "";
            const raw = t.raw || "";
            const named = !!t.hasArt || /headset|iem/i.test(raw);
            const ext = bus === "usb" || bus === "bluetooth";
            const jack = !!t.jack || /plugged/i.test(raw) || /plugged/i.test(p["port.name"] || "") || /plugged/i.test(src.description || "");
            if (!named && !ext && !jack) return;
            Moments.inputCard({ key: raw.toLowerCase(), glyph: ext ? root.externalMicGlyph : root.micGlyph, image: t.image,
                                title: t.title, link: ext ? bus : (jack ? "jack" : ""), gone: false, quiet: false, detail: "Microphone" });
        }
    }

    // ── The 3.5 mm jack: a mic (the Boya) or headphones plugged in or out.
    // Not a new device, a port on the built-in card becoming available, so
    // the node lists never changed and nothing was said. pactl tells us when
    // the card changes; then the ports' availability is compared.
    property var jackPorts: null        // { "analog-input-mic": "available", … }
    Process {
        id: cardWatch
        property bool resting: false
        running: !Saver.screensOff && !resting
        command: ["setpriv", "--pdeathsig", "KILL", "--", "pactl", "subscribe"]
        stdout: SplitParser {
            onRead: line => {
                if (/ on card #/.test(line)) jackCheck.restart();
                else if (root.sourceNeedsFallback && /^Event 'change' on source #/.test(line)) srcPoll.restart();
                else if (root.sinkNeedsFallback && /^Event 'change' on sink #/.test(line)) sinkPoll.restart();
            }
        }
        onExited: if (!Saver.screensOff) { resting = true; cardRetry.restart(); }
    }
    Connections {
        target: Saver
        function onScreensOffChanged() {
            if (Saver.screensOff) { cardRetry.stop(); cardWatch.resting = false; }
            else jackCheck.restart();
        }
    }
    Timer { id: cardRetry; interval: 5000; onTriggered: cardWatch.resting = false }
    // A change while the list is being read is read again after: unplugging
    // and plugging back in quickly was one read, the second change lost.
    property bool jackAgain: false
    Timer { id: jackCheck; interval: 400; onTriggered: { if (jackList.running) root.jackAgain = true; else jackList.running = true; } }
    Process {
        id: jackList
        running: true
        command: ["pactl", "-f", "json", "list", "cards"]
        stdout: StdioCollector {
            onStreamFinished: {
                let ports = {};
                try {
                    for (const c of JSON.parse(text))
                        for (const [k, v] of Object.entries(c.ports || {}))
                            if (/^analog-(input-(mic|headset-mic|headphone-mic)|output-headphones)/.test(k)) ports[k] = v.availability;
                } catch (e) { return; }
                const before = root.jackPorts;
                root.jackPorts = ports;
                if (root.jackAgain) { root.jackAgain = false; jackCheck.restart(); }
                if (!before || !root.armed) {
                    Moments.noteDevice("jack:mic", ports["analog-input-mic"] === "available");
                    Moments.noteDevice("jack:headphones", ports["analog-output-headphones"] === "available");
                    return;
                }
                if (Settings.bar !== "island") return;
                // One plug, one card. The combo jack can't tell a mic from
                // headphones, so a plug lights its mic and headphone ports
                // together: that said "Wired headphones" and then "Boya".
                // A mic among the changes is the device (it's named, the
                // headphone port is the jack's guess); headphones alone are
                // headphones.
                const changed = Object.keys(ports).filter(k => before[k] !== undefined
                    && (before[k] === "available") !== (ports[k] === "available"));
                if (!changed.length) return;
                const k = changed.find(x => /input/.test(x)) || changed[0];
                const now = ports[k] === "available";
                const mic = /input/.test(k);
                const headset = /headset|headphone-mic/.test(k);
                Moments.inputCard({ key: "jack:" + (mic ? "mic" : "headphones"), glyph: mic ? root.externalMicGlyph : root.typeGlyph.headphones, image: "",
                                    title: mic ? (headset ? "Headset" : (Settings.jackMicName || "Jack microphone")) : "Wired headphones",
                                    link: "jack", gone: !now, detail: mic ? (now ? "Microphone" : "") : "" });
            }
        }
    }

    // ── USB outputs (a DAC) plugged in or out while sound stays where it is;
    // one that takes the sound is told by onSinkChanged.
    readonly property var externalOuts: PwState.nodes.filter(n => n && !n.isStream && /^Audio\/Sink/.test((n.properties || {})["media.class"] || "")
                                                                      && (n.properties || {})["device.bus"] === "usb")
    property var knownOuts: []
    onExternalOutsChanged: outsSettle.restart()
    Timer { id: outsSettle; interval: 500; onTriggered: root.diffOuts() }
    function diffOuts() {
        const now = externalOuts.map(n => outInfo(n));
        const added = now.filter(x => !knownOuts.some(k => k.name === x.name));
        const gone = knownOuts.filter(k => !now.some(x => x.name === k.name));
        knownOuts = now;
        if (!armed) { for (const x of now) Moments.noteDevice(x.key, true); return; }
        if (Settings.bar !== "island" || (!added.length && !gone.length)) return;
        outCard.pending = added.length ? Object.assign({}, added[added.length - 1], { gone: false })
                                       : Object.assign({}, gone[gone.length - 1], { gone: true });
        outCard.restart();
    }
    Timer {
        id: outCard
        property var pending: null
        interval: 1500
        onTriggered: {
            const c = pending; pending = null;
            if (!c || !root.outNode || root.outNode.name === c.name || (root.lastOut && root.lastOut.name === c.name) || Outputs.speaking()) return;
            const on = root.lastOut ? Moments.short(root.lastOut.title) : "";
            Moments.inputCard({ key: c.key, glyph: c.glyph, image: c.image, title: c.title, link: "usb", gone: c.gone,
                                detail: on ? (c.gone ? "Sound on " : "Sound stays on ") + on : "" });
        }
    }

    function bluetoothDevice(props) {
        const addr = (props["api.bluez5.address"] || "").toUpperCase();
        if (!addr) return null;
        return Bluetooth.devices.values.find(d => d.address.toUpperCase() === addr) || null;
    }

    // BlueZ reports a generic class for most audio gear (both a Sony earbud
    // and a JBL-style speaker say "audio-headset"), so the name decides first.
    function deviceType(label, props, bt, btIcon) {
        const p = props || {};
        return O.deviceType({
            kind: bt ? "bluetooth" : O.kindOf(p, ""),
            names: [label, p["node.nick"] || ""],
            formFactor: String(p["device.form-factor"] || ""),
            icon: String(btIcon || "")
        });
    }

    readonly property var typeGlyph: O.DEVICE_ICONS

    // lastIpcObject (which carries the model) is only filled after a refresh.
    Component.onCompleted: {
        Hyprland.refreshMonitors();
        if (sourceNeedsFallback) srcPoll.restart();
        if (sinkNeedsFallback) sinkPoll.restart();
    }

    function externalMonitorName() {
        const ext = Hyprland.monitors.values.filter(m => !/^(eDP|LVDS|DSI)-/.test(m.name));
        if (ext.length !== 1) return "";
        const o = ext[0].lastIpcObject || {};
        return o.model || "";
    }

    function sinkLabel(kind, props, dev, node) {
        const n = node || outNode || sink;
        if (dev && dev.name) return dev.name;
        const jack = n && (((Outputs.report || {}).sinks || {})[n.name] || {}).route === "Headphones";
        const raw = (props && props["device.description"]) || (n ? n.description || n.nickname || n.name : "") || "Output";
        const nick = (props && props["node.nick"]) || (n ? n.nickname || "" : "");
        return O.cleanDeviceName(raw, { kind: kind === "display" ? "hdmi" : kind === "laptop" ? "builtin" : kind, jack: jack, nick: nick, monitor: externalMonitorName() });
    }

    // At login the island asks what's playing sound (Moments).
    Connections {
        target: Moments
        function onAskOutput() { root.showVolume(true, true); }
    }
    function showVolume(connected, boot) {
        if (!sink || (!sink.audio && !fallbackSinkReady) || (quietFor("sound") && !boot)) return;
        const out = outNode || sink;
        const props = out.properties || {};
        const dev = bluetoothDevice(props);
        const bt = props["device.api"] === "bluez5" || !!props["api.bluez5.address"];
        const outKind = O.kindOf(props, out.name);
        const rawLabel = (dev && dev.name) || props["device.description"] || out.description || "";
        const art = DeviceArt.lookup(rawLabel) || DeviceArt.lookup(props["device.description"] || "");
        const rec = Outputs.store && Outputs.store.devices ? Outputs.store.devices[out.name] : null;
        const jack = (((Outputs.report || {}).sinks || {})[out.name] || {}).route === "Headphones";
        const form = O.deviceType({
            kind: outKind, names: [rawLabel, props["node.nick"] || out.nickname || "", props["device.description"] || ""],
            art: art && art.kind ? art.kind : "", jack: jack,
            said: rec ? rec.worn || "" : "", form: rec ? rec.form || "" : "",
            formFactor: String(props["device.form-factor"] || ""), icon: dev ? String(dev.icon || "") : ""
        });
        const iconName = O.deviceIcon(form);
        const v = Math.round(sinkVolume * 100);

        const wired = !bt && (outKind === "usb" || !!art);
        const live = bt || wired;
        if (connected || !lastOut || lastOut.name !== out.name) remember();
        if (connected && Settings.bar === "island") {
            if (boot && !live) return;
            Moments.outputSwitched({
                key: rawLabel.toLowerCase(), glyph: iconName, image: art ? art.image : "",
                title: art ? art.label : sinkLabel(outKind, props, dev, out), via: art ? art.via : "", note: Outputs.routeNote(out.name),
                battery: dev && dev.batteryAvailable ? dev.battery : -1, live: live, boot: !!boot,
                link: bt ? "bluetooth" : wired ? "usb" : "", fresh: !!boot || fresh(out.name),
                level: live ? Math.min(1, v / 100) : -1, muted: sinkMuted
            });
            return;
        }
        if (boot || Saver.locked) return;
        kind = "volume";
        title = art ? art.label : sinkLabel(outKind, props, dev, out);
        muted = sinkMuted;
        glyph = muted ? "speaker-none" : iconName;
        artImage = art && !muted ? art.image : "";
        linkGlyph = bt ? "bluetooth" : wired ? "usb" : "";
        accessoryLevel = dev && dev.batteryAvailable ? dev.battery : -1;
        showTrack = !connected;
        subtitle = connected ? (art && art.via ? "Connected via " + art.via : "Connected") : "";
        level = Math.min(1, v / 100);
        valueText = muted ? "Muted" : String(v);
        hud.present(focusedScreenName());
    }

    function showMic() {
        if (Saver.locked || quietFor("sound")) return;
        kind = "mic";
        // Which mic: "Boya Off", not "Microphone Off" (or the card's name).
        const t = source ? inTitle(source) : null;
        const name = t ? t.title : "Microphone";
        title = micMuted ? name + " Off" : name;
        const ext = !!source && ((source.properties || {})["device.bus"] === "usb" || !!t.jack);
        glyph = ext ? (micMuted ? "microphone-slash" : externalMicGlyph) : (micMuted ? "microphone-slash" : micGlyph);
        muted = micMuted;
        accessoryLevel = -1; linkGlyph = ext ? "usb" : "";
        // On: its input level, adjustable like volume. Off: say so.
        showTrack = !micMuted && !!source && (!!source.audio || fallbackMicReady);
        subtitle = micMuted ? "Click to turn on" : "";
        if (showTrack) {
            level = Math.min(1, micVolume);
            valueText = String(Math.round(micVolume * 100));
        }
        hud.present(focusedScreenName());
    }

    // Do Not Disturb toggled from a shortcut: say so (not while the center is
    // open; its own button shows the state).
    Connections {
        target: Notifs
        function onDndChanged() {
            // With the island as the bar, the island says it (services/Moments).
            if (Notifs.loaded && root.armed && !Notifs.centerOpen && Settings.bar !== "island") root.showDnd();
        }
    }
    function showDnd() {
        if (Saver.locked) return;
        kind = "dnd";
        title = Notifs.muted ? "Do Not Disturb" : "Notifications On";
        glyph = Notifs.muted ? "moon-stars" : "bell";
        muted = false;
        accessoryLevel = -1; linkGlyph = "";
        showTrack = false;
        subtitle = Notifs.muted
            ? (Notifs.dndMute && !Notifs.dnd ? "Sharing · critical only" : "Critical only")
            : "All alerts";
        hud.present(focusedScreenName());
    }

    function focusedScreenName() {
        return Screens.focusedName;
    }

    // ── Using it ─────────────────────────────────────────────────────────
    // Set the level the card shows (0–1) on whatever it is showing.
    function setLevel(f) {
        f = Math.max(0, Math.min(1, f));
        if (kind === "volume") {
            const capped = Outputs.clampVolume(outName, f);
            if (sink && sink.audio) {
                sink.audio.volume = capped;
                if (sink.audio.muted && capped > 0) sink.audio.muted = false;
            } else if (sinkNeedsFallback) {
                Quickshell.execDetached(["wpctl", "set-volume", "-l", "1.0", "@DEFAULT_AUDIO_SINK@", capped.toFixed(2)]);
            }
        } else if (kind === "mic" && source && source.audio) {
            source.audio.volume = f;
            level = f;
            valueText = String(Math.round(f * 100));
        } else if (kind === "mic" && sourceNeedsFallback) {
            Quickshell.execDetached(["wpctl", "set-volume", "@DEFAULT_AUDIO_SOURCE@", f.toFixed(2)]);
            level = f;
            valueText = String(Math.round(f * 100));
        } else if (kind === "brightness" && output) {
            const v = Math.max(1, Math.round(f * 100));
            Display.setBrightness(output, v);
            level = v / 100;
            valueText = String(v);
            glyph = brightnessGlyph(v);
        }
    }
    function nudge(steps) {
        if (!showTrack) return;
        if (kind === "volume") {
            const stepped = Vol.stepVolume(level, steps, { limit: Outputs.limitFor(outName), fine: true, muted: muted });
            setLevel(stepped.volume);
            return;
        }
        setLevel(level + steps * (kind === "brightness" ? 0.05 : 0.02));
    }
    function toggleMute() {
        if (kind === "volume" && sink && sink.audio) sink.audio.muted = !sink.audio.muted;
        else if (kind === "volume" && sinkNeedsFallback) Quickshell.execDetached(["wpctl", "set-mute", "@DEFAULT_AUDIO_SINK@", "toggle"]);
        else if (kind === "mic" && source && source.audio) source.audio.muted = !source.audio.muted;
        else if (kind === "mic" && sourceNeedsFallback) Quickshell.execDetached(["wpctl", "set-mute", "@DEFAULT_AUDIO_SOURCE@", "toggle"]);
        else if (kind === "dnd") Notifs.toggleUserDnd();
    }
    function openPage() {
        hud.dismiss();
        Notifs.toggleCenter(kind === "brightness" ? "controls" : kind === "dnd" ? "notifications" : "sound", "pointer", hud.shownScreen ? hud.shownScreen.name : "");
    }

    // ── The HUD surface ──────────────────────────────────────────────────
    Connections {
        target: Saver
        function onLockedChanged() { if (Saver.locked && hud.mapped) hud.dismiss(); }
    }
    QtObject {
        id: hud
        property bool mapped: false
        property var shownScreen: Quickshell.screens[0]
        property int holdMs: 1600
        property int pendingStretch: 0

        function present(screenName, hold, explicit) {
            holdMs = hold || 1600;
            const win = hudLoader.item;
            const name = OsdState.hudScreen({ asked: screenName, shown: shownScreen ? shownScreen.name : "", showing: mapped && !(win && win.leaving),
                                              explicit: !!explicit, focused: Screens.focusedName, screens: Quickshell.screens.map(x => x.name) });
            const s = Quickshell.screens.find(x => x.name === name) || Screens.focused || Quickshell.screens[0];
            if (mapped && s !== shownScreen && win) win.resetForMove();
            shownScreen = s;
            mapped = true;
            if (hudLoader.item) hudLoader.item.showNow(holdMs);
        }

        function dismiss() {
            if (hudLoader.item) hudLoader.item.dismiss();
            else mapped = false;
        }

        function stretch(direction) {
            if (hudLoader.item) hudLoader.item.doStretch(direction);
            else pendingStretch = direction;
        }
    }

    LazyLoader {
        id: hudLoader
        active: root.keysArmed || root.armed || hud.mapped

        OsdWindow {
            osd: root
            hudState: hud
        }
    }
}
