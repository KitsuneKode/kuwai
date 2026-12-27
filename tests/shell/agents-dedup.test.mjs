import { describe, expect, test } from "bun:test";
import { readFileSync } from "node:fs";
import { functions } from "../helpers/qml.mjs";

const read = f => readFileSync(new URL("../../shell/" + f, import.meta.url), "utf8");
const panel = read("modules/island/AgentsPanel.qml");
const banner = read("modules/island/AlertBanner.qml");
const NUM_RADIUS = /\bradius:\s*(?:[5-9]|\d{2,})(?:\.\d+)?\b(?!\s*[*/+-])/;

describe("Agents panel", () => {
  test("listening ports live in System → Ports, not in a card here", () => {
    expect(panel).not.toContain("portsCard");
    expect(panel).not.toContain("local server");
    expect(panel).not.toContain('"All ports"');
    expect(panel).not.toMatch(/\bRunning\./);
    expect(read("modules/island/RunningDetail.qml")).toContain("Running.openPort");
  });
  test("Usage at the foot only outside the strip, where it isn't already a tab", () => {
    expect(panel).toContain("readonly property bool usage: !ap.inStrip");
    expect(panel).toContain("visible: footRow.usage");
    expect(read("services/sections.mjs")).toContain('{ id: "usage", label: "Usage"');
  });
  test("Done is always per run and reversible", () => {
    expect(panel).not.toContain("Mark all read");
    expect(panel).toContain("Agents.remember(r.runKey)");
    expect(panel).toContain("onClicked: Agents.undo()");
    const agents = read("services/Agents.qml");
    const look = agents.slice(agents.indexOf("function look(keys)"), agents.indexOf("id: lookedFile"));
    expect(look).toContain("Inbox.changeAll(seenKeys, keys, true)");
    expect(agents).not.toContain("lookedAt = Date.now()");
    expect(look).not.toMatch(/doneKeys|finish\(|remember\(/);
  });
  test("radii come from Theme", () => {
    expect(panel).not.toMatch(NUM_RADIUS);
    expect(panel).toContain("radius: Theme.r3");
  });
});

function alerts(extra) {
  return functions("shell/services/Alerts.qml", ["updateNote", "tellUpdates", "toldData", "say"], Object.assign({
    bigBatch: 15, banner: null, written: null, parked: false,
    Updates: { total: 1, manualNews: [] }, Settings: { updatesAnnounce: true }, Moments: { settled: true, now: null, card: null }, Notifs: { fullscreenNow: false, fullscreenLevelOk: () => true },
    updateKeys: ["htop@3.4"],
    told: { settled: true, body: "{}", text() { return this.body; }, setText(t) { this.body = t; } },
    tellLater: { interval: 4000, restart() {} }, bannerFor: { restart() {} }
  }, extra || {}));
}

describe("update notes", () => {
  test("a delayed history load cannot announce an already seen update", () => {
    const s = alerts({ updateKeys: ["linux@1"] });
    s.told.settled = false;
    s.tellUpdates();
    expect(s.banner).toBeNull();
    s.told.body = JSON.stringify({ keys: ["linux@1"] });
    s.told.settled = true;
    s.tellUpdates();
    expect(s.banner).toBeNull();
  });
  test("one routine update stays with the island's quiet pill", () => {
    const s = alerts();
    expect(s.updateNote(1, ["htop@3.4"], {}, [])).toBeNull();
    s.tellUpdates();
    expect(s.banner).toBeNull();
    expect(s.told.body).toBe("{}");
  });
  test("routine ones are never marked told, so they count toward the next note", () => {
    const keys = Array.from({ length: 15 }, (_, i) => "p" + i + "@1");
    const s = alerts({ Updates: { total: 15, manualNews: [] }, updateKeys: keys });
    s.tellUpdates();
    expect(s.banner.title).toBe("15 updates available");
    expect(s.banner.level).toBe("info");
    expect(JSON.parse(s.told.body).keys).toEqual(keys);
  });
  test("over a film an update note waits untold until the film ends", () => {
    const keys = Array.from({ length: 15 }, (_, i) => "p" + i + "@1");
    const s = alerts({ Updates: { total: 15, manualNews: [] }, updateKeys: keys, Notifs: { fullscreenNow: true, fullscreenLevelOk: level => level !== "info" } });
    s.tellUpdates();
    expect(s.banner).toBeNull();
    expect(s.told.body).toBe("{}");
    s.Notifs = { fullscreenNow: false, fullscreenLevelOk: () => true };
    s.tellUpdates();
    expect(s.banner.title).toBe("15 updates available");
  });
  test("a big batch, a kernel or Arch news asking for a step are worth one", () => {
    const s = alerts();
    expect(s.updateNote(14, Array.from({ length: 14 }, (_, i) => "p" + i), {}, [])).toBeNull();
    expect(s.updateNote(3, ["htop@3.4", "linux@6.12.1"], {}, []).title).toBe("A new kernel is ready");
    expect(s.updateNote(3, ["linux-zen@6.12"], {}, []).level).toBe("info");
    expect(s.updateNote(1, ["linux-firmware@2026"], {}, [])).toBeNull();
    const news = s.updateNote(1, ["htop@3.4"], {}, ["glibc needs a manual step"]);
    expect(news.level).toBe("warn");
    expect(news.action).toBe("Read");
    expect(s.updateNote(1, ["htop@3.4"], { news: ["glibc needs a manual step"] }, ["glibc needs a manual step"])).toBeNull();
  });
  test("crossing the batch size tells once, resets below threshold, retains seen kernels across news, handles malformed JSON & 265-pkg batches, and announces news at 0 packages", () => {
    const s = alerts();
    expect(s.updateNote(16, ["new@1"], { n: 10 }, [])).not.toBeNull();
    expect(s.updateNote(17, ["newer@1"], { n: 16 }, [])).toBeNull();
    expect(s.updateNote(16, [], { n: 16 }, [])).toBeNull();
    expect(s.updateNote(1, ["htop@1"], { news: 42 }, ["manual step"]).level).toBe("warn");

    const sNull = alerts({ told: { settled: true, body: "null", text() { return this.body; }, setText(t) { this.body = t; } } });
    expect(sNull.toldData()).toEqual({ at: 0, keys: [], n: 0, news: [] });
    expect(() => sNull.tellUpdates()).not.toThrow();

    const keys15 = Array.from({ length: 15 }, (_, i) => "p" + i + "@1");
    const sDrop = alerts({ Updates: { total: 15, manualNews: [] }, updateKeys: keys15 });
    sDrop.tellUpdates();
    expect(sDrop.banner.title).toBe("15 updates available");
    sDrop.banner = null;
    sDrop.Updates.total = 14;
    sDrop.updateKeys = keys15.slice(0, 14);
    sDrop.tellUpdates();
    expect(JSON.parse(sDrop.told.body).n).toBe(14);
    const saved = JSON.parse(sDrop.told.body);
    saved.at = Date.now() - 60 * 60 * 1000;
    sDrop.told.body = JSON.stringify(saved);
    sDrop.Updates.total = 15;
    sDrop.updateKeys = keys15.slice();
    sDrop.tellUpdates();
    expect(sDrop.banner.title).toBe("15 updates available");

    const keys265 = Array.from({ length: 265 }, (_, i) => "pkg" + i + "@1");
    const sBig = alerts({ Updates: { total: 265, manualNews: [] }, updateKeys: keys265 });
    sBig.tellUpdates();
    expect(sBig.banner.title).toBe("265 updates available");
    sBig.banner = null;
    const savedBig = JSON.parse(sBig.told.body);
    savedBig.at = Date.now() - 60 * 60 * 1000;
    sBig.told.body = JSON.stringify(savedBig);
    sBig.tellUpdates();
    expect(sBig.banner).toBeNull();

    const sKern = alerts({ Updates: { total: 1, manualNews: [] }, updateKeys: ["linux@6.12.1"] });
    sKern.tellUpdates();
    expect(sKern.banner.title).toBe("A new kernel is ready");
    sKern.banner = null;
    const oldAt = JSON.parse(sKern.told.body);
    oldAt.at = Date.now() - 60 * 60 * 1000;
    sKern.told.body = JSON.stringify(oldAt);
    sKern.Updates.total = 0;
    sKern.updateKeys = [];
    sKern.Updates.manualNews = [{ title: "glibc manual step" }];
    sKern.tellUpdates();
    expect(sKern.banner.level).toBe("warn");
    expect(sKern.banner.title).toBe("An update needs a manual step");
    sKern.banner = null;
    const afterNews = JSON.parse(sKern.told.body);
    afterNews.at = Date.now() - 60 * 60 * 1000;
    sKern.told.body = JSON.stringify(afterNews);
    sKern.Updates.total = 1;
    sKern.updateKeys = ["linux@6.12.1"];
    sKern.tellUpdates();
    expect(sKern.banner).toBeNull();
  });
  test("an info note looks calm and action button uses primary text for contrast", () => {
    expect(banner).toContain('readonly property bool calm: !!alert && alert.level === "info"');
    expect(banner).toContain("calm ? Theme.accent : Theme.orange");
    expect(banner).not.toMatch(/"info"\s*\?\s*Theme\.(accent|orange)/);
    expect(banner).toContain("banner.calm ? Theme.wash(3)");
    expect(banner).toContain("Theme.edge(2)");
    expect(banner).toContain("color: Theme.textPrimary");
    expect(banner).not.toMatch(NUM_RADIUS);
    expect(banner).toContain("Theme.sp(72)");
  });
});
