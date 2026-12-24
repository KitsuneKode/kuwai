import { describe, expect, test } from "bun:test";
import { readFileSync } from "node:fs";
import { MAX_W, MAX_H, trackKey, sourceWindow, windowAddress, privateWindow, allowed, hasArt, wantsCapture, stillFits, stillSize, videoKind, captionArgs, captionWords } from "../../shell/services/mediaFrame.mjs";
import { blankCode } from "../helpers/qmlsource.mjs";
import { functions } from "../helpers/qml.mjs";
import { surface } from "../helpers/surfaces.mjs";

const read = path => readFileSync(new URL(`../../${path}`, import.meta.url), "utf8");
const art = blankCode(read("shell/components/ArtImage.qml"));
const service = blankCode(read("shell/services/MediaFrame.qml"));

const tab = { dbusName: "org.mpris.MediaPlayer2.zen.instance_1_42", identity: "Zen", trackTitle: "Episode 3 - The Bridge", metadata: { "xesam:url": "https://www.youtube.com/watch?v=abc" } };
const win = { address: "0x55ab12", title: "Episode 3 - The Bridge - YouTube — Zen Browser", lastIpcObject: { class: "zen", initialClass: "zen" } };
const open = {};
const base = { key: trackKey(tab, false), settled: true, gate: open, player: tab, window: win, stillKey: "", failedKey: "" };

describe("Now Playing video controls", () => {
    test("recognize a browser video from its title, URL or wide artwork, not every audio tab", () => {
        expect(videoKind({ identity: "Chrome", trackTitle: "The Newsroom S1 Episode 2 on JioHotstar" }, false)).toBe("chrome");
        expect(videoKind(tab, false)).toBe("firefox");
        expect(videoKind({ identity: "Mozilla Firefox", trackTitle: "Local film" }, true)).toBe("firefox");
        expect(videoKind({ identity: "Mozilla Firefox", trackTitle: "Local podcast" }, false)).toBe("");
        expect(videoKind({ ...tab, metadata: { "xesam:url": "https://youtube.com.example.com/watch" } }, false)).toBe("");
        expect(videoKind({ ...tab, metadata: { "xesam:url": "https://music.youtube.com/watch?v=abc" } }, true)).toBe("");
        expect(videoKind({ ...tab, desktopEntry: "spotify", identity: "Spotify", dbusName: "" }, true)).toBe("");
        expect(videoKind(null, true)).toBe("");
    });
    test("subtitles in a browser name one ordinary window, and say what happened", () => {
        const w = { ...win, lastIpcObject: { ...win.lastIpcObject, pid: 4242 } };
        expect(captionArgs(w)).toEqual(["4242", win.title]);
        expect(captionArgs(win)).toEqual([]);
        expect(captionArgs(null)).toEqual([]);
        expect(captionArgs({ ...w, title: "Film — Private Browsing" })).toEqual([]);
        expect(captionWords(0, "on", "Mozilla zen")).toBe("Subtitles on");
        expect(captionWords(0, "off", "")).toBe("Subtitles off");
        expect(captionWords(3, "", "Mozilla zen")).toBe("Zen hides its page buttons. Use CC there.");
        for (const code of [0, 3, 4, 5, 6, 64, 137]) expect(captionWords(code, "", "")).not.toMatch(/exit|code|undefined|retry|try again/i);
    });
    test("local video survives square art while audio-only files don't get CC", () => {
        for (const identity of ["mpv", "vlc"]) {
            const file = name => ({ identity, metadata: { "xesam:url": `file:///home/test/${name}` } });
            expect(videoKind({ ...file("movie.MKV"), trackArtUrl: "cover.png" }, false)).toBe(identity);
            expect(videoKind(file("song.flac"), true)).toBe("");
            expect(videoKind({ identity, trackTitle: "Track 2.mp3" }, false)).toBe("");
        }
    });
});

