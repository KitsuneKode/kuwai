// Brightness per monitor and night light, for the center's Display tab.
//
//   brightness   bin/kuwai-brightness: `status` (JSON of every output)
//                and `set N --output NAME`; the controller coalesces
//                requests and handles DDC/CI for external monitors
//   night light  Hyprland's hyprsunset over hyprctl: `hyprsunset temperature`
//                reads/sets the colour temperature, `identity` turns it off
//
// Polled only while the tab is visible; a set is applied optimistically so
// the slider never waits on a slow DDC write.
pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import qs.config
import "screenDim.mjs" as ScreenDim
import "displayRollback.mjs" as Rollback
import "screenPlace.mjs" as Place
import "displayPresets.mjs" as Presets

Singleton {
    id: root

    property bool watching: false
    readonly property string script: Paths.bin + "/kuwai-brightness"

    property var outputs: []                  // [{ name, value, internal, error }]
    property var outputNames: []
    property var outputMap: ({})
    property bool outputsRead: false
    property bool rescanning: false
    property int temperature: 6500            // K; 6500 = off (identity)
    readonly property bool nightOn: temperature < 6400
    property int nightWarmth: 4200            // what turning it on restores
    property var dimDraft: null
    readonly property bool dimOn: dimDraft ? dimDraft.on : Settings.screenDim
    readonly property int dimLevel: ScreenDim.clampLevel(dimDraft ? dimDraft.level : Settings.screenDimLevel)
    readonly property int gamma: ScreenDim.gammaOf(dimOn, dimLevel)
    readonly property string dimLabel: ScreenDim.heldLabel(dimHeld, dimOn, dimLevel)
    readonly property bool dimHeld: nightHeld
    property bool tempKnown: false
    property bool gammaPending: false
    onGammaChanged: {
        if (tempKnown) tempLater.restart();
        else gammaPending = true;
    }
    function setDim(v) {
        if (dimHeld) return;
        const want = ScreenDim.fromSlider(v);
        dimDraft = { on: want.on, level: want.on ? want.level : dimLevel };
        dimCommit.restart();
    }
    function toggleDim() {
        if (dimHeld) return;
        dimDraft = { on: !dimOn, level: dimLevel };
        dimCommit.restart();
    }
    Timer {
        id: dimCommit
        interval: Theme.durSlow
        onTriggered: {
            const d = root.dimDraft;
            if (!d) return;
            Settings.set("screenDimLevel", d.level);
            Settings.set("screenDim", d.on);
            root.dimDraft = null;
        }
    }

    onOutputsChanged: {
        const list = Array.isArray(outputs) ? outputs : [];
        const map = {};
        const names = [];
        for (const o of list) {
            if (!o || !o.name) continue;
            map[o.name] = o;
            names.push(o.name);
        }
        outputMap = map;
        if (names.length !== outputNames.length || names.some((n, i) => n !== outputNames[i]))
            outputNames = names;
    }

    function setBrightness(name, v) {
        v = Math.round(Math.max(1, Math.min(100, v)));
        outputs = outputs.map(o => o.name === name ? Object.assign({}, o, { value: v }) : o);
        pending[name] = v;
        sendLater.restart();
    }
    property var pending: ({})
    // Dragging fires many values; send the latest per output ~16 times a second.
    Timer {
        id: sendLater
        interval: 60
        onTriggered: {
            for (const name in root.pending)
                root.run([root.script, "set", String(root.pending[name]), "--output", name]);
            root.pending = {};
        }
    }

    function rescan() {
        if (rescanning) return;
        rescanning = true;
        rescanProc.running = true;
    }
    Process {
        id: rescanProc
        command: [root.script, "rescan"]
        onExited: { root.rescanning = false; root.outputsRead = true; }
        stdout: StdioCollector { onStreamFinished: root.readStatus(text) }
    }
    function readStatus(text) {
        let d;
        try { d = JSON.parse(text); } catch (e) { return; }
        const outs = d.outputs || {};
        root.outputs = Object.keys(outs).sort((a, b) => /^eDP/.test(a) ? 1 : /^eDP/.test(b) ? -1 : a.localeCompare(b))
            .map(n => ({
                name: n,
                value: root.pending[n] ?? (outs[n].pending ?? outs[n].value ?? 0),
                internal: /^(eDP|LVDS|DSI)-/.test(n),
                available: Number.isFinite(outs[n].value),
                error: outs[n].error || ""
            }));
    }

    function setTemperature(k) {
        if (nightHeld) return;
        k = Math.round(k / 100) * 100;
        temperature = k;
        if (k < 6400) nightWarmth = k;
        tempLater.restart();
    }
    Timer {
        id: tempLater
        interval: 60
        // Off: 6500 K first (identity alone keeps reporting the old warm value).
        onTriggered: {
            root.requestedAt = Date.now();
            if (warm.running) { root.warmGen++; warm.running = false; restart(); return; }
            root.warmGen++;
            warm.at = root.warmGen;
            warm.command = ScreenDim.argv({ temperature: root.temperature, on: root.dimOn, level: root.dimLevel, held: root.nightHeld });
            warm.running = true;
        }
    }
    property int warmGen: 0
    property real requestedAt: 0
    Process {
        id: warm
        property int at: 0
        onExited: code => { if (code !== 0 && warm.at === root.warmGen && root.nightOn) root.temperature = 6500; }
    }
    // The accurate preset holds Night Shift off; the switch says so instead.
    function toggleNight() { if (!nightHeld) setTemperature(nightOn ? 6500 : nightWarmth); }
    readonly property bool nightHeld: Presets.holdsLight(preset)

    // ── Display presets (kuwai.display in hypr/kuwai/display.lua) ────────
    // choice = what you picked; auto = what kuwai put on top of everyday
    // (an open colour app → accurate, unplugged → battery); preset = in effect.
    readonly property var presets: Presets.PRESETS
    readonly property var topPresets: Presets.topOptions(monitorList.some(m => m.internal) || outputs.some(o => o.internal))
    readonly property var creatorPresets: Presets.creatorOptions()
    readonly property bool creator: Presets.isCreator(preset)
    readonly property string profileNote: Presets.profileNote(screenConfigs, preset)
    function profileDetail(s) { return Presets.profileDetail(s, preset); }
    function pickTop(id) { setPreset(Presets.pickTop(id, requestedPreset || preset)); }
    property string choice: "everyday"
    property string auto: ""
    property string autoWhy: ""
    readonly property string preset: choice === "everyday" && auto !== "" ? auto : choice
    // A change shows in the notch for a moment (not the one read at start).
    property bool presetKnown: false
    onPresetChanged: {
        if (screenConfigsRead) screenReread.restart();
        if (!presetKnown) return;
        const automatic = auto !== "" && choice === "everyday";
        Moments.show({ kind: "display", glyph: "\u{f0379}", label: "Display",
                       value: presetInfo(preset).label + (automatic ? " · auto" : ""), ring: -1, tone: Theme.cyan }, 1800);
    }
    function presetInfo(id) { return Presets.info(id); }
    function setPreset(id) {
        if (!presets.some(p => p.id === id)) return;
        presetDeadline.stop();
        requestedPreset = id;
        presetError = "";
        if (presetApply.running) return;
        presetApply.goal = id;
        presetApply.command = ["timeout", "--kill-after=2", "10", "hyprctl", "eval", `kuwai.display("${id}")`];
        presetApply.running = true;
    }
    property string requestedPreset: ""
    property string presetError: ""
    Process {
        id: presetApply
        property string goal: ""
        onExited: (code, status) => {
            if (root.requestedPreset && root.requestedPreset !== goal) { Qt.callLater(() => root.setPreset(root.requestedPreset)); return; }
            if (code !== 0) { root.presetError = "Display change failed. Try again."; root.requestedPreset = ""; }
            else if (root.requestedPreset) { SessionState.reload(); presetDeadline.goal = goal; presetDeadline.restart(); }
        }
    }
    Timer {
        id: presetDeadline; interval: 5000
        property string goal: ""
        onTriggered: if (root.requestedPreset && root.requestedPreset === goal) { root.presetError = "Display change was not confirmed. Try again."; root.requestedPreset = ""; }
    }
    // Scrolling through presets: the label follows at once, but only the one
    // you stop on is applied (each apply is a reload, a rate change blanks).
    function cyclePreset(step) {
        presetDeadline.stop();
        const i = presets.findIndex(p => p.id === (requestedPreset || preset));
        requestedPreset = presets[(i + step + presets.length) % presets.length].id;
        commitLater.restart();
    }
    Timer {
        id: commitLater
        interval: 700
        onTriggered: root.setPreset(root.requestedPreset)
    }
    property bool hdrChoice: false
    readonly property bool hdrHeld: Presets.holdsLight(preset)
    readonly property bool hdrActive: hdrChoice && !hdrHeld
    property bool hdrPending: false
    property bool hdrRequested: false
    property string hdrError: ""
    property string hdrPreview: ""
    readonly property string previewScreen: hdrPreview.split("|")[2] || ""
    property real previewTime: Date.now()
    readonly property int hdrSeconds: Math.min(16, Math.max(0, Number(hdrPreview.split("|")[1] || 0) - Math.floor(previewTime / 1000)))
    TickListener { every: "second"; running: !!root.hdrPreview; triggeredOnStart: true; onTriggered: root.previewTime = Date.now() }
    function hdrDetail(config) {
        return Presets.hdrDetail(config.hdrSupport, hdrWire[config.name], config.hdr || previewScreen === config.name, hdrHeld);
    }
    function keepHdr() {
        const token = hdrPreview.split("|")[0];
        if (/^[0-9]+$/.test(token) && hdrSeconds > 0)
            run(["hyprctl", "eval", 'kuwai.display_hdr("keep","' + token + '")']);
    }
    function setHdr(on, screen) {
        if (hdrHeld) return;
        const want = !!on;
        hdrDeadline.stop();
        hdrRequested = want;
        hdrPending = true;
        hdrError = "";
        if (hdrApply.running) return;
        hdrApply.goal = want;
        const target = screen && /^[A-Za-z0-9_.-]+$/.test(screen) ? ',"' + screen + '"' : "";
        if (screen && !target) { hdrPending = false; hdrError = "Unknown display."; return; }
        hdrApply.command = ["timeout", "--kill-after=2", "10", "hyprctl", "eval", `kuwai.display_hdr("${want ? "on" : "off"}"${target})`];
        hdrApply.running = true;
    }
    Process {
        id: hdrApply
        property bool goal: false
        onExited: (code, status) => {
            if (root.hdrPending && root.hdrRequested !== goal) { Qt.callLater(() => root.setHdr(root.hdrRequested)); return; }
            if (code !== 0) { root.hdrError = "HDR change failed. Try again."; root.hdrPending = false; }
            else if (root.hdrPending) {
                SessionState.reload();
                hdrDeadline.goal = goal;
                hdrDeadline.restart();
                root.hdrLooks = 0;
                screenReread.restart();
                hdrLook.restart();
            }
        }
    }
    Timer {
        id: hdrDeadline; interval: 5000
        property bool goal: false
        onTriggered: if (root.hdrPending && root.hdrRequested === goal) { root.hdrError = "HDR change was not confirmed. Try again."; root.hdrPending = false; }
    }

    Connections {
        target: SessionState
        function onValuesChanged() { syncPreset(); }
        Component.onCompleted: syncPreset()
        function syncPreset() {
            const state = SessionState.values;
            const prevHdr = root.hdrChoice;
            const wasKnown = root.presetKnown;
            root.choice = state.display || "everyday";
            root.auto = state.display_auto || "";
            root.hdrPreview = state.display_hdr_preview || "";
            root.hdrChoice = state.display_hdr === "on" || !!root.hdrPreview;
            root.autoWhy = state.display_why || "";
            root.presetKnown = true;
            if (root.requestedPreset === root.choice) { root.requestedPreset = ""; presetDeadline.stop(); }
            if (root.hdrPending && root.hdrRequested === root.hdrChoice) { root.hdrPending = false; hdrDeadline.stop(); }
            if ((!wasKnown && root.hdrChoice) || (wasKnown && prevHdr !== root.hdrChoice)) {
                root.hdrLooks = 0;
                screenReread.restart();
                hdrLook.restart();
            }
        }
    }

    // What each screen is actually doing, read back from Hyprland (polled
    // with brightness while the Controls tab is open): { name: { hz, depth, hdr, vrr } }
    property var screens: ({})
    property var monitorList: []
    Process {
        id: mons
        command: ["hyprctl", "-j", "monitors"]
        stdout: StdioCollector {
            onStreamFinished: {
                let d;
                try { d = JSON.parse(text); } catch (e) { return; }
                const s = {};
                const list = [];
                for (const m of d) {
                    const w = root.hdrWire[m.name];
                    const hdrObserved = w ? !!w.hdr : null;
                    const info = {
                        name: m.name,
                        internal: /^(eDP|LVDS|DSI)-/.test(m.name),
                        model: m.model || "",
                        hz: Math.round(m.refreshRate),
                        depth: /2101010|16161616/.test(m.currentFormat || "") ? 10 : 8,
                        hdr: hdrObserved,
                        vrr: !!m.vrr
                    };
                    s[m.name] = info;
                    list.push(info);
                }
                list.sort((a, b) => (a.internal - b.internal) || a.name.localeCompare(b.name));
                root.screens = s;
                root.monitorList = list;
            }
        }
    }

    function run(cmd) {
        const p = runner.createObject(root, { command: cmd });
        p.running = true;
    }
    Component {
        id: runner
        Process { onExited: destroy() }
    }

    property var hdrOn: ({})                  // screen name → true while in HDR
    property var hdrWire: ({})                // kuwai-hdr's last reading: name → { hdr, eotf, maxNits, colorspace }
    property var screenConfigs: []
    property bool screenConfigsRead: false
    property var screenRollback: Rollback.emptyRollback()
    readonly property bool screenRollbackActive: !!(screenRollback && screenRollback.active)
    readonly property int screenRollbackLeft: screenRollback ? Number(screenRollback.secondsLeft) || 0 : 0
    readonly property string screenRollbackTitle: Rollback.rollbackTitle(screenRollback)
    readonly property string screenRollbackDetail: Rollback.rollbackDetail(screenRollback)
    readonly property string kuwaiBin: Paths.bin + "/kuwai"
    Component.onCompleted: { loadScreenConfigs(); hdrProbe.running = true; }
    function loadScreenConfigs() {
        if (!screenReader.running) screenReader.running = true;
    }
    function syncRollbackCard() {
        if (!screenRollbackActive) {
            Moments.dropCardByKey("display-rollback");
            return;
        }
        const offered = screenRollback;
        Moments.showCard({
            key: "display-rollback",
            kind: "update",
            id: "display-rollback",
            ok: false,
            icon: "monitor",
            sticky: true,
            critical: true,
            title: screenRollbackTitle,
            sub: screenRollbackDetail,
            act: {
                secondary: ["Revert", () => root.revertScreenChange(offered)],
                primary: ["Keep", () => root.keepScreenChange(offered)]
            }
        }, (screenRollbackLeft + 2) * 1000);
    }
    function applyScreenChange(name, field, value, prevValue) {
        screenRollback = Rollback.emptyRollback();
        syncRollbackCard();
        Quickshell.execDetached([kuwaiBin, "screen", String(name), String(field), String(value)]);
        screenReread.restart();
        screenRereadLate.restart();
    }
    property var meeting: null
    function meetScreen(name, said, known) {
        meeting = { name: name, title: said.title, detail: said.detail, known: known };
        loadScreenConfigs();
    }
    function askPlace() {
        const m = meeting;
        if (!m) return;
        meeting = null;
        const row = screenConfigs.find(s => s.name === m.name);
        if (!row || row.met || row.pending || screenConfigs.length < 2) return m.known();
        Quickshell.execDetached([kuwaiBin, "screen", m.name, "met"]);
        Moments.showCard(Place.card(m, choice => {
            Moments.dropCardByKey("display:" + m.name);
            applyScreenChange(m.name, "place", choice, "");
        }), Place.ASK_MS);
    }
    function setProfileUse(name, always) {
        Quickshell.execDetached([kuwaiBin, "screen", String(name), "icc", always ? "always" : "creator"]);
        screenReread.restart();
        screenRereadLate.restart();
    }
    function keepScreenChange(offered) { resolveChange("confirm", offered || screenRollback); }
    function revertScreenChange(offered) { resolveChange("revert", offered || screenRollback); }
    function resolveChange(action, offered) {
        if (!Rollback.samePreview(offered, screenRollback)) return;
        screenRollback = Rollback.emptyRollback();
        syncRollbackCard();
        for (const name of Object.keys(offered.snapshots))
            Quickshell.execDetached([kuwaiBin, "screen", name, action, offered.snapshots[name].mode]);
        screenReread.restart();
        screenRereadLate.restart();
    }
    function observeRollback() {
        const next = Rollback.observedRollback(screenConfigs);
        if (!next.active && !screenRollbackActive) return;
        screenRollback = next;
        syncRollbackCard();
    }
    Process {
        id: screenReader
        command: ["hyprctl", "repl", "return kuwai.screens_json()"]
        stdout: StdioCollector {
            onStreamFinished: {
                const t = text.trim(), i = t.indexOf("[");
                try { root.screenConfigs = i >= 0 ? JSON.parse(t.slice(i)) : []; } catch (e) { root.screenConfigs = []; }
                root.screenConfigsRead = true;
                root.observeRollback();
                root.askPlace();
            }
        }
        onExited: root.screenConfigsRead = true
    }
    Timer { id: screenReread; interval: Theme.durGentle - Theme.durExit; onTriggered: root.loadScreenConfigs() }
    Timer { id: screenRereadLate; interval: Theme.copiedMs + Theme.durBase; onTriggered: root.loadScreenConfigs() }
    Timer {
        id: screenRollbackTick
        interval: Theme.panelFirstPollMs
        repeat: true
        running: root.screenRollbackActive
        onTriggered: {
            root.observeRollback();
            if (!root.screenRollbackActive) screenRereadLate.restart();
        }
    }

    Connections {
        target: Hyprland
        function onRawEvent(event) {
            if (!["configreloaded", "monitoradded", "monitoraddedv2", "monitorremoved", "monitorremovedv2"].includes(event.name)) return;
            root.hdrLooks = 0;
            hdrLook.restart();
            if (!mons.running) mons.running = true;
            if (root.screenConfigsRead || root.screenRollbackActive) screenReread.restart();
        }
    }
    onWatchingChanged: {
        if (!watching) return;
        if (!hdrProbe.running) hdrProbe.running = true;
        loadScreenConfigs();
    }
    property int hdrLooks: 0
    Timer {
        id: hdrLook
        interval: 1200
        repeat: true
        onTriggered: {
            if (++root.hdrLooks >= 3) stop();
            if (!hdrProbe.running) hdrProbe.running = true;
        }
    }
    Process {
        id: hdrProbe
        // The preset's name, and the signal really on the wire (kuwai-hdr reads
        // each connector's HDR infoframe): an automatic switch sends PQ while
        // the preset still says "srgb", which is when the label matters most.
        command: ["sh", "-c", 'hyprctl -j monitors; echo; echo "#wire"; "$1" 2>/dev/null || echo "{}"', "hdr", Paths.bin + "/kuwai-hdr"]
        stdout: StdioCollector {
            onStreamFinished: {
                let d, wire = {};
                const cut = text.indexOf("#wire");
                try { d = JSON.parse(cut >= 0 ? text.slice(0, cut) : text); } catch (e) { return; }
                try { wire = JSON.parse(cut >= 0 ? text.slice(cut + 5) : "{}") || {}; } catch (e) { wire = {}; }
                root.hdrWire = wire;
                const on = {};
                for (const m of d) {
                    const w = wire[m.name];
                    const hdrNow = w ? !!w.hdr : null;
                    if (!hdrNow) continue;
                    on[m.name] = true;
                    if (!root.hdrOn[m.name]) {
                        if (Island.filmWs(Hyprland.focusedWorkspace))
                            Moments.showCard({ key: "hdr:" + m.name, glyph: "\u{f0379}", title: "HDR",
                                               state: (w && w.hdr ? w.eotf + (w.maxNits ? " · " + w.maxNits + " nits" : "") + " · " : "") + (m.model || m.name), tone: Theme.yellow, battery: -1, quiet: true }, 2200);
                        else
                            Moments.show({ kind: "hdr", glyph: "\u{f0379}", label: "HDR",
                                           value: (w && w.hdr ? w.eotf + " · " : "") + (m.model || m.name), ring: -1, tone: Theme.yellow }, 2200);
                    }
                }
                root.hdrOn = on;
            }
        }
    }

    // ── Reading ──────────────────────────────────────────────────────────
    Timer {
        interval: 1500
        repeat: true
        triggeredOnStart: true
        running: root.watching
        onTriggered: {
            if (!status.running && !sendLater.running && !root.rescanning) status.running = true;
            if (!temp.running && !tempLater.running) temp.running = true;
            if (!mons.running) mons.running = true;
        }
    }
    Process {
        id: status
        command: [root.script, "status"]
        onExited: root.outputsRead = true
        stdout: StdioCollector { onStreamFinished: root.readStatus(text) }
    }
    Process {
        id: temp
        Component.onCompleted: running = true
        command: ["hyprctl", "hyprsunset", "temperature"]
        onExited: {
            if (root.tempKnown) return;
            root.tempKnown = true;
            if (root.gammaPending || root.gamma < ScreenDim.OFF) { root.gammaPending = false; tempLater.restart(); }
        }
        stdout: StdioCollector {
            onStreamFinished: {
                const k = parseInt(text);
                if (warm.running || tempLater.running || Date.now() - root.requestedAt < 3000) return;
                if (k > 0) {
                    root.temperature = k;
                    if (k < 6400) root.nightWarmth = k;
                }
            }
        }
    }
}
