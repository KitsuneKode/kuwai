import { expect, test } from "bun:test";
import { readFileSync } from "node:fs";
import { resolve } from "node:path";
import { functions } from "../helpers/qml.mjs";

const root = resolve(import.meta.dir, "../..");
const btSrc = readFileSync(resolve(root, "shell/modules/notifications/BluetoothDevices.qml"), "utf8");
const dispSrc = readFileSync(resolve(root, "shell/modules/notifications/DisplayView.qml"), "utf8");
const linkedSrc = readFileSync(resolve(root, "shell/components/LinkedBar.qml"), "utf8");
const menuSrc = readFileSync(resolve(root, "shell/modules/island/NotchMenu.qml"), "utf8");

test("Bluetooth nearby filter admits named devices and typed audio/input devices, while holding raw MAC beacons under unnamed", () => {
  const fns = functions("shell/modules/notifications/BluetoothDevices.qml", ["label", "named"], {});
  expect(fns.named({ name: "AirPods Pro", address: "AA:BB:CC:DD:EE:FF", icon: "" })).toBe(true);
  expect(fns.named({ name: "76-7A-39-65-20-DB", address: "76:7A:39:65:20:DB", icon: "" })).toBe(false);
  expect(fns.named({ name: "76-7A-39-65-20-DB", address: "76:7A:39:65:20:DB", icon: "audio-headphones" })).toBe(true);
  expect(fns.label({ name: "", deviceName: "Keychron K2", address: "11:22:33:44:55:66" })).toBe("Keychron K2");
});

test("Bluetooth discovery retries transient NotReady failures, stops cleanly on exit, and supports Rescan + unnamed toggle + auto-connect", () => {
  let retried = 0;
  const adapter = {
    enabled: true,
    _d: false,
    get discovering() { return this._d; },
    set discovering(v) { this._d = v ? false : false; },
  };
  const scope = {
    stage: null,
    adapter,
    wantScan: true,
    retryCount: 0,
    namedNearby: [],
    retryScan: { restart() { retried++; }, stop() {} },
    scanTimeout: { restart() {}, stop() {} },
  };
  const fns = functions("shell/modules/notifications/BluetoothDevices.qml", ["syncScan"], scope);
  fns.syncScan();
  expect(retried).toBe(1);

  expect(btSrc).toContain("function rescan()");
  expect(btSrc).toContain("Show \" + bt.unnamedNearby.length + \" unnamed");
  expect(btSrc).toContain("if (row.dev.paired && bt.wantConnect[row.dev.address])");
  expect(btSrc).toContain("Couldn't pair — put it in pairing mode");
  expect(btSrc).toContain("if (!stage && adapter && adapter.discovering) adapter.discovering = false;");
});

test("DisplayView passes center to BluetoothDevices, searches all Bluetooth devices, and uses PowerMode directly", () => {
  expect(dispSrc).toContain("center: view.center");
  expect(dispSrc).toContain("Bluetooth.devices.values.some(");
  expect(dispSrc).toContain("readonly property bool profilesAvailable: PowerMode.available");
  expect(dispSrc).toContain("PowerMode.set(names[(i + 1) % 3])");
  expect(menuSrc).toContain('Notifs.openControls("wifi", "pointer", root.screenName)');
  expect(linkedSrc).toContain("index < lb.owner.length ? lb.owner[index] : -1");
});
