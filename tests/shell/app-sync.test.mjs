import { describe, expect, test } from "bun:test";
import { enabledCount, followsText, restartLine, rowDetail, setEnabledLocal, visibleApps } from "../../shell/services/appSync.mjs";

const SAMPLE = [
    { id: "kitty", name: "Kitty", installed: true, enabled: true, follows: ["colours", "font", "light/dark"], needsRestart: false },
    { id: "gtk", name: "GTK apps", installed: true, enabled: true, follows: ["colours", "font", "light/dark"], needsRestart: true },
    { id: "qt", name: "Qt apps", installed: true, enabled: false, follows: ["colours", "font", "light/dark"], needsRestart: true },
    { id: "foot", name: "Foot", installed: false, enabled: true, follows: ["colours"], needsRestart: false },
];

describe("appSync", () => {
    test("filters out uninstalled or malformed entries", () => {
        const list = visibleApps([...SAMPLE, null, { id: "", name: "Bad" }]);
        expect(list.map(a => a.id)).toEqual(["kitty", "gtk", "qt"]);
    });

    test("formats follows labels in sentence case with middots", () => {
        expect(followsText(["colours", "font", "light/dark"])).toBe("Colours · font · light/dark");
        expect(followsText(["light/dark"])).toBe("Light/dark");
        expect(followsText([])).toBe("");
    });

    test("formats row detail for on and off apps", () => {
        const [kitty, , qt] = visibleApps(SAMPLE);
        expect(rowDetail(kitty)).toBe("Colours · font · light/dark");
        expect(rowDetail(qt)).toBe("Off · Colours · font · light/dark");
    });

    test("says when a settings file was left alone", () => {
        const [app] = visibleApps([Object.assign({}, SAMPLE[0], { leftAlone: ["/home/me/.config/kitty/kitty.conf"] })]);
        expect(rowDetail(app)).toBe("Its settings file is a link, so kuwai left it alone");
        expect(rowDetail(Object.assign({}, app, { enabled: false }))).toBe("Off · Colours · font · light/dark");
    });

    test("builds one restart line only for enabled apps that need restart", () => {
        expect(restartLine(SAMPLE)).toBe("Reopen GTK apps to finish applying changes.");
        const two = setEnabledLocal(SAMPLE, "qt", true);
        expect(restartLine(two)).toBe("Reopen GTK apps and Qt apps to finish applying changes.");
        const none = setEnabledLocal(SAMPLE, "gtk", false);
        expect(restartLine(none)).toBe("");
    });

    test("tracks enabled counts and optimistic toggles without mutating input", () => {
        expect(enabledCount(SAMPLE)).toBe(2);
        const updated = setEnabledLocal(SAMPLE, "kitty", false);
        expect(enabledCount(updated)).toBe(1);
        expect(SAMPLE[0].enabled).toBe(true);
    });
});
