import { expect, test } from "bun:test";
import { LIST, changes, parse, usb } from "../../shell/services/drives.mjs";

const bytes = (/** @type {number} */ n) => n + " B";
const stick = { path: "/dev/sda", type: "disk", tran: "usb", hotplug: true, rm: true, size: 64, label: null, vendor: "SanDisk ", model: "Ultra", mountpoints: [null],
    children: [{ path: "/dev/sda1", type: "part", label: "PHOTOS", mountpoints: ["/run/media/me/PHOTOS"] }] };

test("a USB stick is named by its label, and mounted when any part is", () => {
    expect(usb([stick], bytes)).toEqual([{ path: "/dev/sda", title: "PHOTOS", size: "64 B", removable: true, mounted: true, part: "/dev/sda1" }]);
});

test("a drive without a label takes its maker's name, and one with nothing is still a drive", () => {
    expect(usb([{ ...stick, children: [] }], bytes)[0]).toMatchObject({ title: "SanDisk Ultra", mounted: false, part: "/dev/sda" });
    expect(usb([{ path: "/dev/sdb", type: "disk", tran: "usb", hotplug: true }], bytes)[0]).toMatchObject({ title: "USB Drive", removable: false, mounted: false });
    expect(usb([{ ...stick, label: "WHOLE", children: undefined }], bytes)[0].title).toBe("WHOLE");
});

test("the disks inside the computer are not cards", () => {
    expect(usb([{ path: "/dev/nvme0n1", type: "disk", tran: "nvme", hotplug: false }, { path: "/dev/loop0", type: "loop" }], bytes)).toEqual([]);
});

test("what was plugged in and pulled out", () => {
    const now = usb([stick], bytes);
    expect(changes([], now)).toEqual({ added: now, gone: [] });
    expect(changes(now, [])).toEqual({ added: [], gone: now });
    expect(changes(now, usb([{ ...stick, size: 1 }], bytes))).toEqual({ added: [], gone: [] });
});

test("a list that can't be read says nothing", () => {
    expect(parse("lsblk: no")).toBeNull();
    expect(parse("{}")).toEqual([]);
});

test.skipIf(!Bun.which("lsblk"))("partitions come listed under their drive", () => {
    const text = Bun.spawnSync(LIST).stdout.toString();
    const all = parse(text) || [];
    expect(all.some(d => d.type === "part")).toBe(false);
    expect(LIST[4].split(",")[0]).toBe("NAME");
});
