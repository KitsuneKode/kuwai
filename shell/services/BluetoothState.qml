pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Bluetooth
import Quickshell.Io
import qs.config
import "bluetooth.mjs" as Bt

Singleton {
    id: root

    property int _nextId: 1
    property var _scanners: ({})
    readonly property int scannerCount: Object.keys(_scanners).length
    readonly property var adapter: Bluetooth.defaultAdapter
    readonly property bool on: !!adapter && adapter.enabled
    readonly property bool discovering: !!adapter && !!adapter.discovering
    property bool scanPaused: false
    property bool pendingStart: false
    property bool ownedStart: false
    property int retryCount: 0
    readonly property bool hasNamedNearby: on && Bluetooth.devices.values.some(d => !d.paired && !d.connected && Bt.named(d))
    readonly property bool wantScan: on && scannerCount > 0 && !scanPaused
    readonly property bool retrying: retryScan.running
    property var wantConnect: ({})
    property var errors: ({})
    property var pairingPrompt: null
    property bool agentReady: false

    Process {
        id: btAgent
        running: root.on
        stdinEnabled: true
        command: ["setpriv", "--pdeathsig", "TERM", "--", Paths.bin + "/kuwai-bt-agent"]
        onExited: {
            root.agentReady = false;
            root.pairingPrompt = null;
        }
        stdout: SplitParser {
            splitMarker: "\n"
            onRead: line => {
                let ev;
                try { ev = JSON.parse(line); } catch (e) { return; }
                if (!ev || typeof ev !== "object") return;
                if (ev.event === "ready") {
                    root.agentReady = true;
                } else if (ev.event === "prompt" || ev.event === "display") {
                    root.pairingPrompt = {
                        id: Number(ev.id || 0),
                        mode: ev.event,
                        kind: String(ev.kind || "confirm"),
                        address: String(ev.address || ""),
                        name: String(ev.name || ev.address || "Bluetooth device"),
                        code: String(ev.code || ""),
                        uuid: String(ev.uuid || "")
                    };
                    if (ev.address) root.setError(String(ev.address), "");
                    if (!Notifs.centerOpen || Notifs.centerTab !== "controls")
                        Notifs.openControls("bluetooth", "pointer", Screens.focusedName);
                } else if (ev.event === "cancel") {
                    if (!ev.id || (root.pairingPrompt && root.pairingPrompt.id === Number(ev.id)))
                        root.pairingPrompt = null;
                }
            }
        }
    }

    function confirmPairing(accept, value) {
        const p = pairingPrompt;
        pairingPrompt = null;
        if (!p || p.mode !== "prompt" || !p.id || !btAgent.running) return;
        btAgent.write(JSON.stringify({ id: p.id, accept: !!accept, value: value === undefined ? "" : String(value) }) + "\n");
    }
    function dismissPairing() {
        if (pairingPrompt && pairingPrompt.mode === "prompt") confirmPairing(false, "");
        else pairingPrompt = null;
    }

    function allocScanner() { return String(_nextId++); }
    function setScanner(id, active) {
        const k = String(id || "");
        if (!k) return;
        const had = !!_scanners[k];
        if (had === !!active) return;
        const next = Object.assign({}, _scanners);
        if (active) next[k] = true;
        else delete next[k];
        _scanners = next;
        if (Object.keys(next).length === 0) {
            scanPaused = false;
            retryCount = 0;
        }
        syncScan();
    }
    function syncScan() {
        if (!adapter) return;
        if (!wantScan) {
            retryScan.stop();
            scanTimeout.stop();
            pendingStart = false;
            if (adapter.discovering) {
                ownedStart = false;
                adapter.discovering = false;
            }
            return;
        }
        if (!adapter.discovering) {
            pendingStart = true;
            ownedStart = true;
            adapter.discovering = true;
            if (!adapter.discovering && retryCount < 8) retryScan.restart();
        }
        if (adapter.discovering) {
            pendingStart = false;
            retryCount = 0;
            retryScan.stop();
            if (!hasNamedNearby) scanTimeout.restart();
        }
    }
    function rescan() {
        if (!adapter || !on) return;
        scanPaused = false;
        retryCount = 0;
        pendingStart = false;
        if (adapter.discovering) {
            ownedStart = false;
            adapter.discovering = false;
        }
        Qt.callLater(() => { if (root.wantScan) root.syncScan(); });
    }
    onWantScanChanged: {
        if (wantScan) retryCount = 0;
        syncScan();
    }
    onOnChanged: {
        scanPaused = false;
        retryCount = 0;
        pendingStart = false;
        if (on && wantScan) retryScan.restart();
        else syncScan();
    }
    onHasNamedNearbyChanged: if (hasNamedNearby) scanTimeout.stop()
    onDiscoveringChanged: {
        if (discovering) {
            pendingStart = false;
            retryCount = 0;
            retryScan.stop();
            if (!wantScan) {
                if (ownedStart && adapter) {
                    ownedStart = false;
                    adapter.discovering = false;
                }
                return;
            }
            if (!hasNamedNearby) scanTimeout.restart();
        } else {
            if (!wantScan && !pendingStart) ownedStart = false;
            else if (wantScan && !pendingStart && retryCount < 8) retryScan.restart();
        }
    }
    Component.onDestruction: {
        retryScan.stop();
        scanTimeout.stop();
        if (adapter && adapter.discovering && (scannerCount > 0 || ownedStart)) {
            ownedStart = false;
            adapter.discovering = false;
        }
    }
    Timer {
        id: retryScan
        interval: 700
        onTriggered: {
            if (!root.wantScan || !root.adapter || root.adapter.discovering) return;
            if (root.retryCount >= 8) {
                root.pendingStart = false;
                root.scanPaused = true;
                return;
            }
            root.retryCount++;
            root.pendingStart = true;
            root.ownedStart = true;
            root.adapter.discovering = true;
            if (!root.adapter.discovering) restart();
        }
    }
    Timer {
        id: scanTimeout
        interval: 15000
        onTriggered: if (root.wantScan && !root.hasNamedNearby) root.scanPaused = true
    }

    function busy(d) { return !!d && (d.pairing || d.state === BluetoothDeviceState.Connecting || d.state === BluetoothDeviceState.Disconnecting); }
    function setError(addr, msg) {
        const next = Object.assign({}, errors);
        if (msg) next[addr] = msg;
        else delete next[addr];
        errors = next;
    }
    function setWantConnect(addr, onVal) {
        const next = Object.assign({}, wantConnect);
        if (onVal) next[addr] = true;
        else delete next[addr];
        wantConnect = next;
    }
    function clearDevice(addr) {
        setError(addr, "");
        setWantConnect(addr, false);
    }
    function act(d) {
        if (!d || busy(d)) return;
        setError(d.address, "");
        if (!d.paired) {
            setWantConnect(d.address, true);
            d.pair();
        } else if (d.connected) {
            setWantConnect(d.address, false);
            d.disconnect();
        } else {
            setWantConnect(d.address, true);
            d.connect();
        }
    }
    function handlePaired(d) {
        if (d && d.paired && wantConnect[d.address]) {
            if (typeof pairingPrompt !== "undefined" && pairingPrompt && pairingPrompt.address === d.address) pairingPrompt = null;
            if (!/(input|keyboard|mouse|hid)/i.test(String(d.icon || ""))) d.trusted = true;
            setError(d.address, "");
            if (!d.connected) d.connect();
        }
    }
    function handlePairing(d) {
        if (d && !d.pairing && !d.paired && wantConnect[d.address]) {
            setWantConnect(d.address, false);
            setError(d.address, "Couldn't pair — put it in pairing mode");
        }
    }
    function handleConnected(d) {
        if (d && d.connected) {
            setWantConnect(d.address, false);
            setError(d.address, "");
        }
    }
    function handleState(d) {
        if (d && d.state === BluetoothDeviceState.Disconnected && !d.pairing && d.paired && wantConnect[d.address]) {
            setWantConnect(d.address, false);
            setError(d.address, "Couldn't connect — check power and range");
        }
    }

    property var settledDevices: []
    function takeDevices() {
        const list = Bluetooth.devices && Bluetooth.devices.values ? Bluetooth.devices.values : [];
        root.settledDevices = Array.prototype.filter.call(list, d => d !== null && d !== undefined);
    }
    Connections {
        target: Bluetooth.devices
        function onValuesChanged() { Qt.callLater(root.takeDevices); }
    }
    Component.onCompleted: takeDevices()

    Variants {
        model: root.settledDevices
        QtObject {
            required property var modelData
            readonly property var dev: modelData
            readonly property Connections live: Connections {
                target: dev
                ignoreUnknownSignals: true
                function onPairedChanged() { root.handlePaired(dev); }
                function onPairingChanged() { root.handlePairing(dev); }
                function onConnectedChanged() { root.handleConnected(dev); }
                function onStateChanged() { root.handleState(dev); }
            }
        }
    }
}
