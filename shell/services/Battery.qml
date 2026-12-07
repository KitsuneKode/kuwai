pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.UPower
import qs.config
import "power.mjs" as PowerLogic

Singleton {
    id: root

    property var stage: null
    onStageChanged: plugWatch = null

    readonly property var device: UPower.displayDevice
    function stateName(s) {
        return s === UPowerDeviceState.Charging ? "charging"
             : s === UPowerDeviceState.Discharging ? "discharging"
             : s === UPowerDeviceState.FullyCharged ? "full"
             : s === UPowerDeviceState.PendingCharge ? "pending-charge"
             : s === UPowerDeviceState.PendingDischarge ? "pending-discharge"
             : s === UPowerDeviceState.Empty ? "empty" : "unknown";
    }
    readonly property var raw: PowerLogic.battery(stage ? stage : {
        present: !!device && device.ready !== false && device.isPresent,
        laptop: !!device && device.isLaptopBattery,
        percentage: device ? device.percentage : -1,
        state: device ? stateName(device.state) : "unknown",
        onBattery: UPower.onBattery,
        timeToFull: device ? device.timeToFull : 0,
        timeToEmpty: device ? device.timeToEmpty : 0
    })

    property var held: ({ shown: null, pending: null, at: 0 })
    function take(reading) {
        held = stage ? { shown: reading, pending: null, at: 0 } : PowerLogic.settle(held, reading, Date.now());
        if (held.pending) {
            wait.interval = Math.max(1, PowerLogic.SETTLE_MS - (Date.now() - held.at));
            wait.restart();
        } else {
            wait.stop();
        }
    }
    onRawChanged: { take(raw); watchPlug(); }
    Component.onCompleted: { take(raw); watchPlug(); }
    Timer {
        id: wait
        onTriggered: if (root.held.pending) root.take(root.held.pending)
    }

    readonly property var info: held.shown || raw

    signal plugNews(string plug)
    property var plugWatch: null
    function watchPlug() {
        if (stage) return;
        const r = PowerLogic.plugNews(plugWatch, raw.kind, Date.now());
        plugWatch = r.watch;
        if (r.fire) root.plugNews(r.fire);
        if (plugWatch.pending) {
            plugWait.interval = Math.max(1, PowerLogic.SETTLE_MS - (Date.now() - plugWatch.at));
            plugWait.restart();
        } else {
            plugWait.stop();
        }
    }
    Timer { id: plugWait; onTriggered: root.watchPlug() }
    readonly property bool present: info.kind !== "none"
    readonly property int pct: info.pct
    readonly property string kind: info.kind
    readonly property bool charging: info.kind === "charging"
    readonly property bool plugged: info.kind === "plugged"
    readonly property bool onBattery: info.kind === "battery"
    readonly property bool low: info.level === "low" || info.level === "critical"
    readonly property bool critical: info.level === "critical"
    readonly property string word: info.word
    readonly property string detail: PowerLogic.detail(info)
    readonly property string status: PowerLogic.status(info)
    readonly property color tone: toneOf(info)
    function toneOf(i) {
        return !i ? Theme.textPrimary : i.tone === "positive" ? Theme.positive : i.tone === "critical" ? Theme.critical
             : i.tone === "caution" ? Theme.caution : Theme.textPrimary;
    }
    readonly property real plugTurn: PowerLogic.PLUG_TURN
    readonly property real plugWidth: PowerLogic.PLUG_WIDTH
    readonly property size plugInk: Qt.size(PowerLogic.PLUG_WIDTH, PowerLogic.PLUG_HEIGHT)
    readonly property real plugSag: PowerLogic.PLUG_SAG
    function shows(place) { return PowerLogic.shows(info, place); }
    function accessory(fraction) { return PowerLogic.accessory(fraction); }
    function accessoryTone(fraction) { return toneOf(PowerLogic.accessory(fraction)); }
    function number(place) { return PowerLogic.number(info, place); }

    property var limit: ({ supported: false, enabled: false, once: false })
    property bool limitBusy: false
    readonly property string limitDetail: PowerLogic.limitDetail(limit)
    function readLimit() { if (!stage && !limitRead.running) limitRead.running = true; }
    function setLimit(on) {
        if (stage || limitBusy || !limit.supported) return;
        limitBusy = true;
        limit = { supported: true, enabled: on, once: false };
        limitSet.command = [Paths.bin + "/kuwai-battery-limit", on ? "on" : "off"];
        limitSet.running = true;
    }
    function topUpOnce() {
        if (stage || limitBusy || !limit.supported || !limit.enabled) return;
        limitBusy = true;
        limit = { supported: true, enabled: false, once: true };
        limitSet.command = [Paths.bin + "/kuwai-battery-limit", "once"];
        limitSet.running = true;
    }
    Process {
        id: limitRead
        command: [Paths.bin + "/kuwai-battery-limit", "status", "--json"]
        stdout: StdioCollector { onStreamFinished: root.limit = PowerLogic.limitStatus(text) }
    }
    Process {
        id: limitSet
        onExited: { root.limitBusy = false; root.readLimit(); }
    }
}
