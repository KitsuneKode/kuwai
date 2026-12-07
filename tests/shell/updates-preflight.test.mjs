import { describe, expect, test } from "bun:test";
import * as Preflight from "../../shell/services/updatesPreflight.mjs";

describe("blockers", () => {
  test("nothing in the way: no blockers, no line", () => {
    expect(Preflight.blockers({})).toEqual([]);
    expect(Preflight.blockers(null)).toEqual([]);
    expect(Preflight.blockedLine([])).toBe("");
  });

  test("low space and low power each block with one plain line", () => {
    const space = Preflight.blockers({ lowSpace: true });
    expect(space.map(b => b.id)).toEqual(["space"]);
    expect(Preflight.blockedLine(space)).toBe("Less than 3 GB free on the system drive. Free some space first.");
    const power = Preflight.blockers({ lowPower: true });
    expect(power[0].tone).toBe("orange");
    expect(Preflight.blockedLine(power)).toContain("Plug in");
  });

  test("both at once: one line that names both", () => {
    const both = Preflight.blockers({ lowSpace: true, lowPower: true });
    expect(both.map(b => b.id)).toEqual(["space", "power"]);
    const line = Preflight.blockedLine(both);
    expect(line).toContain("3 GB");
    expect(line).toContain("30%");
  });

  test("informational notes never block", () => {
    expect(Preflight.blockers({ kernel: true, handedOff: true, news: [{ title: "x" }] })).toEqual([]);
  });
});

describe("before you update", () => {
  test("nothing to know: no notes, no summary", () => {
    expect(Preflight.notes({})).toEqual([]);
    expect(Preflight.summary([])).toBe("");
  });

  test("Arch news first, then the hand-off, then the kernel", () => {
    const list = Preflight.notes({
      kernel: true, handedOff: true, systemName: "Distro",
      news: [{ title: "Manual step for foo", link: "https://archlinux.org/news/foo/" }]
    });
    expect(list.map(n => n.id)).toEqual(["news:0", "handoff", "kernel"]);
    expect(list[0].action).toBe("Read");
    expect(list[0].link).toBe("https://archlinux.org/news/foo/");
    expect(list[1].title).toBe("Distro updates Arch packages");
    expect(list[1].action).toBe("Terminal");
    expect(Preflight.summary(list)).toBe("Manual step for foo · 2 more");
    expect(Preflight.tone(list)).toBe("orange");
  });

  test("one note: its title is the summary", () => {
    const list = Preflight.notes({ kernel: true });
    expect(Preflight.summary(list)).toBe("Includes a new kernel");
    expect(Preflight.tone(list)).toBe("accent");
  });

  test("news titles are plain text, capped; junk entries are dropped", () => {
    const list = Preflight.notes({ news: [null, 3, { title: "" }, { title: "Bad\u0000‮title\n" + "x".repeat(300) }, { title: "No link" }] });
    expect(list.length).toBe(2);
    expect(list[0].title.startsWith("Bad title")).toBe(true);
    expect(list[0].title.length).toBeLessThanOrEqual(Preflight.TITLE_MAX);
    expect(list[0].action).toBe("");
    expect(list[1].title).toBe("No link");
  });

  test("the hand-off without a name still reads", () => {
    expect(Preflight.notes({ handedOff: true })[0].title).toBe("Your system updates Arch packages");
  });

  test("news that isn't a list is ignored", () => {
    expect(Preflight.notes({ news: "oops" })).toEqual([]);
  });
});
