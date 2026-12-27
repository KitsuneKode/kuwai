import { describe, expect, test } from "bun:test";
import * as Disk from "../../shell/services/diskHealth.mjs";

const GB = 1e9;
const disk = (o) => ({ mount: "/", name: "System", total: 194 * GB, used: 150 * GB, free: 30 * GB, pct: 70, limit: 75, perWeek: 0, days: null, ...o });

describe("stateOf", () => {
  test("no limit is unknown, at or past the limit is over, nearly full is critical either way", () => {
    expect(Disk.stateOf(96, null, 2)).toBe("unknown");
    expect(Disk.stateOf(97, null, 2)).toBe("critical");
    expect(Disk.stateOf(98, 80, 2)).toBe("critical");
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
  test("only disks over or near their limit, each saying where to free space", () => {
    const n = Disk.notices([
      disk({ pct: 84 }),
      disk({ mount: "/d", name: "Depot", pct: 60, limit: 80, days: 9, perWeek: 2 * GB }),
      disk({ mount: "/s", name: "Storage", pct: 50, limit: 80, days: 40 }),
    ], []);
    expect(n.map(a => a.id)).toEqual(["disk-trend:/", "disk-trend:/d"]);
    expect(n.every(a => a.level === "warn" && a.panel === "caches")).toBe(true);
    expect(n.map(a => [a.disk, a.step])).toEqual([["/", Disk.STEP.over], ["/d", Disk.STEP.soon]]);
    expect(n[0].title).toBe("System disk at 84%");
    expect(n[0].detail).toBe("Over its 75% limit · 30 GB free");
    expect(n[1].title).toBe("Depot disk at 60%");
    expect(n[1].detail).toBe("Limit in 9 days · +2 GB a week");
  });
  test("a disk the loud alert already names is not repeated", () => {
    expect(Disk.notices([disk({ pct: 95 })], [{ mount: "/", use: 95 }])).toEqual([]);
    expect(Disk.notices([disk({ pct: 84 })], [{ mount: "/", use: 84 }]).length).toBe(1);
  });
  test("no limit, no notice until it is almost full", () => {
    expect(Disk.notices([disk({ limit: null, pct: 90 })], [])).toEqual([]);
    expect(Disk.needsLook([disk({ limit: null, pct: 90 })])).toBe(false);
    expect(Disk.needsLook([disk({ limit: null, pct: 93 })])).toBe(true);
    const n = Disk.notices([disk({ limit: null, pct: 99 })], []);
    expect(n.map(a => [a.level, a.title, a.detail])).toEqual([["crit", "System disk at 99%", "Almost full · 30 GB free"]]);
  });
});

const GiB = 1 << 30;
const today = [
  { mount: "/", name: "System", total: 194388135936, used: 131057143808, free: 53382103040, pct: 71, limit: 75, perWeek: 34681860915, days: 1 },
  { mount: "/home/k/Depot", name: "Depot", total: 213130477568, used: 180806897664, free: 30129967104, pct: 85, limit: 80, perWeek: 395029617049, days: 0 },
  { mount: "/home/k/Storage", name: "Storage", total: 120257945600, used: 91374788608, free: 27638530048, pct: 76, limit: 80, perWeek: 20401094656, days: 1 },
];
const liveToday = [
  { mount: "/", use: 72, free: 53382103040, total: 194388135936, used: 131057143808 },
  { mount: "/home/k/Depot", use: 86, free: 30129475584, total: 213130477568, used: 180807389184 },
  { mount: "/boot", use: 15, free: 918302720, total: 1071628288, used: 153325568 },
  { mount: "/home/k/Storage", use: 77, free: 27638530048, total: 120257945600, used: 91374788608 },
];

describe("the minute's reading over the hourly report", () => {
  test("fresh use and free space replace the report's, by mount", () => {
    const r = Disk.rows(Disk.withLive(today, liveToday));
    expect(r.map(d => d.pct)).toEqual([72, 86, 77]);
    expect(r[1].free).toBe(30129475584);
    expect(r[1].state).toBe("over");
  });
  test("a disk the minute missed keeps the report's numbers", () => {
    expect(Disk.rows(Disk.withLive(today, []))[1].pct).toBe(85);
    expect(Disk.withLive(null, liveToday)).toEqual([]);
  });
  test("freeing space below the limit turns it back the next minute", () => {
    const r = Disk.rows(Disk.withLive([today[1]], [{ mount: "/home/k/Depot", use: 70, free: 6e10, total: 2.13e11, used: 1.5e11 }]));
    expect(r[0].state).toBe("soon");
    const freed = Disk.rows(Disk.withLive([disk({ pct: 72, limit: 75, perWeek: 7 * GB, days: 3 })], [{ mount: "/", use: 55, free: 8e10, total: 194 * GB, used: 106 * GB }]));
    expect(freed[0].state).toBe("ok");
  });
});

describe("shown", () => {
  test("never the boot partition, at most three, the root first", () => {
    const list = [...today, { mount: "/boot", name: "boot", total: 1e9, used: 1e8, free: 9e8, pct: 10, limit: null }];
    expect(Disk.shown(list).map(d => d.name)).toEqual(["System", "Depot", "Storage"]);
    const more = [...today, { mount: "/x", name: "Scratch", total: 1e12, used: 9.8e11, free: 2e10, pct: 98, limit: null }];
    expect(Disk.shown(more).map(d => d.name)).toEqual(["System", "Depot", "Scratch"]);
  });
});

describe("a row's few words", () => {
  const one = o => Disk.rows([disk(o)])[0];
  test("only when it matters", () => {
    expect(Disk.brief(one({ pct: 40 }))).toBe("");
    expect(Disk.brief(one({ pct: 60, days: 9 }))).toBe("Limit in 9 days");
    expect(Disk.brief(one({ pct: 80 }))).toBe("Over its 75% limit");
    expect(Disk.brief(one({ pct: 93 }))).toBe("Almost full");
    expect(Disk.brief(one({ pct: 99, limit: null }))).toBe("Almost full");
  });
  test("one tone per state", () => {
    expect(Disk.level(one({ pct: 40 }))).toBe("");
    expect(Disk.level(one({ pct: 60, days: 9 }))).toBe("warn");
    expect(Disk.level(one({ pct: 80 }))).toBe("warn");
    expect(Disk.level(one({ pct: 94, limit: null }))).toBe("warn");
    expect(Disk.level(one({ pct: 98 }))).toBe("crit");
  });
  test("used says how much of how much", () => {
    expect(Disk.used(one({ pct: 85, total: 213 * GB }))).toBe("85% of 213 GB used");
  });
});

describe("loud", () => {
  test("every disk the minute reads, named by its label, never by its path", () => {
    const a = Disk.loud([{ mount: "/home/k/Depot", use: 94, free: 12e9 }, { mount: "/", use: 50, free: 1e11 }], today);
    expect(a.map(x => [x.id, x.level, x.title, x.detail])).toEqual([["disk:/home/k/Depot", "warn", "Depot disk at 94%", "Almost full · 12 GB free"]]);
    expect(Disk.loud([{ mount: "/mnt/backup", use: 98, free: 1e9 }], [])[0].title).toBe("Backup disk at 98%");
    expect(Disk.loud([{ mount: "/mnt/backup", use: 98, free: 1e9 }], [])[0].level).toBe("crit");
  });
  test("the fullest disk leads, whatever order df lists them in", () => {
    const a = Disk.loud([{ mount: "/", use: 93, free: 9e9 }, { mount: "/home/k/Depot", use: 98, free: 2e9 }, { mount: "/home/k/Storage", use: 95, free: 5e9 }], today);
    expect(a.map(x => x.name)).toEqual(["Depot", "Storage", "System"]);
    expect(a[0].level).toBe("crit");
  });
});

describe("tell: once per rise, kept across restarts", () => {
  const live = Disk.withLive(today, liveToday);
  const alerts = Disk.notices(live, liveToday);

  test("today: Depot over its limit, System and Storage close, told once, Depot first", () => {
    const t = Disk.tell(alerts, live, {});
    expect(t.say.map(a => a.disk)).toEqual(["/home/k/Depot", "/", "/home/k/Storage"]);
    const b = Disk.banner(t.say, live);
    expect(b.title).toBe("3 disks need room");
    expect(b.detail).toBe("Depot: over its 80% limit");
    expect(b.level).toBe("warn");
    expect(t.told).toEqual({ "/": 1, "/home/k/Depot": 2, "/home/k/Storage": 1 });
  });
  test("the same states after a restart say nothing", () => {
    const told = JSON.parse(JSON.stringify(Disk.tell(alerts, live, {}).told));
    const again = Disk.tell(alerts, live, told);
    expect(again.say).toEqual([]);
    expect(again.told).toEqual(told);
  });
  test("a step up is told; a step down is not, and coming back up is not told twice", () => {
    let told = { "/home/k/Depot": 1 };
    let t = Disk.tell(alerts, live, told);
    expect(t.say.map(a => a.disk)).toContain("/home/k/Depot");
    told = t.told;
    const soonOnly = Disk.notices(Disk.withLive([today[1]], [{ mount: "/home/k/Depot", use: 78, free: 4e10, total: 2.13e11, used: 1.66e11 }]), []);
    t = Disk.tell(soonOnly, today, told);
    expect(t.say).toEqual([]);
    expect(t.told["/home/k/Depot"]).toBe(2);
    expect(Disk.tell(alerts, live, t.told).say.map(a => a.disk)).not.toContain("/home/k/Depot");
  });
  test("forgotten only once the disk is well under its limit, so a later rise is told again", () => {
    const freed = Disk.withLive([today[1]], [{ mount: "/home/k/Depot", use: 74, free: 5e10, total: 2.13e11, used: 1.5e11 }]);
    const calmFreed = freed.map(d => ({ ...d, days: null }));
    expect(Disk.tell([], calmFreed, { "/home/k/Depot": 2 }).told).toEqual({});
    const near = freed.map(d => ({ ...d, days: null, }));
    near[0].pct = 77;
    expect(Disk.tell([], Disk.withLive(near, []), { "/home/k/Depot": 2 }).told).toEqual({ "/home/k/Depot": 2 });
  });
  test("a disk with no reading yet keeps what was told", () => {
    expect(Disk.tell([], [], { "/x": 3 }).told).toEqual({ "/x": 3 });
  });
  test("a disk filling past 92 then 97 is told at each", () => {
    const at = use => Disk.loud([{ mount: "/", use, free: 1e9 }], today);
    let t = Disk.tell(at(93), today, { "/": 2 });
    expect(t.say.map(a => a.level)).toEqual(["warn"]);
    t = Disk.tell(at(98), today, t.told);
    expect(t.say.map(a => a.level)).toEqual(["crit"]);
    expect(Disk.tell(at(98), today, t.told).say).toEqual([]);
  });
  test("junk in the kept file is no memory", () => {
    expect(Disk.tell(alerts, live, "junk").say.length).toBe(3);
    expect(Disk.tell(alerts, live, [1, 2]).say.length).toBe(3);
    expect(Disk.tell(alerts, live, { "/": "x" }).say.length).toBe(3);
  });
});

describe("the notch's capsule and the Disks card say the same", () => {
  const list = Disk.withLive(today, liveToday);
  const alerts = Disk.notices(list, liveToday);
  test("the worst disk leads, so the capsule shows Depot over its limit, not System nearing its own", () => {
    expect(alerts.map(a => a.disk)).toEqual(["/home/k/Depot", "/", "/home/k/Storage"]);
    const value = ((alerts[0].title.match(/\d+\s*[%°]/) || [""])[0]).replace(/\s+/g, "");
    expect(value).toBe("86%");
    expect(alerts[0].level).toBe("warn");
  });
  test("each disk's tone and words match between the card and its notice", () => {
    const rows = Disk.shown(list);
    for (const a of alerts) {
      const d = rows.find(r => r.mount === a.disk);
      expect(Disk.level(d)).toBe(a.level);
      expect(a.brief).toBe(Disk.brief(d));
      expect(a.detail.startsWith(Disk.brief(d))).toBe(true);
    }
  });
  test("a disk past 92 % says almost full in both", () => {
    const full = Disk.withLive(today, [{ mount: "/home/k/Depot", use: 95, free: 1e10, total: 2.13e11, used: 2.03e11 }]);
    const d = Disk.shown(full).find(r => r.name === "Depot");
    const loud = Disk.loud([{ mount: "/home/k/Depot", use: 95, free: 1e10 }], full)[0];
    expect(loud.level).toBe(Disk.level(d));
    expect(loud.brief).toBe(Disk.brief(d));
  });
});

describe("the card opens on the disk the capsule leads with", () => {
  test("the worst disk by the notices' own steps, the first on a tie", () => {
    const list = Disk.shown(Disk.withLive(today, liveToday));
    const lead = Disk.notices(list, liveToday)[0];
    expect(list[Disk.worst(list)].mount).toBe(lead.disk);
    expect(Disk.worst(Disk.rows([disk({ pct: 40 }), disk({ mount: "/d", pct: 50 })]))).toBe(0);
    expect(Disk.worst([])).toBe(0);
  });
  test("almost full outranks over its limit; critical outranks both", () => {
    const r = Disk.rows([disk({ pct: 80 }), disk({ mount: "/d", pct: 94, limit: null }), disk({ mount: "/s", pct: 98, limit: null })]);
    expect(r.map(Disk.stepOf)).toEqual([Disk.STEP.over, Disk.STEP.loud, Disk.STEP.critical]);
    expect(Disk.worst(r)).toBe(2);
  });
});

test("space ext4 keeps back is its own part, not room for files", () => {
  expect(Disk.reserved({ total: 194388135936, used: 129497714688, free: 54941532160 })).toBe(194388135936 - 129497714688 - 54941532160);
  expect(Disk.reserved({ total: 1000, used: 600, free: 399 })).toBe(0);
  expect(Disk.reserved({ total: 1000, used: 600, free: 500 })).toBe(0);
});

test("withLive normalizes trailing slashes and never zeroes pct on NaN use", () => {
  const merged = Disk.withLive(
    [disk({ mount: "/home/k/Depot/", pct: 85, limit: 80 })],
    [{ mount: "/home/k/Depot", use: NaN, total: 1000, used: 900, free: 100 }],
  );
  expect(merged[0].pct).toBe(90);
  expect(merged[0].state).toBe("over");
});

test("a disk with no room left is full by name, tells once more than almost full, and offers to free space", () => {
  const depot = "/home/k/Depot";
  const at = (use, free) => Disk.loud([{ mount: depot, use, free }], [{ mount: depot, name: "Depot", total: 2e11, pct: 99 }])[0];
  const full = at(100, 743e6);
  expect([full.title, full.detail, full.brief, full.level]).toEqual(["Depot disk is full", "Saves may fail · 743 MB free", "Full", "crit"]);
  expect([full.action, full.panel, full.disk]).toEqual(["Free space", "caches", depot]);
  expect(at(99, 743e6).title).toBe("Depot disk is full");
  expect(at(99, 4e9).title).toBe("Depot disk at 99%");
  expect(at(97, undefined).title).toBe("Depot disk at 97%");
  expect(Disk.tell([full], [], { [depot]: Disk.STEP.critical }).say.map(a => a.title)).toEqual(["Depot disk is full"]);
  expect(Disk.tell([full], [], { [depot]: Disk.STEP.full }).say).toEqual([]);
  expect(Disk.stepOf(Disk.rows([{ mount: depot, total: 2e11, used: 1.99e11, free: 7e8, pct: 99, limit: 80 }])[0])).toBe(Disk.STEP.full);
});

test("temporary space with room left says nothing, however often it is read", () => {
    for (const pct of [0, 1, 50, 89])
        expect(Disk.notices([disk({ mount: "/tmp", name: "Temporary space", limit: 90, pct, free: 100 - pct })], [])).toEqual([]);
});

test("temporary space warns once at each step until it recovers, including file limits", () => {
    const temp = (pct, name = "Temporary space") => disk({ mount: "/tmp", name, limit: 90, pct, free: 100 - pct });
    const warn = Disk.notices([temp(90)], []);
    expect(warn[0].title).toBe("Temporary space at 90%");
    expect(warn[0].action).toBe("Review");
    const first = Disk.tell(warn, [temp(90)], {});
    expect(first.say.length).toBe(1);
    const full = Disk.notices([temp(100)], []);
    expect(full[0].detail).toContain("may fail");
    const worse = Disk.tell(Disk.notices([temp(97)], []), [temp(97)], first.told);
    expect(worse.say.length).toBe(1);
    const worst = Disk.tell(full, [temp(100)], worse.told);
    expect(worst.say.length).toBe(1);
    expect(Disk.tell(full, [temp(100)], worst.told).say).toEqual([]);
    expect(Disk.tell([], [temp(88)], first.told).told).toEqual(first.told);
    expect(Disk.tell([], [temp(85)], first.told).told).toEqual({});
    expect(Disk.notices([temp(94, "Temporary file count")], [])[0].detail).toContain("6 files");
});
