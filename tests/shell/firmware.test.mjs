import { describe, expect, test } from "bun:test";
import * as Firmware from "../../shell/services/firmware.mjs";

const ID = "9ec2f35557ba426df27002d8b03f67b0d4d2e7a3";
const ID2 = "55ce9dc5944a287f47229229ad17036091ee3c32";

function doc(devices) {
  return JSON.stringify({ Devices: devices });
}

describe("parse", () => {
  test("a device with a newer release becomes one row", () => {
    const text = doc([{ Name: "System Firmware", DeviceId: ID, Version: "0.1.20", Flags: ["internal", "updatable"], Releases: [{ Version: "0.1.24" }, { Version: "0.1.22" }] }]);
    expect(Firmware.parse(text)).toEqual([{ id: ID, name: "System Firmware", current: "0.1.20", next: "0.1.24", needsReboot: false }]);
  });

  test("needs-reboot and needs-shutdown both ask for a restart", () => {
    const text = doc([
      { Name: "UEFI dbx", DeviceId: ID, Version: "371", Flags: ["needs-reboot"], Releases: [{ Version: "377" }] },
      { Name: "Dock", DeviceId: ID2, Version: "1", Flags: ["needs-shutdown"], Releases: [{ Version: "2" }] }
    ]);
    expect(Firmware.parse(text).map(d => d.needsReboot)).toEqual([true, true]);
  });

  test("nothing to update, fwupd missing or junk output is an empty list, never an error", () => {
    expect(Firmware.parse(doc([]))).toEqual([]);
    expect(Firmware.parse("")).toEqual([]);
    expect(Firmware.parse(null)).toEqual([]);
    expect(Firmware.parse("No updatable devices")).toEqual([]);
    expect(Firmware.parse("{\"Devices\": 3}")).toEqual([]);
    expect(Firmware.parse("[1,2]")).toEqual([]);
    expect(Firmware.parse("{\"Devices\": [")).toEqual([]);
  });

  test("devices without a usable id or release are left out, duplicates once", () => {
    const text = doc([
      null, 7, "x",
      { Name: "No id", Version: "1", Releases: [{ Version: "2" }] },
      { Name: "Bad id", DeviceId: "--force", Version: "1", Releases: [{ Version: "2" }] },
      { Name: "No releases", DeviceId: ID2, Version: "1" },
      { Name: "Empty release", DeviceId: ID2, Version: "1", Releases: [{}] },
      { Name: "Kept", DeviceId: ID.toUpperCase(), Version: "1", Releases: [{ Version: "2" }] },
      { Name: "Again", DeviceId: ID, Version: "1", Releases: [{ Version: "3" }] }
    ]);
    expect(Firmware.parse(text)).toEqual([{ id: ID, name: "Kept", current: "1", next: "2", needsReboot: false }]);
  });

  test("strings lose control characters and are capped", () => {
    const long = "Embedded Controller ".repeat(10);
    const text = doc([{ Name: "Touch\u0000 Controller\n‮Sensor\u001b[31m", DeviceId: ID, Version: 68223, Flags: "needs-reboot", Releases: [{ Version: "0.68224\r\n" }] },
      { Name: long, DeviceId: ID2, Version: "x".repeat(90), Releases: [{ Version: "2" }] }]);
    const [a, b] = Firmware.parse(text);
    expect(a.name).toBe("Touch Controller Sensor [31m");
    expect(a.current).toBe("68223");
    expect(a.next).toBe("0.68224");
    expect(a.needsReboot).toBe(false);
    expect(b.name.length).toBeLessThanOrEqual(Firmware.NAME_MAX);
    expect(b.name.endsWith("…")).toBe(true);
    expect(b.current.length).toBe(Firmware.VERSION_MAX);
  });

  test("a nameless device still says something", () => {
    expect(Firmware.parse(doc([{ DeviceId: ID, Name: "\u0007", Releases: [{ Version: "2" }] }]))[0].name).toBe("Unnamed device");
  });

  test("the list is capped", () => {
    const many = Array.from({ length: 40 }, (_, i) => ({ Name: "D" + i, DeviceId: i.toString(16).padStart(40, "0"), Version: "1", Releases: [{ Version: "2" }] }));
    expect(Firmware.parse(doc(many)).length).toBe(Firmware.LIST_MAX);
  });
});

