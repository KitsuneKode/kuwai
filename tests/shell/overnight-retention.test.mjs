import { describe, expect, test } from "bun:test";
import { mkdtempSync, readdirSync, readFileSync, truncateSync, utimesSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { spawnSync } from "node:child_process";
import { functions } from "../helpers/qml.mjs";
import { surface } from "../helpers/surfaces.mjs";
import * as Sizes from "../../shell/services/sizes.mjs";
import * as DiskHealth from "../../shell/services/diskHealth.mjs";

const read = (p) => readFileSync(new URL("../../" + p, import.meta.url), "utf8");

describe("saver overnight retention and hidden work", () => {
  test("Screensaver skips off/blanked outputs, clears photoPaths on hide/style change, and publishes longDark", () => {
    const qml = read("shell/modules/screensaver/Screensaver.qml");
    expect(qml).toContain('active: (root.showing || root.level > 0) && !Saver.isOutputOff(slot.modelData ? slot.modelData.name : "")');
    expect(qml).toContain("onLongDarkChanged: Saver.longDark = showing && longDark");
    expect(qml).toContain("Saver.longDark = showing && longDark;");
    expect(qml).toContain('readonly property bool wantPhotos: showing && style === "photos"');
    expect(qml).toContain("onWantPhotosChanged: if (!wantPhotos && (photoPaths.length > 0 || photosListed)) { photoPaths = []; photosListed = false; }");
    expect(read("shell/services/Saver.qml")).toContain("property bool longDark: false");
  });

  test("SaverFace unloads still Image and pauses ClockGround during longDark", () => {
    const qml = read("shell/modules/screensaver/SaverFace.qml");
    expect(qml).toMatch(/Loader \{\s*id: stillLoader[\s\S]*?active: face\.still !== "" && !face\.longDark/);
    expect(qml).toMatch(/Rectangle \{\s*visible: !face\.longDark/);
    expect(qml).toMatch(/ClockGround \{[\s\S]*?active: face\.showing && !face\.longDark && face\.still !== ""/);
  });

  test("SaverClock and SaverEvent skip event scans and chip formatting in dark mode and slow dark burn-in drift", () => {
    const ev = read("shell/modules/screensaver/SaverEvent.qml");
    expect(ev).toContain("property bool active: true");
    expect(ev).toContain('readonly property var event: !active || choice === "off" ? null : Calendar.nextAfter(now, Logic.windowMs)');

    const clock = read("shell/modules/screensaver/SaverClock.qml");
    expect(clock).toContain("active: face.showing && !face.dark");
    expect(clock).toContain("face.dark ? 45000 * 4 : 45000 + Math.random() * 30000");
    expect(clock).toContain("!face.dark && Weather.ok ?");
    expect(clock).toContain("!face.dark && Media.playing && Media.active ?");
  });
});

describe("long-session service work suppression and deduplication", () => {
  test("Alerts pauses while Saver.showing and avoids redundant active/shown reassignments", () => {
    const qml = read("shell/services/Alerts.qml");
    expect(qml).toContain("readonly property bool paused: Saver.sessionAway");
    expect(qml).toContain("running: !root.paused");
    expect(qml).toContain("if (JSON.stringify(out) !== JSON.stringify(root.last))");

    const s = functions("shell/services/Alerts.qml", ["commit", "tellDisks"], {
      active: [], shown: {}, hot: 0, batteryLow: false, banner: null, diskTold: {}, quiet: false,
      keepDisks() {}, Moments: { settled: true, now: null, card: null },
      bannerFor: { restart() {} }, Screens: { focusedName: "" }, Sizes, DiskHealth,
    });
    const GB = 1048576;
    const calm = { MemTotal: 24 * GB, MemAvailable: 14 * GB };
    const prevActive = s.active;
    const prevShown = s.shown;
    s.commit(calm);
    expect(s.active).toBe(prevActive);
    expect(s.shown).toBe(prevShown);

    const hotSample = { MemTotal: 24 * GB, MemAvailable: 2 * GB };
    s.commit(hotSample);
    const firstActive = s.active;
    const firstShown = s.shown;
    expect(firstActive.length).toBe(1);
    s.commit(hotSample);
    expect(s.active).toBe(firstActive);
    expect(s.shown).toBe(firstShown);
  });

  test("Kittymux, Agents, T3Code, Limits, Updates, and Moments suspend polling/watchers while saver is showing", () => {
    const km = read("shell/services/Kittymux.qml");
    expect(km).toContain("readonly property bool away: Saver.sessionAway");
    expect(km).toContain("running: !root.away && (root.live || root.tabsLive)");
    expect(km).toContain("watchChanges: !root.away");
    expect(km).toContain("running: root.away && root.available && !root.feedPinned && root.live");
    expect(km).toContain("interval: root.away ? 60000 : 20000");
    expect(km).toContain("if (raw === root.lastInboxText) return;");
    expect(km).toContain("if (raw === root.lastTabsText) return;");
    expect(km).toContain("if (text !== root.lastRowsText)");

    const ag = read("shell/services/Agents.qml");
    expect(ag).toContain("readonly property bool away: Saver.sessionAway");
    expect(ag).toContain("running: !root.away && !root.desktopPinned");
    const agFn = functions("shell/services/Agents.qml", ["applyDesktop"], { desktopFeed: [], lastDesktopJson: "" });
    agFn.applyDesktop([{ id: "a1", state: "working" }]);
    const firstFeed = agFn.desktopFeed;
    agFn.applyDesktop([{ id: "a1", state: "working" }]);
    expect(agFn.desktopFeed).toBe(firstFeed);

    const t3 = read("shell/services/T3Code.qml");
    expect(t3).toContain("readonly property bool away: Saver.sessionAway");

    const lim = read("shell/services/Limits.qml");
    expect(lim).toContain("readonly property bool away: Saver.sessionAway");
    expect(lim).toContain("running: !root.away && (root.exhausted.length > 0 || root.quotaApproaching.length > 0 || root.panelShown || root.centerShown)");
    expect(lim).toContain("const providersChanged = nextJson !== root.lastProvidersJson;");

    const upd = read("shell/services/Updates.qml");
    expect(upd).toContain("readonly property bool away: Saver.sessionAway");
    expect(upd).toContain("interval: 120 * 1000; running: !root.away; repeat: true");

    const mom = read("shell/services/Moments.qml");
    expect(mom).toContain("running: !Saver.sessionAway && Calendar.events.length > 0");
  });

  test("PanelCache and Clipboard release transient caches on away and idle cooldown", () => {
    const pc = read("shell/services/PanelCache.qml");
    expect(pc).toContain("readonly property bool away: Saver.sessionAway");
    expect(pc).toContain("onAwayChanged: if (away) clear()");
    expect(pc).toContain("Caches.putTimed");
    expect(pc).toContain("Caches.pruneTimed");

    const clip = read("shell/services/Clipboard.qml");
    expect(clip).toContain("readonly property bool away: Saver.sessionAway");
    expect(clip).toContain("onAwayChanged: if (away && !open) coolCaches()");
    expect(clip).toContain("onTriggered: root.coolCaches()");
  });

  test("art fetch keeps the newest 50 MiB including a file exactly at the limit", () => {
    const media = read("shell/services/Media.qml");
    const limit = Number(media.match(/readonly property int artCacheMaxBytes: (\d+)/)[1]);
    expect(limit).toBe(50 * 1024 * 1024);
    const command = media.split("id: artFetch")[1].split("command: ")[1].split("onExited:")[0].trim();
    const argv = new Function("root", "file", "want", "return " + command);
    const dir = mkdtempSync(tmpdir() + "/art-");
    const now = Date.now() / 1000;
    writeFileSync(dir + "/old", "a");
    utimesSync(dir + "/old", now, now - 120);
    writeFileSync(dir + "/recent", "");
    truncateSync(dir + "/recent", limit - 1);
    utimesSync(dir + "/recent", now, now - 60);
    const args = argv({ artCache: dir, artCacheMaxBytes: limit }, dir + "/new", "https://example.invalid/art");
    expect(args.at(-1)).toBe(String(limit));
    expect(args[2]).toContain('"$4"');
    args[2] = 'curl() { while [ "$1" != -o ]; do shift; done; printf x > "$2"; }\n' + args[2];
    const result = spawnSync(args[0], args.slice(1), { env: { PATH: "/usr/bin:/bin", HOME: dir } });
    expect(result.status).toBe(0);
    expect(readdirSync(dir).sort()).toEqual(["new", "recent"]);
  });

  test("active hotpaths throttle flow/visualizer cadence, park idle kuwai-usage, and scope voxtype reclamation", () => {
    const target = read("shell/modules/voxtype/VoxTarget.qml");
    expect(target).toContain("if (accumMs < Theme.saverFrameMs / 2) return;");

    expect(read("shell/config/Theme.qml")).toContain("readonly property int meterFrameMs: 66");
    const rest = surface("shell/modules/island/IslandRest.qml");
    expect(rest).toContain("!rest.bar.screenFullscreen");
    expect(rest).toContain("running: restPeak.enabled; interval: Theme.meterFrameMs; repeat: true");
    expect(rest).toContain("if (moved) restMediaWave.shown = next;");

    const mediaPanel = surface("shell/modules/island/MediaPanel.qml");
    expect(mediaPanel).toContain("running: peak.enabled; interval: Theme.meterFrameMs; repeat: true");
    expect(mediaPanel).toContain("if (moved) wave.shown = next;");

    const lim = read("shell/services/Limits.qml");
    expect(lim).toContain("readonly property bool readerActive:");
    expect(lim).toContain("id: readerPark");
    expect(lim).toContain("if (root.parked) return;");

    const vox = read("shell/modules/voxtype/VoxtypeHost.qml");
    expect(vox).toContain('pgrep -u "$(id -u)" -f "^qs -p .*/voxtype/quickshell$"');
    expect(vox).toContain('pgrep -u "$(id -u)" -f "/voxtype-audio-bridge$"');
    expect(vox).toContain('pkill -u "$(id -u)" -f "^qs -p .*/voxtype/quickshell$"');
  });
});
