import { describe, expect, test } from "bun:test";
import { readFileSync, readdirSync, statSync } from "node:fs";
import { identity, parseScreens, wallFor } from "../../shell/services/screenWalls.mjs";
import { resolve as islandResolve } from "../../shell/config/islandScreens.mjs";
import * as Sharp from "../../shell/modules/lock/lockSharp.mjs";

const read = (p) => readFileSync(new URL("../../" + p, import.meta.url), "utf8");

/** @param {string} dir @returns {string[]} */
function qmlUnder(dir) {
    const out = [];
    for (const name of readdirSync(new URL("../../" + dir, import.meta.url))) {
        const rel = dir + "/" + name;
        if (statSync(new URL("../../" + rel, import.meta.url)).isDirectory()) out.push(...qmlUnder(rel));
        else if (name.endsWith(".qml")) out.push(rel);
    }
    return out;
}

/** @param {string} src @param {number} at @returns {string} */
function blockAround(src, at) {
    const start = src.lastIndexOf("ShaderEffect {", at);
    let depth = 0;
    for (let i = start; i < src.length; i++) {
        if (src[i] === "{") depth++;
        else if (src[i] === "}" && --depth === 0) return src.slice(start, i + 1);
    }
    return src.slice(start);
}

describe("the portal shader", () => {
    const frag = read("shell/shaders/portal.frag");

    test("takes a cover crop and an invert", () => {
        expect(frag).toMatch(/uniform buf \{[\s\S]*?float invert;[\s\S]*?vec4 crop;[\s\S]*?\};/);
    });

    test("every texture read goes through the crop", () => {
        const reads = frag.match(/texture\(/g) || [];
        expect(reads.length).toBe(1);
        expect(frag).toContain("return texture(source, crop.xy + clamp(at, vec2(0.0), vec2(1.0)) * crop.zw);");
        expect(frag).not.toMatch(/texture\(source, (?!crop)/);
    });

    test("invert turns what is inside the ring into what is outside it", () => {
        expect(frag).toContain("inside = mix(inside, 1.0 - inside, invert);");
        expect(frag.indexOf("inside = mix(inside, 1.0 - inside, invert);")).toBeLessThan(frag.indexOf("vec3 rgb = tex.rgb * inside"));
    });

    test("every caller binds every uniform", () => {
        const callers = [...qmlUnder("shell/modules"), ...qmlUnder("shell/components")].filter(f => read(f).includes("portal.frag.qsb"));
        expect(callers.sort()).toEqual([
            "shell/modules/lock/LockView.qml",
            "shell/modules/lock/LoginArrival.qml",
            "shell/modules/screensaver/Screensaver.qml"
        ]);
        for (const f of callers) {
            const src = read(f);
            const block = blockAround(src, src.indexOf("portal.frag.qsb"));
            for (const u of ["accent", "size", "center", "mode", "t", "radius", "invert"]) expect(block, f + " " + u).toMatch(new RegExp("property \\w+ " + u + ":"));
            expect(block, f).toMatch(/property vector4d crop: /);
        }
    });
});

describe("the lock view", () => {
    const view = read("shell/modules/lock/LockView.qml");

    test("decodes both pictures off the main thread", () => {
        expect(view).toMatch(/id: wall\n[\s\S]*?asynchronous: true/);
        expect(view).toMatch(/id: sharp\n[\s\S]*?asynchronous: true/);
        expect(view).not.toContain("asynchronous: false");
    });

    test("has the sharp desktop decoded before anyone unlocks, and only then", () => {
        expect(view).toContain('import "lockSharp.mjs" as Sharp');
        expect(view).toContain("readonly property bool needSharp: !obscured && (u > 0 || !preview && unlockNear)");
        expect(view).toContain("readonly property bool unlockNear: Sharp.unlockNear({ entered: entered, asking: asking, challenge: !!view.lock.challenge, checking: !!view.lock.checking, leaving: !!view.lock.leaving, finger: !!view.lock.fingerReady })");
    });

    test("the sharp picture waits through the entrance and comes back with the first key, a touch or a check", () => {
        const rest = { entered: true, asking: false, challenge: false, checking: false, leaving: false, finger: false };
        expect(Sharp.unlockNear(rest)).toBe(false);
        expect(Sharp.unlockNear({ ...rest, entered: false })).toBe(true);
        for (const k of ["asking", "challenge", "checking", "leaving", "finger"]) expect(Sharp.unlockNear({ ...rest, [k]: true }), k).toBe(true);
        expect(Sharp.unlockNear({})).toBe(true);
    });

    test("the password pill opening is what brings the sharp picture back before the unlock", () => {
        expect(view).toContain("function ask() { Idle.restTouched(); asking = true;");
        expect(view).toContain('function onPasswordChanged() { view.stir(); if (view.lock.password !== "") { view.asking = true; settle.restart(); } }');
        expect(view).toContain("function onErrorChanged() { if (view.lock.error !== \"\") view.asking = true; }");
    });

    test("opens onto this screen's own wallpaper, cropped as the desktop crops it", () => {
        expect(view).toContain("readonly property string desktopWall: Hyde.wallpaperFor(view.screenName)");
        expect(view).toContain('import "greeterLook.mjs" as Look');
        expect(view).toContain("const c = Look.coverCrop(img.implicitWidth, img.implicitHeight, width, height);");
        expect(view).toContain("property vector4d crop: view.coverCrop(sharp)");
        expect(view).toContain("property real invert: 0");
    });

    test("keeps the volume and brightness HUD through the unlock and the screens waking", () => {
        expect(view).toMatch(/LockOsd \{\s*active: !view\.preview\n/);
    });

    test("tells the island which screen it is on", () => {
        expect(view).toContain("screenName: view.screenName }");
    });
});

describe("the clock ground", () => {
    const g = read("shell/modules/lock/ClockGround.qml");

    test("decodes the picture small, off the main thread, never at full size", () => {
        expect(g).toContain("readonly property size probeSize: Qt.size(64, 36)");
        expect(g).toContain("if (isImageLoaded(src)) requestPaint(); else loadImage(src, ground.probeSize);");
        expect(g).not.toMatch(/loadImage\(src\)/);
    });

    test("WallTone's own probe stays off in the lock, which shares the clock ground's pixels", () => {
        const view = read("shell/modules/lock/LockView.qml");
        expect(view).toContain("externalPixels: true");
        expect(view).toContain("pixels: ground.sampledPixels");
    });
});

describe("the lock HUD and brightness feed", () => {
    test("LockOsd stays armed and tracks the sink while the screens are off", () => {
        const osd = read("shell/modules/lock/LockOsd.qml");
        expect(osd).toContain("PwObjectTracker { objects: hud.active && hud.sink ? [hud.sink] : [] }");
        expect(osd).toContain("onActiveChanged: if (!active) { armed = false; shown = false; }");
        expect(osd).not.toMatch(/Saver\.screensOff[^\n]*armed = false/);
    });

    test("Lock keeps the brightness feed for the whole lock and retries fast", () => {
        const lock = read("shell/modules/lock/Lock.qml");
        expect(lock).toContain("readonly property bool wantBrightnessFeed: root.locked\n");
        expect(lock).toContain("property int feedBackoffMs: 250");
        expect(lock).not.toMatch(/feedBackoffMs = 2000|id: feedRestart\n\s+interval: 2000/);
    });
});

describe("the unlock timing", () => {
    test("the ring runs 440 ms, and the release follows it", () => {
        const theme = read("shell/config/Theme.qml");
        expect(theme).toContain("readonly property int unlockMs: reduceMotion ? durInstant : 440");
        expect(theme).toContain("readonly property int unlockReleaseMs: (reduceMotion ? 0 : unlockLeadMs) + unlockMs + 20");
    });
});

describe("the login arrival", () => {
    const src = read("shell/modules/lock/LoginArrival.qml");

    test("starts from the greeter's last frame: this screen's sharp wallpaper, no blur, no scrim", () => {
        expect(src).toContain('Hyde.wallpaperFor(slot.modelData ? slot.modelData.name : "")');
        expect(src).toContain("asynchronous: true");
        expect(src).not.toContain("MultiEffect");
        expect(src).not.toContain("QtQuick.Effects");
        expect(src).not.toContain("Qt.rgba(0, 0, 0, 0.22)");
    });

    test("opens outward from the middle onto the desktop", () => {
        const block = blockAround(src, src.indexOf("portal.frag.qsb"));
        expect(block).toContain("property real mode: 1");
        expect(block).toContain("property real t: root.progress");
        expect(block).toContain("property real invert: 1");
        expect(block).toContain("property vector4d crop: Qt.vector4d(0, 0, 1, 1)");
    });

    test("waits for the pictures, but not for long", () => {
        expect(src).toContain("if (decoding > 0 && !capped) return;");
        expect(src).toContain("interval: Theme.lockEnterMs");
        expect(src).toContain("if (on === counted) return;");
        expect(src).toContain("onBusyChanged: count(busy)");
        expect(src).toContain("Component.onCompleted: count(busy)");
        expect(src).toContain("Component.onDestruction: count(false)");
    });

    test("checks the stamp once at start, and never plays after a later unlock", () => {
        expect(src).toMatch(/id: checkStamp\n\s+running: root\.stampPath !== ""\n/);
        expect(src).toContain("if (code === 0 && !Saver.locked) {");
    });
});

describe("the farewell", () => {
    const src = read("shell/modules/lock/Farewell.qml");

    test("keeps drawing what it was saying while it fades back", () => {
        expect(src).toContain('property string shownKind: ""');
        expect(src).toContain("if (kind) { shownKind = kind; tIn = tMark = tOut = 0; play.restart(); }");
        expect(src).toContain("readonly property var c: copy[shownKind]");
        expect(src).toContain("[bye.shownKind] ?? 0");
        for (const k of ["reboot", "poweroff", "suspend", "logout"]) expect(src).toContain('visible: bye.shownKind === "' + k + '"');
        expect(src).not.toMatch(/bye\.kind === "/);
    });
});

describe("the lock island", () => {
    const src = read("shell/modules/lock/LockIsland.qml");

    test("takes its shape from its own screen", () => {
        expect(src).toContain('property string screenName: ""');
        expect(src).toContain("readonly property bool notch: Settings.islandFor(screenName).notch");
        expect(src).toContain("y: island.notch ? 0 : 10");
        expect(src).toContain("readonly property bool notch: island.notch");
        expect(src).not.toContain("Settings.islandStyle");
    });

    test("a screen's own shape wins over the global one", () => {
        const list = ["DP-3:shape=floating"];
        expect(islandResolve("DP-3", { islandStyle: "notch" }, list).notch).toBe(false);
        expect(islandResolve("eDP-1", { islandStyle: "notch" }, list).notch).toBe(true);
        expect(islandResolve("", { islandStyle: "floating" }, list).notch).toBe(false);
    });
});

describe("per-screen wallpapers", () => {
    const screens = { "Acer XV272U": "/w/acer.jpg", "eDP-1": "/w/laptop.jpg", "LG HDR 4K (HDMI-A-1)": "/w/lg.jpg" };

    test("identity drops the connector Hyprland appends", () => {
        expect(identity("Acer XV272U (DP-3)", "DP-3")).toBe("Acer XV272U");
        expect(identity("Acer XV272U", "DP-3")).toBe("Acer XV272U");
        expect(identity("", "DP-3")).toBe("");
        expect(identity(undefined, undefined)).toBe("");
    });

    test("parseScreens keeps only named screens with a path", () => {
        expect(parseScreens(JSON.stringify({ schema: 1, default: "/w/d.jpg", screens: { A: "/w/a.jpg", B: "", " ": "/w/x.jpg", C: 3 } }))).toEqual({ A: "/w/a.jpg" });
        expect(parseScreens("not json")).toEqual({});
        expect(parseScreens("")).toEqual({});
        expect(parseScreens(JSON.stringify({ screens: ["/w/a.jpg"] }))).toEqual({});
        expect(parseScreens(JSON.stringify(null))).toEqual({});
    });

    test("wallFor finds the screen by its description, then its connector", () => {
        const monitors = [
            { name: "DP-3", description: "stale", lastIpcObject: { description: "Acer XV272U (DP-3)" } },
            { name: "HDMI-A-1", description: "LG HDR 4K (HDMI-A-1)" },
            { name: "eDP-1", description: "BOE 0x095F" }
        ];
        expect(wallFor(screens, monitors, "DP-3", "/w/global.jpg")).toBe("/w/acer.jpg");
        expect(wallFor(screens, monitors, "HDMI-A-1", "/w/global.jpg")).toBe("/w/lg.jpg");
        expect(wallFor(screens, monitors, "eDP-1", "/w/global.jpg")).toBe("/w/laptop.jpg");
    });

    test("wallFor falls back to the global wallpaper", () => {
        expect(wallFor(screens, [{ name: "DP-1", description: "Other" }], "DP-1", "/w/global.jpg")).toBe("/w/global.jpg");
        expect(wallFor(screens, [], "DP-3", "/w/global.jpg")).toBe("/w/global.jpg");
        expect(wallFor(screens, null, "", "/w/global.jpg")).toBe("/w/global.jpg");
        expect(wallFor(null, null, "DP-3", "")).toBe("");
        expect(wallFor({}, [{ name: "DP-3", description: "Acer XV272U" }], "DP-3", "/w/global.jpg")).toBe("/w/global.jpg");
    });

    test("Hyde reads the saved screens and answers per screen", () => {
        const hyde = read("shell/services/Hyde.qml");
        expect(hyde).toContain('Paths.stateHome + "/kuwai/wallpapers.json"');
        expect(hyde).toMatch(/FileView \{\s*path: root\.screenWallsPath\s*watchChanges: true\s*printErrors: false/);
        expect(hyde).toContain("return ScreenWalls.wallFor(root.screenWalls, root.monitorList(), screenName, root.wallpaper);");
        expect(hyde).toContain("try { return Hyprland.monitors ? Hyprland.monitors.values : []; } catch (e) { return []; }");
    });
});
