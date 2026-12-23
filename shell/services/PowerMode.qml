pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import Quickshell.Services.UPower
import qs.config
import "power.mjs" as Power

Singleton {
    id: root

    property bool pinned: false
    property var staged: null

    property bool daemonUp: false
    readonly property bool available: pinned && staged ? !!staged.available : daemonUp
    readonly property string liveProfile: daemonUp ? Power.profileOf(PowerProfiles.profile) : ""
    readonly property var levels: daemonUp ? [PowerProfile.PowerSaver, PowerProfile.Balanced, PowerProfile.Performance] : []
    readonly property string profile: pinned && staged ? staged.profile || "" : liveProfile
    readonly property var fw: Power.firmware(pinned && staged ? staged.firmware : fwRaw)
    readonly property string label: Power.labelFor(fw, profile)
    readonly property string kind: Power.kind(fw, profile)
    readonly property string degraded: daemonUp && PowerProfiles.degradationReason !== PerformanceDegradationReason.None ? "Held back while the laptop is hot or on your lap" : ""

    readonly property bool onBattery: pinned && staged ? !!staged.onBattery : UPower.onBattery
    readonly property var monitorNames: Hyprland.monitors.values.map(m => m.name)
    readonly property bool external: pinned && staged ? !!staged.external : Power.hasExternal(monitorNames)
    readonly property string sit: Power.situation({ onBattery: onBattery, external: external })
    readonly property string sitLabel: Power.SITUATION_LABELS[sit]
    readonly property var prefs: ({ powerDocked: Settings.powerDocked, powerBalanced: Settings.powerBalanced, powerBattery: Settings.powerBattery })

    readonly property var gpu: pinned && staged && staged.gpu ? staged.gpu : Power.gpuSession(gpuFile.text())
    readonly property string gpuChoice: pinned && staged && staged.gpuChoice ? staged.gpuChoice : Power.stateValue(stateFile.text(), "gpu") || "auto"
    readonly property string gpuNext: Power.gpuNext({ mode: gpuChoice, onBattery: onBattery, outputs: monitorNames, gpu: gpu })
    readonly property var nvidia: pinned && staged && staged.nvidia ? staged.nvidia : Power.nvidiaState(nvPower.text(), nvRuntime.text())
    property bool watchingNvidia: false

    property string fwRaw: ""
    property var expect: null
    property var settled: null
    property string previous: ""
    property real autoAt: 0
    readonly property bool pending: Settings.powerAuto && loadedSituation && !daemonUp && Power.SITUATIONS.includes(sit) && previous !== sit
    function switchedLately() { return Date.now() - autoAt < 6000; }

    function set(id) {
        if (!Power.PROFILES.includes(id) || !available || pinned) return false;
        expect = { profile: id, at: Date.now() };
        PowerProfiles.profile = levels[Power.PROFILES.indexOf(id)];
        const key = Power.SITUATION_KEYS[sit];
        if (Settings.powerAuto && Settings[key] !== id) Settings.set(key, id);
        return true;
    }

    function apply(cause) {
        if (pinned || !loadedSituation) return;
        const next = Power.step({ auto: Settings.powerAuto, available: available, sit: sit, previous: previous, profile: profile, prefs: prefs });
        if (!next.want) {
            if (next.record) {
                previous = sit;
                sitFile.setText(sit + "\n");
            }
            return;
        }
        expect = { profile: next.want, sit: next.record ? sit : "", at: Date.now() };
        autoAt = Date.now();
        console.info("[power] " + cause + ": " + sit + " → " + next.want);
        PowerProfiles.profile = levels[Power.PROFILES.indexOf(next.want)];
    }

    Timer { id: holdRelease; interval: Theme.panelFirstPollMs }
    Connections {
        target: GameSession
        function onBoostChanged() { if (!GameSession.boost) holdRelease.restart(); }
    }
    function heard(cause) {
        const mine = Power.ours(expect, profile, Date.now());
        const key = mine && !!expect.key;
        if (mine) {
            if (expect.sit && expect.sit !== previous) {
                previous = expect.sit;
                sitFile.setText(expect.sit + "\n");
            }
            settled = expect;
            expect = null;
            if (!key) return;
        }
        if (GameSession.boost || holdRelease.running) return;
        const remember = Power.learn({ auto: Settings.powerAuto, available: available, sit: sit, profile: profile, prefs: prefs, ours: false });
        if (remember) Settings.set(remember.key, remember.value);
        if (!key && !fwWatch.running) say(cause);
    }

    function landed(raw) {
        const was = Power.firmware(fwRaw), now = Power.firmware(raw), t = Date.now();
        fwRaw = now.id;
        if (GameSession.boost || holdRelease.running || pinned || was.id === now.id || Power.asked(expect, now.profile, t) || Power.asked(settled, now.profile, t)) return;
        const target = Power.firmwareSyncTarget({ fwRaw: now.id, currentProfile: liveProfile, available: daemonUp, expect: expect, now: t });
        if (now.profile) expect = { profile: now.profile, at: t, key: !!was.id };
        if (was.id) say("key");
        if (target) PowerProfiles.profile = levels[Power.PROFILES.indexOf(target)];
    }

    function say(cause) {
        if (pinned) return;
        const n = Power.notice({ label: label, sit: sit, cause: cause });
        if (!n) return;
        n.glyph = Power.glyphFor(fw.id ? fw.profile || "performance" : profile);
        n.tone = Theme.textPrimary;
        Moments.show(n, 1800);
    }

    Connections {
        target: root.daemonUp ? PowerProfiles : null
        function onProfileChanged() { root.heard("key"); }
    }
    Connections {
        target: UPower
        function onOnBatteryChanged() { settle.interval = 600; settle.restart(); }
    }
    Connections {
        target: Hyprland
        function onRawEvent(event) {
            if (/^monitor(added|removed)/.test(event.name)) { settle.interval = 1500; settle.restart(); }
        }
    }
    Timer { id: settle; interval: 600; onTriggered: root.apply("change") }

    property bool loadedSituation: false
    FileView {
        id: sitFile
        path: Paths.stateHome + "/kuwai/power-situation"
        printErrors: false
        onLoaded: { root.previous = text().trim(); root.loadedSituation = true; startup.restart(); }
        onLoadFailed: { root.previous = ""; root.loadedSituation = true; startup.restart(); }
    }
    Timer { id: startup; interval: 3000; onTriggered: root.apply("login") }

    readonly property string fwPath: "/sys/firmware/acpi/platform_profile"
    property bool fwPresent: false
    FileView {
        id: fwFile
        path: root.fwPath
        printErrors: false
        onLoaded: { root.fwPresent = true; root.landed(text()); }
    }
    StreamWatch {
        id: fwWatch
        description: "firmware power profile"
        command: ["setpriv", "--pdeathsig", "KILL", "--", Paths.bin + "/kuwai-power-watch", root.fwPath]
        wanted: root.fwPresent && !root.pinned
        stdout: SplitParser { onRead: line => root.landed(line) }
    }
    FileView { id: gpuFile; path: Paths.runtime + "/kuwai-gpu"; printErrors: false }
    FileView { id: stateFile; path: Paths.stateHome + "/kuwai/state"; watchChanges: true; printErrors: false; onFileChanged: reload() }
    readonly property string nvPci: watchingNvidia ? gpu.nvidiaPci || "" : ""
    FileView { id: nvPower; path: root.nvPci ? "/proc/driver/nvidia/gpus/" + root.nvPci + "/power" : ""; printErrors: false }
    FileView { id: nvRuntime; path: root.nvPci ? "/sys/bus/pci/devices/" + root.nvPci + "/power/runtime_status" : ""; printErrors: false }
    TickListener {
        every: "fiveSeconds"; running: root.watchingNvidia
        onTriggered: { nvPower.reload(); nvRuntime.reload(); }
    }

    property bool reprobe: false
    Process {
        id: probe
        command: ["busctl", "--system", "status", "org.freedesktop.UPower.PowerProfiles"]
        running: true
        onExited: code => {
            const up = code === 0;
            const became = up && !root.daemonUp;
            root.daemonUp = up;
            if (!up && root.reprobe) { root.reprobe = false; probe.running = true; return; }
            root.reprobe = false;
            if (became) root.follow();
            if (became && root.loadedSituation) { settle.interval = 1500; settle.restart(); }
        }
    }
    Process {
        id: waiter
        command: ["setpriv", "--pdeathsig", "KILL", "--", "gdbus", "wait", "--system", "--timeout", "0", "org.freedesktop.UPower.PowerProfiles"]
        running: root.pending && !root.daemonUp && !root.pinned
        onExited: code => {
            if (code !== 0) return;
            if (probe.running) root.reprobe = true;
            else probe.running = true;
        }
    }
    function follow() {
        const target = Power.firmwareSyncTarget({ fwRaw: fwRaw, currentProfile: liveProfile, available: daemonUp && !pinned, expect: expect, now: Date.now() });
        if (!target) return;
        expect = { profile: target, at: Date.now() };
        PowerProfiles.profile = levels[Power.PROFILES.indexOf(target)];
    }
    function recheck() { if (probe.running) root.reprobe = true; else probe.running = true; gpuFile.reload(); fwFile.reload(); }
}