describe("commands", () => {
  test("the check needs no root and never prompts", () => {
    const args = Firmware.checkArgs();
    expect(args.slice(4)).toEqual(["fwupdmgr", "get-updates", "--json", "--no-unreported-check", "--no-metadata-check"]);
    expect(args.slice(0, 2)).toEqual(["sh", "-c"]);
    expect(args[2]).toMatch(/^timeout 90 fwupdmgr refresh [^;]*; exec "\$@"$/);
  });

  test("an update runs as its own job, the device id as one argument, never rebooting by itself", () => {
    const args = Firmware.applyArgs("/k/kuwai-job", ID);
    expect(args.slice(0, 5)).toEqual(["/k/kuwai-job", "start", "firmware", ID, "--"]);
    expect(args.slice(5, 8)).toEqual(["fwupdmgr", "update", ID]);
    expect(args).toContain("--no-reboot-check");
    expect(args.filter(a => a === ID).length).toBe(2);
  });

  test("anything but a device id starts nothing", () => {
    expect(Firmware.applyArgs("/k/kuwai-job", "--allow-older")).toEqual([]);
    expect(Firmware.applyArgs("/k/kuwai-job", ID + "; reboot")).toEqual([]);
    expect(Firmware.applyArgs("/k/kuwai-job", null)).toEqual([]);
  });
});

describe("when to check", () => {
  test("only on AC, and not again until it is stale", () => {
    const now = 1_000_000_000_000;
    expect(Firmware.due(0, now, false, false)).toBe(true);
    expect(Firmware.due(0, now, true, false)).toBe(false);
    expect(Firmware.due(now - 60_000, now, false, false)).toBe(false);
    expect(Firmware.due(now - Firmware.STALE_MS, now, false, false)).toBe(true);
    expect(Firmware.due(now - 60_000, now, false, true)).toBe(true);
    expect(Firmware.due(now - 60_000, now, true, true)).toBe(false);
  });
});

describe("a finished update", () => {
  const list = [{ id: ID, name: "system firmware", current: "1", next: "2", needsReboot: true }, { id: ID2, name: "Dock", current: "1", next: "2", needsReboot: false }];

  test("a start that ran or found one running counts as started", () => {
    expect(Firmware.started("{\"ok\":true,\"id\":\"ab\"}")).toBe(true);
    expect(Firmware.started("{\"ok\":false,\"busy\":true}")).toBe(true);
    expect(Firmware.started("{\"ok\":false}")).toBe(false);
    expect(Firmware.started("")).toBe(false);
  });

  test("restart-needed devices ask for one", () => {
    expect(Firmware.outcome({ state: "done", label: ID, code: 0 }, list)).toEqual({ ok: true, restart: true, note: "Restart to finish updating system firmware." });
  });

  test("done, already done, failed, lost", () => {
    expect(Firmware.outcome({ state: "done", label: ID2, code: 0 }, list).note).toBe("Dock firmware is updated.");
    expect(Firmware.outcome({ state: "done", label: ID2, code: 2 }, list).ok).toBe(true);
    const failed = Firmware.outcome({ state: "done", label: ID2, code: 1 }, list);
    expect(failed.ok).toBe(false);
    expect(failed.note).toContain("Try again");
    expect(Firmware.outcome({ state: "lost", label: ID2, code: -1 }, list).note).toContain("stopped before it finished");
    expect(Firmware.outcome({ state: "done", label: "gone", code: 1 }, list).note).toContain("the device");
  });
});
