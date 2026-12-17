import { expect, test } from "bun:test";
import * as Firmware from "../../shell/services/firmware.mjs";
import { functions } from "../helpers/qml.mjs";

const ID = "9ec2f35557ba426df27002d8b03f67b0d4d2e7a3";

function updates(over = {}) {
  return functions("shell/services/UpdatesFirmware.qml", ["checkFirmware", "updateFirmware", "watchFirmware"], Object.assign({
    Firmware, Paths: { bin: "/k" }, Date,
    running: false, unplugged: false, firmwareAt: 0, firmwareBusy: "", firmwareNote: "old", firmwareFailed: true, firmwareRestart: true,
    firmware: [{ id: ID, name: "System Firmware", current: "1", next: "2", needsReboot: false }],
    fwChecker: { running: false }, fwStarter: { command: [], running: false }, fwWatcher: { running: false }
  }, over));
}

test("a check runs only on AC, only when stale, and never during a package update", () => {
  const u = updates();
  u.checkFirmware(false);
  expect(u.fwChecker.running).toBe(true);
  const unplugged = updates({ unplugged: true });
  unplugged.checkFirmware(true);
  expect(unplugged.fwChecker.running).toBe(false);
  const fresh = updates({ firmwareAt: Date.now() });
  fresh.checkFirmware(false);
  expect(fresh.fwChecker.running).toBe(false);
  const busy = updates({ running: true });
  busy.checkFirmware(true);
  expect(busy.fwChecker.running).toBe(false);
});

test("an update starts as its own job for a listed device only", () => {
  const u = updates();
  expect(u.updateFirmware(ID)).toBe(true);
  expect(u.fwStarter.running).toBe(true);
  expect(u.fwStarter.command).toEqual(Firmware.applyArgs("/k/kuwai-job", ID));
  expect(u.firmwareBusy).toBe(ID);
  expect([u.firmwareNote, u.firmwareFailed, u.firmwareRestart]).toEqual(["", false, false]);
  expect(u.updateFirmware(ID)).toBe(false);
});

test("nothing starts on battery, during a package update, or for an unknown device", () => {
  expect(updates({ unplugged: true }).updateFirmware(ID)).toBe(false);
  expect(updates({ running: true }).updateFirmware(ID)).toBe(false);
  expect(updates().updateFirmware("0".repeat(40))).toBe(false);
  expect(updates().updateFirmware("--force")).toBe(false);
});
