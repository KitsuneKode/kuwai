import { describe, expect, test } from "bun:test";
import { readFileSync } from "node:fs";
import { resolve } from "node:path";
import { functions } from "../helpers/qml.mjs";
import { surface } from "../helpers/surfaces.mjs";

const ROOT = resolve(import.meta.dir, "../..");
const read = rel => readFileSync(resolve(ROOT, rel), "utf8");

const bar = surface("shell/modules/island/IslandBar.qml");
const menu = read("shell/modules/island/NotchMenu.qml");
const hover = read("shell/modules/island/IslandHover.qml");
const glance = read("shell/modules/island/IslandGlance.qml");
const rest = surface("shell/modules/island/IslandRest.qml");
const island = read("shell/services/Island.qml");

describe("in-notch context menu lifecycle and disappearing-bug fixes", () => {
    test("HyprlandFocusGrab for notchMenuOpen uses a sequence-guarded 160 ms arm timer", () => {
        expect(bar).toMatch(/property bool menuArmed: false/);
        expect(bar).toMatch(/property int menuArmSeq: 0/);
        expect(bar).toMatch(/Timer \{ id: menuArm; property int seq: 0; interval: 160; onTriggered: if \(win\.notchMenuOpen && seq === win\.menuArmSeq\) win\.menuArmed = true \}/);
        expect(bar).toMatch(/HyprlandFocusGrab \{\s*windows: \[win\]\s*active: win\.notchMenuOpen && win\.menuArmed && drag\.claims && !win\.panelHere && !Island\.authShowing\s*onCleared: if \(win\.notchMenuOpen\) Island\.closeNotchMenu\(\)/);
    });

    test("opening notchMenuOpen stops hover timers, clears grown, and closing lands at rest cleanly", () => {
        const block = bar.slice(bar.indexOf("onNotchMenuOpenChanged: {"), bar.indexOf("readonly property real screenW:"));
        expect(block).toContain("pullGesture.reset();");
        expect(block).toContain("intent.stop();");
        expect(block).toContain("leave.stop();");
        expect(block).toContain("grown = false;");
        expect(block).toContain("menuArmed = false;");
        expect(block).toContain("menuArmSeq++;");
        expect(block).toContain("menuArm.seq = menuArmSeq;");
        expect(block).toContain("menuArm.restart();");
        expect(block).toContain("win.holdNear();");
        expect(block).toContain("if (hovered) pushed = true;");
        expect(bar).toMatch(/Timer \{\s*id: intent; interval: Settings\.hoverDelay\s*onTriggered: \{\s*if \(win\.notchMenuOpen \|\| win\.returning \|\| win\.pushed \|\| win\.menus > 0\) return;/);
        expect(bar).toMatch(/onHoveredChanged: \{\s*if \(notchMenuOpen\) \{ intent\.stop\(\); leave\.stop\(\); \}/);
    });

    test("NotchMenu mounts inside the notch body rather than a detached floating MenuSurface", () => {
        expect(menu).not.toContain("MenuSurface");
        expect(menu).not.toContain("anchorX");
        expect(menu).not.toContain("anchorY");
        expect(bar).not.toContain("Region { item: notchMenuLoader.item ? notchMenuLoader.item : null }");
        const bodyIdx = bar.indexOf("id: body");
        const scopeIdx = bar.indexOf("id: notchMenuScope");
        const grabberIdx = bar.indexOf("id: panelGrabber");
        expect(bodyIdx).toBeGreaterThan(0);
        expect(scopeIdx).toBeGreaterThan(bodyIdx);
        expect(grabberIdx).toBeGreaterThan(scopeIdx);
        expect(bar).toMatch(/readonly property real targetW: panelHere \? panelSize\.width : notchMenuOpen \? menuSize\.width :/);
        expect(bar).toMatch(/readonly property real targetH: panelHere \? panelSize\.height : notchMenuOpen \? menuSize\.height :/);
        expect(bar).toMatch(/filmWants: panelHere \|\| notchMenuOpen/);
        expect(bar).toMatch(/implicitHeight: sharedStrip \? Math\.min\(maxWinH, [^\n]*\) : maxWinH/);
        expect(bar).toMatch(/Spring \{ id: mv; tier: win\.notchMenuOpen \? win\.grow : win\.shrink; epsilon: 0\.001; target: win\.notchMenuOpen \? 1 : 0 \}/);
        expect(bar).toMatch(/expand: Math\.max\(pv\.value, mv\.value, m\.value\)/);
        expect(bar).toMatch(/strength: Math\.max\(pv\.value, mv\.value, m\.value \* 0\.8\)/);
    });

    test("notch click, bottom grabber drag-up, and slop click-outside all dismiss the menu", () => {
        expect(bar).toMatch(/id: notchMenuBand[\s\S]*onClicked: Island\.closeNotchMenu\(\)/);
        expect(bar).toMatch(/Region \{ item: surface\.notchMenuBand\.visible \? surface\.notchMenuBand : null \}/);
        expect(bar).toMatch(/else if \(win\.notchMenuOpen\) Island\.closeNotchMenu\(\);/);
        expect(bar).toMatch(/visible: \(win\.panelHere \|\| win\.notchMenuOpen\) && \(pull\.held \|\| body\.height >= win\.restH \+ height\)/);
        expect(bar).toMatch(/win\.notchMenuOpen \? "menu"/);
        expect(bar).toMatch(/kind === "menu"\) \{ behind = \{ kind: kind \}; Island\.closeNotchMenu\(\); \}/);
    });
});

describe("right-click triggers on rest, hover, and glance", () => {
    test("IslandRest, IslandHover, and IslandGlance all open the notch menu without breaking item right-clicks", () => {
        expect(rest).toMatch(/acceptedButtons: Qt\.RightButton[\s\S]*rest\.bar\.toggleNotchMenu\(\)/);
        expect(rest).toContain("if (rest.musicHovered) return;");
        expect(rest).toContain("statusControl.mapFromItem(rest,");
        expect(hover).toMatch(/id: menuBackdrop[\s\S]*z: -2[\s\S]*TapHandler \{\s*acceptedButtons: Qt\.RightButton[\s\S]*hoverStatus\.mapFromItem\(menuBackdrop,[\s\S]*hover\.bar\.toggleNotchMenu\(\);/);
        expect(hover).toContain('Notifs.toggleCenter("sound", "pointer", hover.bar.screenName)');
        expect(hover).toContain("updMenu.open = !updMenu.open");
        expect(glance).toMatch(/TapHandler \{\s*acceptedButtons: Qt\.RightButton\s*onTapped: glance\.bar\.toggleNotchMenu\(\)\s*\}/);
    });
});

describe("NotchMenu curated sections, actions, keyboard navigation, and accessibility", () => {
    test("exposes destinations, island controls, quick toggles, and compact system footer with concentric radii", () => {
        for (const label of [
            "Settings",
            "Controls",
            "Themes & Wallpapers",
            "Quick Notes",
            "Keyboard Shortcuts",
            "Bar detail",
            "Do Not Disturb",
            "Caffeine",
            "Keep unlocked",
            "Updates",
            "Lock",
            "Power"
        ]) {
            expect(menu).toContain(`text: "${label}"`);
        }
        expect(menu).toContain('text: root.perScreen ? "Hide on this screen" : "Tuck bar"');
        expect(menu).toContain('detail: p.tucked ? "Hidden" : p.rest === "full" ? "Everything" : "Minimal"');
        expect(menu).toContain("radius: Theme.r3");
        expect(menu).toContain("radius: Theme.r2");
        expect(menu).toContain("Theme.accent");
        expect(menu).toContain("Qt.Key_Escape");
        expect(menu).toContain("Qt.Key_Down");
        expect(menu).toContain("Qt.Key_Up");
        expect(menu).toContain("Qt.Key_Home");
        expect(menu).toContain("Qt.Key_End");
        expect(menu).toContain("Qt.Key_Return");
        expect(menu).toContain("Qt.Key_Space");
        expect(menu).toContain("MenuLogic.typeahead");
        expect(menu).toContain("Accessible.PopupMenu");
        expect(menu).toContain("Accessible.MenuItem");
    });

    test("trigger dispatches every curated action to the right service", () => {
        const calls = [];
        const settingsState = { bar: "island", islandRest: "minimal", islandTucked: false };
        const scope = {
            screenName: "DP-1",
            shown: true,
            showHidden() { calls.push(["showHidden"]); },
            showOneHidden(key) { calls.push(["showOneHidden", key]); },
            Island: {
                open(name, scr, how, from) { calls.push(["Island.open", name, scr, how, from]); },
                lock() { calls.push(["Island.lock"]); }
            },
            Notifs: {
                toggleCenter(tab, how, scr) { calls.push(["Notifs.toggleCenter", tab, how, scr]); },
                toggleUserDnd() { calls.push(["Notifs.toggleUserDnd"]); }
            },
            Notes: { show(scr) { calls.push(["Notes.show", scr]); } },
            Settings: {
                get bar() { return settingsState.bar; },
                get islandRest() { return settingsState.islandRest; },
                get islandTucked() { return settingsState.islandTucked; },
                set(k, v) { settingsState[k] = v; calls.push(["Settings.set", k, v]); }
            },
            Caffeine: { holdsUnlocked: false, toggle() { calls.push(["Caffeine.toggle"]); }, stay(a) { calls.push(["Caffeine.stay", a]); }, stop() { calls.push(["Caffeine.stop"]); } }
        };
        const fns = functions("shell/modules/island/NotchMenu.qml", ["trigger"], scope);

        fns.trigger("settings");
        fns.trigger("controls");
        fns.trigger("theme");
        fns.trigger("notes");
        fns.trigger("keys");
        fns.trigger("island-style");
        fns.trigger("island-tuck");
        fns.trigger("show-one:media");
        fns.trigger("show-hidden");
        fns.trigger("dnd");
        fns.trigger("caffeine");
        fns.trigger("caffeine-stay");
        scope.Caffeine.holdsUnlocked = true;
        fns.trigger("caffeine-stay");
        fns.trigger("updates");
        fns.trigger("lock");
        fns.trigger("power");

        expect(scope.shown).toBe(false);
        expect(calls).toEqual([
            ["Island.open", "settings", "DP-1", "pointer", "island"],
            ["Notifs.toggleCenter", "controls", "pointer", "DP-1"],
            ["Island.open", "theme", "DP-1", "pointer", "island"],
            ["Notes.show", "DP-1"],
            ["Island.open", "keys", "DP-1", "pointer", "island"],
            ["Settings.set", "islandTucked", false],
            ["Settings.set", "islandRest", "full"],
            ["Settings.set", "islandTucked", true],
            ["showOneHidden", "media"],
            ["showHidden"],
            ["Notifs.toggleUserDnd"],
            ["Caffeine.toggle"],
            ["Caffeine.stay", "on"],
            ["Caffeine.stop"],
            ["Island.open", "updates", "DP-1", "pointer", "island"],
            ["Island.lock"],
            ["Island.open", "power", "DP-1", "pointer", "island"]
        ]);
    });

    test("Island.lock closes overlays, respects KUWAI_DRYRUN, and delays kuwai lock", () => {
        expect(island).toMatch(/function lock\(\)/);
        expect(island).toContain('Quickshell.env("KUWAI_DRYRUN") === "1"');
        expect(island).toContain('Quickshell.execDetached([Paths.bin + "/kuwai", "lock"])');
    });
});