describe("one still per track", () => {
    test("a panel handoff, late callback or discarded still cannot request another frame", () => {
        const f = functions("shell/services/MediaFrame.qml", ["claim", "begin", "drop", "release", "store"], {
            claimant: null, key: base.key, address: "55ab12", wanted: true, attempted: new Set(),
            generation: 0, claimKey: "", claimAddress: "", still: null, stillKey: "", stillAddress: "",
            open: true, window: win, Logic: { stillFits, privateWindow }, giveUp: { restart() {}, stop() {} }
        });
        const pill = {}, panel = {};
        expect(f.claim(pill)).toBe(true);
        expect(f.begin(pill)).toBe(true);
        expect(f.begin(pill)).toBe(false);
        expect(f.claim(panel)).toBe(false);
        f.store(pill, { url: "first" });
        expect(f.still.url).toBe("first");
        f.drop();
        f.store(pill, { url: "late" });
        expect(f.still).toBeNull();
        expect(f.claim(panel)).toBe(false);
        f.address = "777";
        expect(f.claim(panel)).toBe(true);
        expect(f.begin(panel)).toBe(true);
        f.release(panel);
        expect(f.claim(pill)).toBe(false);
        f.address = "55ab12";
        expect(f.claim(pill)).toBe(false);
        expect(f.generation).toBe(2);
    });

    test("the track is the player, its title and its page", () => {
        expect(trackKey(tab, false)).toBe(trackKey({ ...tab }, false));
        expect(trackKey({ ...tab, trackTitle: "Episode 4 - The Tunnel" }, false)).not.toBe(trackKey(tab, false));
        expect(trackKey({ ...tab, metadata: { "xesam:url": "https://www.youtube.com/watch?v=xyz" } }, false)).not.toBe(trackKey(tab, false));
        expect(trackKey({ ...tab, dbusName: "org.mpris.MediaPlayer2.mpv" }, false)).not.toBe(trackKey(tab, false));
    });

    test("stopped, gone, or untitled: no track, so no still", () => {
        expect(trackKey(tab, true)).toBe("");
        expect(trackKey(null, false)).toBe("");
        expect(trackKey({ ...tab, trackTitle: "  " }, false)).toBe("");
        expect(trackKey({ ...tab, trackTitle: "ab" }, false)).toBe("");
    });

    test("same-title local files and playlist entries are distinct tracks", () => {
        for (const key of ["xesam:url", "mpris:trackid"]) {
            const id = v => trackKey({ ...tab, metadata: { [key]: v } }, false);
            expect(id("file:///film1.mkv")).not.toBe(id("file:///film2.mkv"));
        }
    });

    test("a track with a still, or one that failed, is not captured again", () => {
        expect(wantsCapture(base)).toBe(true);
        expect(wantsCapture({ ...base, stillKey: base.key })).toBe(false);
        expect(wantsCapture({ ...base, failedKey: base.key })).toBe(false);
        expect(wantsCapture({ ...base, stillKey: "older" })).toBe(true);
    });

    test("nothing until the track has settled", () => {
        expect(wantsCapture({ ...base, settled: false })).toBe(false);
    });
});

describe("player art first", () => {
    test("a player with art never has its window captured", () => {
        expect(hasArt({ trackArtUrl: "https://i.ytimg.com/vi/abc/hq.jpg" })).toBe(true);
        expect(hasArt({ trackArtUrl: "" })).toBe(false);
        expect(wantsCapture({ ...base, player: { ...tab, trackArtUrl: "file:///tmp/cover.png" } })).toBe(false);
    });
});

describe("never the wrong window", () => {
    test("require one player window, not a matching document or another episode", () => {
        const doc = { ...win, lastIpcObject: { class: "kitty" } };
        expect(sourceWindow(tab, [doc])).toBeNull();
        expect(sourceWindow(tab, [doc, win])).toBe(win);
        const episode = { ...win, title: "Watch The Newsroom S1 Episode 2 on JioHotstar - Google Chrome", lastIpcObject: { class: "google-chrome" } };
        expect(sourceWindow({ identity: "Google Chrome", trackTitle: "The Newsroom S1 Episode 2 on JioHotstar" }, [episode])).toBe(episode);
        expect(sourceWindow(tab, [win, { ...win, address: "ff" }])).toBeNull();
        expect(sourceWindow(tab, [{ ...win, title: tab.trackTitle + " 2" }])).toBeNull();
        for (const [identity, cls] of [["Google Chrome", "google-chrome"], ["mpv", "mpv"], ["Mozilla zen", "app.zen_browser.zen"]]) {
            const candidate = { ...win, lastIpcObject: { class: cls } };
            expect(sourceWindow({ ...tab, identity }, [candidate])).toBe(candidate);
        }
    });
    test("no window showing the track: no capture", () => {
        expect(wantsCapture({ ...base, window: null })).toBe(false);
        expect(wantsCapture({ ...base, window: { ...win, address: "" } })).toBe(false);
        expect(wantsCapture({ ...base, window: { ...win, address: "0xnothex" } })).toBe(false);
    });

    test("addresses compare without the 0x and the case", () => {
        expect(windowAddress(win)).toBe("55ab12");
        expect(windowAddress({ address: "55AB12" })).toBe("55ab12");
        expect(windowAddress(null)).toBe("");
    });

    test("a grab is kept only for the track and window it was taken of", () => {
        const taken = { key: base.key, address: "55ab12" };
        expect(stillFits(taken, { key: base.key, address: "55ab12" })).toBe(true);
        expect(stillFits(taken, { key: base.key, address: "77cd34" })).toBe(false);
        expect(stillFits(taken, { key: base.key, address: "" })).toBe(false);
        expect(stillFits(taken, { key: "next episode", address: "55ab12" })).toBe(false);
        expect(stillFits({ key: "", address: "" }, { key: "", address: "" })).toBe(false);
    });
});

