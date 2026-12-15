import { describe, expect, test } from "bun:test";
import { functions } from "../helpers/qml.mjs";

const PANEL = "shell/modules/island/ThemePanel.qml";
const info = {
    monitors: [
        { name: "DP-3", identity: "Acer XV272U V", custom: true },
        { name: "eDP-1", identity: "BOE 0x095F", custom: false },
    ],
    screenWallpapers: { "DP-3": "/w/acer.png", "eDP-1": "/w/shared.png" },
    dayNight: { default: { day: "/w/sunrise.png", night: "" }, screens: { "DP-3": { day: "", night: "/w/acer-night.png" } } },
};

function panel(over = {}) {
    const scope = { mode: "wallpapers", info, wallTarget: "", lockTarget: "both", touched: false, applyError: "", liveOutput: "", liveDisplays: ["DP-3", "eDP-1"], pondOutput: "", Settings: { wallDayNight: true }, ...over };
    scope.dayNightPair = (() => {
        const dn = scope.info.dayNight || {};
        return (scope.wallTarget ? (dn.screens || {})[scope.wallTarget] : dn.default) || { day: "", night: "" };
    })();
    return functions(PANEL, ["isItemCurrent", "applyLabel", "lockBadge", "displayName", "screenLabel", "dayNightOf", "pairWall", "apply", "targetAvailable"], scope);
}

test("a lost display blocks still, paired, video and off requests", () => {
    for (const mode of ["wallpapers", "live"]) {
        const onIt = { name: "rain", path: "/w/rain" };
        const p = panel({ mode, onIt, items: [onIt, { name: "off", off: true }], applyingName: "",
            wallTarget: "DP-3", liveOutput: "DP-3", liveDisplays: ["eDP-1"], applicator: {}, pairer: {} });
        p.apply(0);
        expect(p.applyError).toContain("DP-3");
        if (mode === "live") p.apply(1);
        else p.pairWall("day");
        expect(p.applicator.command).toBeUndefined();
        expect(p.pairer.command).toBeUndefined();
    }
});

describe("Wallpapers: any screen can be the target, whichever one the panel opened on", () => {
    test("the check follows the chosen screen's picture; all screens means every one shows it", () => {
        expect(panel().isItemCurrent({ path: "/w/shared.png" })).toBe(false);
        expect(panel({ wallTarget: "eDP-1" }).isItemCurrent({ path: "/w/shared.png" })).toBe(true);
        expect(panel({ wallTarget: "DP-3" }).isItemCurrent({ path: "/w/acer.png" })).toBe(true);
        const same = { ...info, screenWallpapers: { "DP-3": "/w/one.png", "eDP-1": "/w/one.png" } };
        expect(panel({ info: same }).isItemCurrent({ path: "/w/one.png" })).toBe(true);
    });

    test("the Apply button names where it applies and what is already there", () => {
        expect(panel().applyLabel({ path: "/w/new.png" })).toBe("Apply");
        expect(panel({ wallTarget: "DP-3" }).applyLabel({ path: "/w/new.png" })).toBe("Apply to DP-3");
        expect(panel({ wallTarget: "DP-3" }).applyLabel({ path: "/w/acer.png" })).toBe("In use on DP-3");
        expect(panel({ mode: "saver" }).applyLabel({ name: "Dusk", current: false })).toBe("Use");
    });

    test("screens read as connector and model; the built-in panel says so", () => {
        const p = panel();
        expect(p.screenLabel(null)).toBe("All screens");
        expect(p.screenLabel(info.monitors[0])).toBe("DP-3 · Acer XV272U V");
        expect(p.screenLabel(info.monitors[1])).toBe("eDP-1 · Built-in");
        expect(p.screenLabel({ name: "HDMI-A-1", identity: "" })).toBe("HDMI-A-1");
    });
});

