import { describe, expect, test } from "bun:test";
import * as Disk from "../../shell/services/diskHealth.mjs";

const GB = 1e9;
const disk = (o) => ({ mount: "/", name: "System", total: 194 * GB, used: 150 * GB, free: 30 * GB, pct: 70, limit: 75, perWeek: 0, days: null, ...o });

describe("stateOf", () => {
  test("no limit is unknown, at or past the limit is over", () => {
    expect(Disk.stateOf(99, null, 2)).toBe("unknown");
    expect(Disk.stateOf(75, 75, null)).toBe("over");
    expect(Disk.stateOf(90, 75, 4)).toBe("over");
  });
  test("soon only inside three weeks", () => {
    expect(Disk.stateOf(60, 80, 20)).toBe("soon");
    expect(Disk.stateOf(60, 80, 21)).toBe("ok");
    expect(Disk.stateOf(60, 80, null)).toBe("ok");
  });
});

describe("rows", () => {
  test("drops rows without a mount or a size and recomputes the state", () => {
    const r = Disk.rows([disk({ state: "ok", pct: 84 }), { mount: "" }, { mount: "/x", total: 0 }, null, "junk"]);
    expect(r.length).toBe(1);
    expect(r[0].state).toBe("over");
  });
  test("a negative or missing pace means no forecast", () => {
    expect(Disk.rows([disk({ days: -1 })])[0].days).toBe(null);
    expect(Disk.rows([disk({ days: undefined })])[0].days).toBe(null);
  });
  test("anything that isn't a list is no disks", () => {
    expect(Disk.rows(undefined)).toEqual([]);
    expect(Disk.rows({ length: 2 })).toEqual([]);
  });
});

describe("words", () => {
  test("a row says the pace, the growth and what is free", () => {
    expect(Disk.line(Disk.rows([disk({ pct: 60, days: 12, perWeek: 3 * GB })])[0])).toBe("At its 75% limit in 12 days · +3 GB a week · 30 GB free");
    expect(Disk.line(Disk.rows([disk({ pct: 80 })])[0])).toBe("Over its 75% limit · 30 GB free");
    expect(Disk.line(Disk.rows([disk({ pct: 40 })])[0])).toBe("Steady · limit 75% · 30 GB free");
    expect(Disk.line(Disk.rows([disk({ limit: null })])[0])).toBe("30 GB free");
  });
  test("one day reads as a day", () => {
    expect(Disk.pace(Disk.rows([disk({ days: 0 })])[0])).toBe("At its 75% limit in a day");
  });
});

describe("notices", () => {
  test("only disks over or near their limit, and quietly", () => {
    const n = Disk.notices([
      disk({ pct: 84 }),
      disk({ mount: "/d", name: "Depot", pct: 60, limit: 80, days: 9, perWeek: 2 * GB }),
      disk({ mount: "/s", name: "Storage", pct: 50, limit: 80, days: 40 }),
    ], []);
    expect(n.map(a => a.id)).toEqual(["disk-trend:/", "disk-trend:/d"]);
    expect(n.every(a => a.quiet === true && a.level === "warn")).toBe(true);
    expect(n[0].title).toBe("System disk at 84%, over its 75% limit");
    expect(n[1].title).toBe("Depot disk reaches its limit in 9 days");
    expect(n[1].detail).toBe("60% now · +2 GB a week");
  });
  test("a disk the loud alert already names is not repeated", () => {
    expect(Disk.notices([disk({ pct: 95 })], [{ mount: "/", use: 95 }])).toEqual([]);
    expect(Disk.notices([disk({ pct: 84 })], [{ mount: "/", use: 84 }]).length).toBe(1);
  });
  test("no limit, no notice", () => {
    expect(Disk.notices([disk({ limit: null, pct: 99 })], [])).toEqual([]);
    expect(Disk.needsLook([disk({ limit: null, pct: 99 })])).toBe(false);
    expect(Disk.needsLook([disk({ pct: 99 })])).toBe(true);
  });
});
