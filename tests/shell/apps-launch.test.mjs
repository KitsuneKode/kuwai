import { describe, expect, test } from "bun:test";
import { readFileSync } from "node:fs";
import { resolve } from "node:path";
import { surface } from "../helpers/surfaces.mjs";
import { argList, cleanExecArgs, safeDir, workingDirectoryProp } from "../../shell/services/appsLaunch.mjs";

const root = resolve(import.meta.dir, "../..");

describe("appsLaunch", () => {
    test("strips standalone and embedded XDG field codes while unescaping %%", () => {
        expect(cleanExecArgs(["/usr/bin/cider", "--ozone-platform=wayland", "%U"])).toEqual([
            "/usr/bin/cider", "--ozone-platform=wayland"
        ]);
        expect(cleanExecArgs(["/usr/bin/vlc", "--started-from-file", "dvd://%f"])).toEqual([
            "/usr/bin/vlc", "--started-from-file", "dvd://"
        ]);
        expect(cleanExecArgs(["/usr/bin/app", "--fmt=100%%", "%F"])).toEqual([
            "/usr/bin/app", "--fmt=100%"
        ]);
    });

    test("takes a QML list (a DesktopEntry's command is array-like, not an Array)", () => {
        const qmlList = { length: 3, 0: "/usr/bin/kitty", 1: "--single-instance", 2: "%U" };
        expect(Array.isArray(qmlList)).toBe(false);
        expect(cleanExecArgs(qmlList)).toEqual(["/usr/bin/kitty", "--single-instance"]);
        expect(argList("kitty")).toEqual([]);
        expect(argList(null)).toEqual([]);
    });

    test("expands %c, %k, and %i from desktop entry metadata", () => {
        expect(cleanExecArgs(["app", "%i", "--title", "%c", "--desktop", "%k"], {
            name: "Kuwai App", icon: "kuwai-icon", id: "kuwai.desktop"
        })).toEqual(["app", "--icon", "kuwai-icon", "--title", "Kuwai App", "--desktop", "kuwai.desktop"]);
    });

    test("wraps leading KEY=VALUE assignments with env", () => {
        expect(cleanExecArgs(["FOO=1", "BAR=two", "/usr/bin/game", "%U"])).toEqual([
            "env", "FOO=1", "BAR=two", "/usr/bin/game"
        ]);
        expect(cleanExecArgs(["ONLY_VAR=1"])).toEqual(["ONLY_VAR=1"]);
    });

    test("tolerates missing custom working directories via systemd '-' prefix", () => {
        expect(safeDir("~/proj", "/home/u")).toBe("/home/u/proj");
        expect(safeDir("relative/dir", "/home/u")).toBe("/home/u");
        expect(workingDirectoryProp("", "/home/u")).toBe("/home/u");
        expect(workingDirectoryProp("/stale/path", "/home/u")).toBe("-/stale/path");
    });

    test("Apps.qml isolates launched apps with ExitType=cgroup and OOMPolicy=continue", () => {
        const src = readFileSync(resolve(root, "shell/services/Apps.qml"), "utf8");
        expect(src).toContain('"--property=ExitType=cgroup"');
        expect(src).toContain('"--property=OOMPolicy=continue"');
        expect(src).toContain('"--property=WorkingDirectory=" + AppsLaunch.workingDirectoryProp(dir, home)');
    });

    test("IslandRest missed-notification dot opens notifications instead of Controls", () => {
        const src = surface("shell/modules/island/IslandRest.qml");
        expect(src).toMatch(/id:\s*missedHover[\s\S]{0,260}Notifs\.toggleCenter\("notifications"/);
        expect(src).toContain("!missedHover.hovered");
    });
});