describe("Wallpapers: day and night pictures", () => {
    test("badges show the pair for the chosen target, else the theme's own tag, and only with day/night on", () => {
        expect(panel().dayNightOf({ path: "/w/sunrise.png" })).toBe("day");
        expect(panel({ wallTarget: "DP-3" }).dayNightOf({ path: "/w/acer-night.png" })).toBe("night");
        expect(panel({ wallTarget: "DP-3" }).dayNightOf({ path: "/w/sunrise.png" })).toBe("");
        expect(panel().dayNightOf({ path: "/w/dusk.png", variant: "night" })).toBe("night");
        expect(panel({ Settings: { wallDayNight: false } }).dayNightOf({ path: "/w/sunrise.png" })).toBe("");
    });

    test("Set day saves for the target; pressing it again clears it", () => {
        const pairer = { running: false };
        let p = panel({ onIt: { path: "/w/new.png" }, pairer, useLook: true, bin: "/k/kuwai-look", wallTarget: "DP-3" });
        p.pairWall("day");
        expect(pairer.command).toEqual(["/k/kuwai-look", "set-day-night", "day", "/w/new.png", "--output", "DP-3"]);
        expect(p.touched).toBe(true);
        pairer.running = false;
        p = panel({ onIt: { path: "/w/sunrise.png" }, pairer, useLook: false, bin: "/k/kuwai-themes" });
        p.pairWall("day");
        expect(pairer.command).toEqual(["/k/kuwai-themes", "daynight", "day", "--clear"]);
        expect(pairer.note).toBe("Day picture cleared");
    });
});

describe("Lock & login: separate targets, badges, and apply commands", () => {
    const lockInfo = { ...info, lockWallpaper: "/w/serpent.jpg", loginWallpaper: "/w/lantern.jpg" };
    const sharedInfo = { ...info, lockWallpaper: "/w/serpent.jpg", loginWallpaper: "" };

    test("unified lock & login shows a single In use badge; split targets badge Lock and Login separately", () => {
        const shared = panel({ mode: "lock", info: sharedInfo, lockTarget: "both" });
        expect(shared.lockBadge({ path: "/w/serpent.jpg" })).toBe("In use");
        expect(shared.lockBadge({ path: "/w/lantern.jpg" })).toBe("");
        expect(shared.isItemCurrent({ path: "/w/serpent.jpg" })).toBe(true);
        expect(shared.applyLabel({ path: "/w/lantern.jpg" })).toBe("Apply to both");

        const split = panel({ mode: "lock", info: lockInfo, lockTarget: "login" });
        expect(split.lockBadge({ path: "/w/serpent.jpg" })).toBe("Lock");
        expect(split.lockBadge({ path: "/w/lantern.jpg" })).toBe("Login");
        expect(split.isItemCurrent({ path: "/w/lantern.jpg" })).toBe(true);
        expect(split.isItemCurrent({ path: "/w/serpent.jpg" })).toBe(false);
        expect(split.applyLabel({ path: "/w/serpent.jpg" })).toBe("Apply to login");

        const splitLock = panel({ mode: "lock", info: lockInfo, lockTarget: "lock" });
        expect(splitLock.isItemCurrent({ path: "/w/serpent.jpg" })).toBe(true);
        expect(splitLock.applyLabel({ path: "/w/lantern.jpg" })).toBe("Apply to lock");
    });

    test("apply passes --target both|lock|login to kuwai-look and kuwai-themes", () => {
        const applicator = { running: false };
        const items = [{ name: "Follow lock", follow: true, path: "" }, { name: "11-white-serpent", path: "/w/serpent.jpg" }];
        const pLook = panel({ mode: "lock", info: lockInfo, lockTarget: "login", items, useLook: true, bin: "/k/kuwai-look", applyingName: "", applicator, said: () => {} });
        pLook.apply(1);
        expect(applicator.command).toEqual(["/k/kuwai-look", "set-lock-wallpaper", "--target", "login", "/w/serpent.jpg"]);
        applicator.running = false;
        pLook.apply(0);
        expect(applicator.command).toEqual(["/k/kuwai-look", "set-lock-wallpaper", "--target", "login", "--follow"]);

        applicator.running = false;
        const pThemes = panel({ mode: "lock", info: lockInfo, lockTarget: "lock", items, useLook: false, bin: "/k/kuwai-themes", applyingName: "", applicator, said: () => {} });
        pThemes.apply(1);
        expect(applicator.command).toEqual(["/k/kuwai-themes", "lockwall", "--target", "lock", "/w/serpent.jpg"]);
    });
});

test("Live names read like Wallpapers and Lock; the koi test renders stay out of Live and Screensaver", () => {
    const live = panel({ mode: "live" });
    expect(live.displayName({ name: "tokyo-street-night" })).toBe("Tokyo street night");
    expect(live.displayName({ name: "Koi pond", pond: true })).toBe("Koi pond");
    const r = functions(PANEL, ["internalRender"], {});
    expect(r.internalRender("koipond-natural-7-laptop-165")).toBe(true);
    expect(r.internalRender("koipond-laptop-165")).toBe(true);
    expect(r.internalRender("koipond-quality")).toBe(true);
    expect(r.internalRender("koipond-natural-7")).toBe(false);
    expect(r.internalRender("laptop-desk")).toBe(false);
});
