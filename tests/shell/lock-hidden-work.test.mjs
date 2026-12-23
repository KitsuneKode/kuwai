import { describe, expect, test } from "bun:test";
import { readFileSync } from "node:fs";

const read = (p) => readFileSync(new URL("../../" + p, import.meta.url), "utf8");

describe("lock hidden work and memory lifecycle", () => {
    test("LockView unloads heavy textures and stops timers when obscured by LockRest or DPMS off", () => {
        const view = read("shell/modules/lock/LockView.qml");
        expect(view).toContain("readonly property bool screenHidden: !preview && Saver.screensOff");
        expect(view).toContain("readonly property bool obscured: screenHidden || rest.covering");
        expect(view).toContain("readonly property bool needSharp: !obscured && (u > 0 || !preview && unlockNear)");
        expect(view).toContain("onObscuredChanged: if (obscured) awake = false");
        expect(view).toMatch(/Timer \{ id: idleFor; interval: 30000; running: !view\.obscured && view\.awake/);
        const face = read("shell/modules/lock/LockFace.qml"), picture = read("shell/modules/lock/LockPicture.qml");
        expect(view).toContain("shown: !view.obscured");
        expect(picture).toMatch(/id: wallBlur[\s\S]*?active: picture\.shown && wall\.status === Image\.Ready/);
        expect(picture).toContain('source: picture.sharp && picture.shown ? picture.source : ""');
        expect(picture).toContain('source: picture.shown && picture.covered ? picture.cover : ""');
        expect(view).toMatch(/id: sharpLoader[\s\S]*?active: view\.needSharp/);
        expect(face).toMatch(/Timer \{ id: minute; running: face\.shown;/);
        for (const id of ["picture", "behind", "front", "below"]) expect(face, id).toMatch(new RegExp("id: " + id + "\\n[\\s\\S]*?visible: face\\.shown"));
        expect(view).toMatch(/id: content[\s\S]*?visible: !view\.obscured/);
        expect(view).toContain("awake: view.awake || view.preview");
        expect(face).toMatch(/LockMedia \{ id: media;[^\n]*live: face\.shown && face\.awake && !face\.sample/);
        expect(view).toMatch(/LockOsd \{\s*active: !view\.preview\n/);
    });

    test("LockView renders blurred wallpaper and cover art at half resolution and shares sampled pixels", () => {
        const view = read("shell/modules/lock/LockPicture.qml") + read("shell/modules/lock/LockFace.qml");
        expect((view.match(/width: Math\.ceil\(parent\.width \/ 2\)/g) || []).length).toBeGreaterThanOrEqual(4);
        expect(view).toContain("externalPixels: true");
        expect(view).toContain("pixels: ground.sampledPixels");
    });

    test("ClockGround and WallTone release their Canvas probes when idle or done sampling", () => {
        const ground = read("shell/modules/lock/ClockGround.qml");
        expect(ground).toContain("property bool active: true");
        expect(ground).toContain("readonly property var sampledPixels: sampledData");
        expect(ground).toMatch(/Loader \{\s*id: probeLoader[\s\S]*?active: ground\.active && ground\.pendingSource !== ""/);
        expect(ground).toContain('if (ground.pendingSource === done) ground.pendingSource = "";');

        const tone = read("shell/modules/lock/WallTone.qml");
        expect(tone).toMatch(/^Item \{/m);
        expect(tone).toContain("property bool externalPixels: false");
        expect(tone).toMatch(/active: probe\.active && !probe\.externalPixels && !probe\.pixels && probe\.pendingSource !== ""/);
        expect(tone).not.toMatch(/Timer|FrameAnimation|live:\s*true/);
    });

    test("LockRest, LockMedia, LockNotifs, LockCorner, LockOsd, and Lock suppress hidden work on screensOff", () => {
        const rest = read("shell/modules/lock/LockRest.qml");
        expect(rest).toContain("enabled: !rest.instant && !Saver.screensOff");
        expect(rest).toContain("visible: level > 0.001 && !Saver.screensOff");
        expect(rest).toContain('property: "showing"; value: rest.resting && !Saver.screensOff');

        const media = read("shell/modules/lock/LockMedia.qml");
        expect(media).toContain("objects: media.visible && !Saver.screensOff && PwState.defaultSink ? [PwState.defaultSink] : []");
        expect(media).toContain("enabled: media.visible && media.live && !Saver.screensOff && !over.hovered && !Theme.reduceMotion && media.player && media.player.isPlaying");
        expect(media).toContain("if (!media.visible || Saver.screensOff) return \"\";");

        const notifs = read("shell/modules/lock/LockNotifs.qml");
        expect(notifs).toContain("onVisibleChanged: if (visible) now = Date.now()");
        expect(notifs).toContain("running: stack.visible && !Saver.screensOff && stack.groups.length > 0");

        const corner = read("shell/modules/lock/LockCorner.qml");
        expect(corner).toContain("layer.enabled: corner.visible && corner.shown > 0.01 && !Saver.screensOff");
        expect(corner).toContain("onOnACChanged: if (onAC && corner.visible && !Saver.screensOff) corner.plugged()");

        const osd = read("shell/modules/lock/LockOsd.qml");
        expect(osd).toContain("Timer { interval: 600; running: hud.active && !Saver.screensOff; onTriggered: hud.armed = true }");
        expect(osd).toContain("PwObjectTracker { objects: hud.active && hud.sink ? [hud.sink] : [] }");
        expect(osd).toContain("onActiveChanged: if (!active) { armed = false; shown = false; }");

        const lock = read("shell/modules/lock/Lock.qml");
        expect(lock).toContain("running: root.locked && !Saver.screensOff && root.lockedUntil > root.now");
        expect(lock).toContain("function scheduleFeedRestart()");
        expect(lock).toContain("Math.min(30000, feedBackoffMs * 2)");
        expect(lock).toContain("readonly property bool wantBrightnessFeed: root.locked\n");
        expect(lock).toContain("property int feedBackoffMs: 250");
        expect(lock).not.toContain("feedBackoffMs = 2000");
    });
});

describe("shell-saver fallback player power and lifecycle", () => {
    test("shell-saver disables audio/subtitles, quits with no matching screen, and pauses on reduce-motion or still timeout", () => {
        const saver = read("shell-saver/shell.qml");
        expect(saver).toContain("activeAudioTrack: -1");
        expect(saver).toContain("activeSubtitleTrack: -1");
        expect(saver).toContain('Quickshell.env("KUWAI_REDUCE_MOTION") === "1"');
        expect(saver).toContain('Quickshell.env("KUWAI_SAVER_STILL_AFTER_MS")');
        expect(saver).toContain("if (file === \"\" || targetScreens.length === 0) Qt.quit()");
        expect(saver).toContain("if (root.reduceMotion && position > 0 && playbackState === MediaPlayer.PlayingState) pause()");
        expect(saver).toMatch(/id: stillTimer[\s\S]*?onTriggered: player\.pause\(\)/);
        expect(saver).toContain("if (playbackState === MediaPlayer.PlayingState && !win.revealed)");
    });
});
