import { expect, test } from "bun:test";
import { LIST, actions, answer, arrived, changes, left, parse, safe, usb, why, without, writing } from "../../shell/services/drives.mjs";
import { markOf } from "../../shell/services/tileMarks.mjs";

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

test("an encrypted stick is still named, and mounted once unlocked", () => {
    const part = { path: "/dev/sda1", type: "part", mountpoints: [null], children: [{ path: "/dev/mapper/x", type: "crypt", label: "SAFE", mountpoints: ["/run/media/me/SAFE"] }] };
    expect(usb([{ ...stick, children: [part] }], bytes)[0]).toMatchObject({ title: "SAFE", mounted: true, part: "/dev/sda1" });
});

test("the card opens the drive, and its button ejects it", () => {
    const d = usb([stick], bytes)[0], did = /** @type {string[]} */ ([]);
    const c = arrived(d, "green", x => did.push("open " + x.title), x => did.push("eject " + x.title));
    c.open(); c.act.run();
    expect(did).toEqual(["open PHOTOS", "eject PHOTOS"]);
    expect(c).toMatchObject({ title: "PHOTOS", state: "Connected", detail: "64 B", gone: false });
    expect(safe(d, "green")).toMatchObject({ key: c.key, state: "Safe to unplug" });
    expect(writing(d, "orange")).toMatchObject({ key: c.key, detail: "Don’t unplug yet" });
    expect(left(d, "orange")).toMatchObject({ gone: true, detail: "Removed without ejecting" });
    expect(left({ ...d, mounted: false }, "grey").detail).toBe("");
});

test("the launcher offers both, each with its own mark", () => {
    const did = /** @type {string[]} */ ([]);
    const rows = actions(usb([stick], bytes), d => did.push("eject " + d.path), d => did.push("open " + d.path));
    expect(rows.map(r => [r.name, markOf({ kind: "action", action: r }).icon])).toEqual([["Eject PHOTOS", "eject"], ["Open PHOTOS", "usb"]]);
    rows.forEach(r => r.run());
    expect(did).toEqual(["eject /dev/sda", "open /dev/sda"]);
    expect(actions([], () => {}, () => {})).toEqual([]);
});

test("why a drive would not go, in words", () => {
    expect(why(answer('{"ok": false, "why": "busy", "apps": ["krita"]}'))).toBe("krita is still using it");
    expect(why(answer('{"ok": false, "why": "busy", "apps": ["a", "b", "c", "d"]}'))).toBe("a, b, c are still using it");
    expect(why(answer("Traceback"))).toBe("It is still connected");
    expect(answer('{"ok": true, "at": "/x"}')).toEqual({ ok: true, at: "/x" });
    expect(without({ "/dev/sda": true, "/dev/sdb": true }, ["/dev/sda"])).toEqual({ "/dev/sdb": true });
});