describe("privacy", () => {
    test("lock, screens off, saver, sharing and recording all close the gate", () => {
        expect(allowed(open)).toBe(true);
        for (const k of ["locked", "screensOff", "saver", "sharing", "recording"]) {
            expect(allowed({ [k]: true })).toBe(false);
            expect(wantsCapture({ ...base, gate: { [k]: true } })).toBe(false);
        }
    });

    test("private browsing windows are never captured", () => {
        for (const title of ["Film — Mozilla Firefox Private Browsing", "Film - Google Chrome (Incognito)", "Film - [InPrivate] - Microsoft Edge", "Film - Brave (Private)"]) {
            expect(privateWindow({ ...win, title })).toBe(true);
            expect(wantsCapture({ ...base, window: { ...win, title } })).toBe(false);
        }
        expect(privateWindow(win)).toBe(false);
        expect(privateWindow({ ...win, title: "Saving Private Ryan - YouTube" })).toBe(false);
    });
});

describe("small and bounded", () => {
    test("never larger than 320×180, aspect kept, never enlarged", () => {
        expect(stillSize(3840, 2160)).toEqual({ width: MAX_W, height: MAX_H });
        expect(stillSize(1920, 800)).toEqual({ width: 320, height: 133 });
        expect(stillSize(1080, 1920)).toEqual({ width: 101, height: 180 });
        expect(stillSize(200, 100)).toEqual({ width: 200, height: 100 });
        expect(stillSize(0, 0)).toEqual({ width: MAX_W, height: MAX_H });
    });
});

describe("the component and the service", () => {
    test("ArtImage captures once, through the claim, and never runs a timer", () => {
        expect(art).not.toMatch(/\bTimer\b/);
        expect(art).not.toMatch(/live:\s*true/);
        expect(art.match(/ScreencopyView\s*\{/g)).toHaveLength(1);
        expect(art).toMatch(/Loader\s*\{[\s\S]*active: art\.capturing/);
        expect(art).toMatch(/grabToImage\(/);
        expect(art).toMatch(/art\.frame\.store\(art, r\)/);
        expect(art).toMatch(/id: img\s+anchors\.fill: parent\s+source: art\.visible \? art\.source/);
    });

    test("MediaFrame drops the still when the track changes and gates on privacy", () => {
        expect(service).toMatch(/onKeyChanged:\s*\{[^}]*if \(stillKey !== key\) drop\(\)/);
        expect(service).toMatch(/Saver\.locked/);
        expect(service).toMatch(/Notifs\.sharing/);
        expect(service).toMatch(/Clipboard\.recSince > 0/);
        expect(service).toMatch(/Media\.staged \? null : Media\.active/);
        expect(service).toMatch(/MprisPlaybackState\.Stopped/);
    });

    test("every media surface shares the one still; the lock screen never asks", () => {
        for (const f of ["IslandRest", "IslandSplit", "IslandGlance", "IslandHover", "MediaPanel"]) {
            expect(surface(`shell/modules/island/${f}.qml`)).toMatch(/ArtImage \{[^\n]*player: [^\n]*; frame: MediaFrame \}/);
        }
        for (const f of ["IslandRest", "IslandSplit", "IslandHover", "MediaPanel"]) {
            expect(surface(`shell/modules/island/${f}.qml`)).not.toMatch(/windowSource/);
        }
        expect(read("shell/modules/lock/LockMedia.qml")).not.toMatch(/MediaFrame|ScreencopyView/);
    });
});
