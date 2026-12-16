import { describe, expect, test } from "bun:test";
import { readFileSync } from "node:fs";
import { functions } from "../helpers/qml.mjs";
import { RAIL_ORDER } from "../../shell/services/notchKeys.mjs";

const read = p => readFileSync(new URL("../../" + p, import.meta.url), "utf8");

describe("unified pullable, hoverable, non-destructive split capsules", () => {
  const pillSrc = read("shell/modules/island/SplitPill.qml");
  const capsSrc = read("shell/modules/island/SplitCapsules.qml");
  const hoverSrc = read("shell/modules/island/SplitHoverCard.qml");
  const splitSrc = read("shell/modules/island/IslandSplit.qml");

  test("SplitPill makes every capsule uniformly pullable down via pullOpen()", () => {
    expect(pillSrc).toContain("property bool pullable: true");
    expect(pillSrc).toContain("function pullOpen(");
    expect(pillSrc).toContain("pill.pullOpen()");
    expect(pillSrc).toContain('if (name === "caffeine") { Notifs.openControls(');
    expect(pillSrc).toContain('if (name === "shelf") { Island.shelfShow(');
    expect(pillSrc).toContain('if (name === "min") { split.pinHoverCard("min"); return; }');
    expect(pillSrc).toContain('if (name === "custom") { split.pinHoverCard("custom"); return; }');
  });

  test("every capsule has right-click quick actions and shelf swipe-up is non-destructive", () => {
    const blocks = ["musicPill", "agentsPill", "sysPill", "updatesPill", "caffeinePill", "calcPill", "shelfPill", "customPill", "limitsPill", "minPill"];
    for (let i = 0; i < blocks.length; i++) {
      const start = capsSrc.indexOf("id: " + blocks[i]);
      const end = i + 1 < blocks.length ? capsSrc.indexOf("id: " + blocks[i + 1]) : capsSrc.length;
      const chunk = capsSrc.slice(start, end);
      expect(chunk).toContain("hasAlt: true");
      expect(chunk).toContain("onAltActivated:");
    }
    const shelfStart = capsSrc.indexOf("id: shelfPill");
    const shelfEnd = capsSrc.indexOf("id: customPill");
    const shelfChunk = capsSrc.slice(shelfStart, shelfEnd);
    expect(shelfChunk).toContain("split.shelfHiddenKey = split.shelfKey");
    expect(shelfChunk).not.toContain("Island.shelfClear()");
  });

  test("calc and shelf have hover-card, glyphFor, stateFor, and keyboard rail support", () => {
    expect(splitSrc).toContain('calc: "\\u{f00ec}"');
    expect(splitSrc).toContain('shelf: "\\u{f0757}"');
    expect(splitSrc).toContain('if (k === "calc") return Island.calcPin');
    expect(splitSrc).toContain('if (k === "shelf") return Island.shelfFiles.length');
    expect(splitSrc).toContain('if (k === "calc") return calcPill.shown');
    expect(splitSrc).toContain('if (k === "shelf") return shelfPill.shown');
    expect(splitSrc).toContain('else if (k === "shelf") { had = shelfMasked; shelfHiddenKey = ""; }');
    expect(hoverSrc).toContain('readonly property bool isCalc: kind === "calc"');
    expect(hoverSrc).toContain('readonly property bool isShelf: kind === "shelf"');
    expect(hoverSrc).toContain("else if (isShelf) Island.shelfClear();");
    expect(RAIL_ORDER).toContain("calc");
    expect(RAIL_ORDER).toContain("shelf");
  });

  test("UserCapsules.activate(name) selects the named capsule rather than ignoring its argument", () => {
    const opened = [];
    const ran = [];
    const uc = functions("shell/services/UserCapsules.qml", ["activate"], {
      items: [
        { name: "first", url: "https://first.example" },
        { name: "second", run: ["echo", "hi"] }
      ],
      latest: { name: "first", url: "https://first.example" },
      Links: { safeLink: u => u.startsWith("https://") },
      Apps: { open: u => opened.push(u), run: a => ran.push(a) }
    });
    uc.activate("second");
    expect(ran).toEqual([["echo", "hi"]]);
    expect(opened).toEqual([]);
    uc.activate();
    expect(opened).toEqual(["https://first.example"]);
  });
});

describe("IslandRest uniform pull-down for active notch slots", () => {
  test("pullDown routes soonLabel, caffeineIcon, timer, meet, rec, vox, update, shazam, and fallback", () => {
    const events = [];
    const makeItem = (visible, hit) => ({
      visible, width: 40, height: 20,
      mapFromItem: () => hit ? { x: 10, y: 10 } : { x: 200, y: 200 }
    });
    const runPull = (opts) => {
      events.length = 0;
      const scope = functions("shell/modules/island/IslandRest.qml", ["overItem", "pullDown"], {
        Theme: { s1: 4 },
        soonLabel: makeItem(!!opts.soon, !!opts.soon),
        caffeineIcon: makeItem(!!opts.caffeine, !!opts.caffeine),
        meetAside: makeItem(!!opts.meetAside, !!opts.meetAside),
        actChip: makeItem(true, !!opts.overAct),
        trailingBox: makeItem(true, false),
        rest: {
          bar: { screenName: "DP-1" },
          musicSides: !!opts.musicSides,
          overMusic: () => !!opts.musicSides,
          compact: !!opts.compact,
          activity: opts.activity || "",
          width: 300
        },
        Island: {
          open: (p, s) => events.push(["island", p, s]),
          summonAuth: s => events.push(["auth", s])
        },
        Notifs: {
          centerOpen: false,
          openControls: (_m, _v, s) => events.push(["controls", s]),
          toggleCenter: (t, _v, s) => events.push(["center", t, s])
        },
        Meeting: { openOn: s => events.push(["meet", s]) },
        Clipboard: { recordKey: () => events.push(["rec"]) },
        DictationLive: { phase: "live", bringBack: () => events.push(["vox-back"]), open: s => events.push(["vox", s]) },
        Activities: { shazamOpen: s => events.push(["shazam", s]) }
      });
      scope.pullDown(opts.x || 20, 10);
      return events.slice();
    };

    expect(runPull({ soon: true })).toEqual([["island", "calendar", "DP-1"]]);
    expect(runPull({ caffeine: true })).toEqual([["controls", "DP-1"]]);
    expect(runPull({ activity: "timer", compact: true })).toEqual([["island", "timer", "DP-1"]]);
    expect(runPull({ activity: "meet", compact: true })).toEqual([["meet", "DP-1"]]);
    expect(runPull({ activity: "rec", compact: true })).toEqual([["rec"]]);
    expect(runPull({ activity: "vox", compact: true })).toEqual([["vox", "DP-1"]]);
    expect(runPull({ activity: "update", overAct: true })).toEqual([["island", "updates", "DP-1"]]);
    expect(runPull({ activity: "shazam", compact: true })).toEqual([["shazam", "DP-1"]]);
    expect(runPull({ activity: "", x: 250 })).toEqual([["center", "controls", "DP-1"]]);
    expect(runPull({ activity: "", x: 40 })).toEqual([["center", "notifications", "DP-1"]]);
  });
});
