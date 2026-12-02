import { expect, test } from "bun:test";
import { readFileSync } from "node:fs";
import { resolve } from "node:path";
import { functions } from "../helpers/qml.mjs";
import { label, named, searchText } from "../../shell/services/bluetooth.mjs";

const root = resolve(import.meta.dir, "../..");
const btSrc = readFileSync(resolve(root, "shell/modules/notifications/BluetoothDevices.qml"), "utf8");
const btStateSrc = readFileSync(resolve(root, "shell/services/BluetoothState.qml"), "utf8");
const dispSrc = readFileSync(resolve(root, "shell/modules/notifications/DisplayView.qml"), "utf8");
const linkedSrc = readFileSync(resolve(root, "shell/components/LinkedBar.qml"), "utf8");
const menuSrc = readFileSync(resolve(root, "shell/modules/island/NotchMenu.qml"), "utf8");
const notifsSrc = readFileSync(resolve(root, "shell/services/Notifs.qml"), "utf8");

test("Bluetooth nearby filter admits named devices and typed audio/input devices, while holding raw MAC beacons under unnamed", () => {
  expect(named({ name: "AirPods Pro", address: "AA:BB:CC:DD:EE:FF", icon: "" })).toBe(true);
  expect(named({ name: "76-7A-39-65-20-DB", address: "76:7A:39:65:20:DB", icon: "" })).toBe(false);
  expect(named({ name: "76-7A-39-65-20-DB", address: "76:7A:39:65:20:DB", icon: "audio-headphones" })).toBe(true);
  expect(label({ name: "", deviceName: "Keychron K2", address: "11:22:33:44:55:66" })).toBe("Keychron K2");
  expect(searchText({ name: "Mini boost 4", address: "AA:BB:CC:DD:EE:FF" })).toBe("Mini boost 4 AA:BB:CC:DD:EE:FF");
});

test("BluetoothState retries transient NotReady failures, trusts only after pairing succeeds, and reconciles late discovery starts", () => {
  let retried = 0;
  let stops = 0;
  const adapter = {
    enabled: true,
    _d: false,
    get discovering() { return this._d; },
    set discovering(v) { if (!v) stops++; this._d = false; },
  };
  const scope = {
    adapter,
    wantScan: true,
    pendingStart: false,
    ownedStart: false,
    retryCount: 0,
    hasNamedNearby: false,
    retryScan: { restart() { retried++; }, stop() {} },
    scanTimeout: { restart() {}, stop() {} },
  };
  const fns = functions("shell/services/BluetoothState.qml", ["syncScan", "act", "handlePaired", "handlePairing", "setError", "setWantConnect", "busy"], Object.assign(scope, {
    wantConnect: {},
    errors: {},
    Bt: {},
    BluetoothDeviceState: { Connecting: 1, Disconnecting: 2, Disconnected: 0 },
  }));
  fns.syncScan();
  expect(retried).toBe(1);
  expect(scope.ownedStart).toBe(true);

  let pairedCalls = 0;
  let connectCalls = 0;
  const dev = {
    address: "11:22:33:44:55:66",
    paired: false,
    pairing: false,
    connected: false,
    trusted: false,
    state: 0,
    pair() { pairedCalls++; this.pairing = true; },
    connect() { connectCalls++; },
  };
  fns.act(dev);
  expect(pairedCalls).toBe(1);
  expect(dev.trusted).toBe(false);
  expect(scope.wantConnect[dev.address]).toBe(true);

  dev.pairing = false;
  fns.handlePairing(dev);
  expect(dev.trusted).toBe(false);
  expect(scope.errors[dev.address]).toContain("Couldn't pair");

  fns.act(dev);
  dev.pairing = false;
  dev.paired = true;
  fns.handlePaired(dev);
  expect(dev.trusted).toBe(true);
  expect(connectCalls).toBe(1);

  const kb = {
    address: "AA:BB:CC:DD:EE:01",
    icon: "input-keyboard",
    paired: false,
    pairing: false,
    connected: false,
    trusted: false,
    state: 0,
    pair() { this.pairing = true; },
    connect() {},
  };
  fns.act(kb);
  kb.pairing = false;
  kb.paired = true;
  fns.handlePaired(kb);
  expect(kb.trusted).toBe(false);

  expect(btStateSrc).toContain("if (!wantScan)");
  expect(btStateSrc).toContain("if (ownedStart && adapter)");
  expect(btStateSrc).toContain("source: Bluetooth.devices.values");
  expect(btSrc).toContain("function rescan()");
  expect(btSrc).toContain('Show " + bt.unnamedNearby.length + " unnamed');
  expect(btSrc).toContain("Keys.onEnterPressed: bt.rescan()");
  expect(btSrc).toContain("Keys.onEnterPressed: bt.showUnnamed = !bt.showUnnamed");
  expect(btSrc).toContain("e.modifiers & Qt.ControlModifier");
});

test("DisplayView shares Bluetooth search matching, refreshes PowerMode on open, and Notifs targets requested screen", () => {
  expect(dispSrc).toContain("center: view.center");
  expect(dispSrc).toContain("Bt.searchText(d)");
  expect(dispSrc).toContain("if (shown) PowerMode.recheck();");
  expect(dispSrc).toContain("readonly property bool profilesAvailable: PowerMode.available");
  expect(dispSrc).toContain("PowerMode.set(names[(i + 1) % 3])");
  expect(menuSrc).toContain('Notifs.openControls("wifi", "pointer", root.screenName)');
  expect(notifsSrc).toContain("const sameScreen = !screenName || screenName === (Island.hostsCenter ? Island.screen : centerScreen);");
  expect(linkedSrc).toContain("index < lb.owner.length ? lb.owner[index] : -1");
});
