import { describe, expect, test } from "bun:test";
import { readFileSync } from "node:fs";
import { resolve } from "node:path";
import { functions } from "../helpers/qml.mjs";

const ROOT = resolve(import.meta.dir, "../..");
const soundPath = resolve(ROOT, "shell/modules/notifications/SoundView.qml");
const src = readFileSync(soundPath, "utf8");

describe("SoundView output clarity and ranking helpers", () => {
    test("rankSinks preserves Outputs priority order and places unlisted sinks last", () => {
        const Outputs = {
            rows: [
                { name: "alsa_output.usb-ja11" },
                { name: "bluez_output.sony" },
                { name: "alsa_output.pci-builtin" },
            ],
        };
        const { rankSinks } = functions("shell/modules/notifications/SoundView.qml", ["rankSinks"], { Outputs });
        const input = [
            { name: "alsa_output.usb-new-dac" },
            { name: "alsa_output.pci-builtin" },
            { name: "alsa_output.usb-ja11" },
            { name: "bluez_output.sony" },
        ];
        const snapshot = input.map(s => s.name);
        const ordered = rankSinks(input);
        expect(ordered.map(s => s.name)).toEqual([
            "alsa_output.usb-ja11",
            "bluez_output.sony",
            "alsa_output.pci-builtin",
            "alsa_output.usb-new-dac",
        ]);
        expect(input.map(s => s.name)).toEqual(snapshot);
    });

    test("deviceName, deviceSearchText, and outputLabel combine friendly titles and raw PipeWire names", () => {
        const devs = {
            "alsa_output.usb-ja11": { title: "FiiO JA11", detail: "Kiwi Ears Cadenza" },
        };
        const Outputs = { dev: name => devs[name] || null };
        const api = functions(
            "shell/modules/notifications/SoundView.qml",
            ["deviceName", "deviceSearchText", "outputLabel"],
            { Outputs },
        );

        const ja11 = {
            name: "alsa_output.usb-ja11",
            nickname: "JadeAudio JA11",
            description: "JadeAudio JA11 Analog Stereo",
        };
        const mic = {
            name: "alsa_input.usb-mic",
            nickname: "USB Mic",
            description: "USB Audio Mono",
        };

        expect(api.deviceName(ja11)).toBe("FiiO JA11");
        expect(api.deviceName(mic)).toBe("USB Mic");
        expect(api.deviceName(null)).toBe("");
        expect(api.outputLabel(ja11)).toBe("FiiO JA11");
        expect(api.outputLabel(null)).toBe("No output");

        const searchText = api.deviceSearchText(ja11);
        expect(searchText).toContain("FiiO JA11");
        expect(searchText).toContain("Kiwi Ears Cadenza");
        expect(searchText).toContain("JadeAudio JA11 Analog Stereo");
    });

    test("effectiveTarget resolves EasyEffects and null stream targets to activeOutput", () => {
        const ja11 = { name: "alsa_output.usb-ja11" };
        const speakers = { name: "alsa_output.pci-builtin" };
        const ee = { name: "easyeffects_sink" };
        const view = { activeOutput: ja11 };
        const { effectiveTarget } = functions("shell/modules/notifications/SoundView.qml", ["effectiveTarget"], { view });

        expect(effectiveTarget(null)).toBe(ja11);
        expect(effectiveTarget(ee)).toBe(ja11);
        expect(effectiveTarget(speakers)).toBe(speakers);
    });

    test("route and pickOutput guard missing inputs and dispatch safe arguments", () => {
        const spawned = [];
        const played = [];
        const view = {};
        const runner = {
            createObject(_parent, props) {
                const proc = { command: props.command, running: false };
                spawned.push(proc);
                return proc;
            },
        };
        const Outputs = { play: name => played.push(name) };
        const api = functions("shell/modules/notifications/SoundView.qml", ["route", "pickOutput"], { view, runner, Outputs });

        api.route(null, { name: "alsa_output.usb-ja11" });
        api.route({ properties: {} }, { name: "alsa_output.usb-ja11" });
        api.route({ properties: { "object.serial": 42 } }, null);
        expect(spawned).toEqual([]);

        api.route({ properties: { "object.serial": 42 } }, { name: "alsa_output.usb-ja11" });
        expect(spawned).toEqual([{ command: ["pactl", "move-sink-input", "42", "alsa_output.usb-ja11"], running: true }]);

        api.pickOutput(null);
        api.pickOutput({});
        api.pickOutput({ name: "alsa_output.usb-ja11" });
        expect(played).toEqual(["alsa_output.usb-ja11"]);
    });
});

describe("SoundView keyboard navigation helpers", () => {
    const mkControl = (id, opts = {}) => ({
        id,
        visible: opts.visible !== false,
        enabled: opts.enabled !== false,
        activeFocusOnTab: opts.activeFocusOnTab !== false,
    });

    test("moveStrip steps left and right across Mic, Apps, and Master with part fallback", () => {
        const focused = [];
        const micStrip = {
            visible: true,
            routeControl: mkControl("mic-route", { activeFocusOnTab: false }),
            faderControl: mkControl("mic-fader"),
            muteControl: mkControl("mic-mute", { activeFocusOnTab: false }),
        };
        const appStrip = {
            visible: true,
            routeControl: mkControl("app-route"),
            faderControl: mkControl("app-fader"),
            muteControl: mkControl("app-mute"),
        };
        const masterStrip = {
            visible: true,
            routeControl: mkControl("master-route", { activeFocusOnTab: false }),
            faderControl: mkControl("master-fader"),
            muteControl: mkControl("master-mute"),
        };
        const appRepeater = { count: 1, itemAt: i => (i === 0 ? appStrip : null) };
        const keys = { focusOn: (it, forward) => { focused.push([it.id, forward]); return true; } };
        const api = functions(
            "shell/modules/notifications/SoundView.qml",
            ["allStrips", "focusStrip", "moveStrip"],
            { micStrip, appRepeater, masterStrip, keys },
        );

        expect(api.allStrips()).toEqual([micStrip, appStrip, masterStrip]);
        expect(api.moveStrip(micStrip, "fader", -1)).toBe(false);
        expect(api.moveStrip(micStrip, "fader", 1)).toBe(true);
        expect(api.moveStrip(appStrip, "route", 1)).toBe(true);
        expect(api.moveStrip(masterStrip, "mute", -1)).toBe(true);
        expect(api.moveStrip(appStrip, "mute", -1)).toBe(true);
        expect(api.moveStrip(masterStrip, "fader", 1)).toBe(false);

        expect(focused).toEqual([
            ["app-fader", true],
            ["master-fader", true],
            ["app-mute", false],
            ["mic-fader", false],
        ]);
    });

    test("moveOutputPill and focusOutputPill navigate output switcher pills within bounds", () => {
        const pills = [{ id: "pill-0" }, { id: "pill-1" }, { id: "pill-2" }];
        const focused = [];
        const outputPillRepeater = { count: pills.length, itemAt: i => pills[i] || null };
        const keys = { focusOn: (it, forward) => { focused.push([it.id, forward]); return true; } };
        const api = functions(
            "shell/modules/notifications/SoundView.qml",
            ["moveOutputPill", "focusOutputPill"],
            { outputPillRepeater, keys },
        );

        expect(api.moveOutputPill(0, -1)).toBe(false);
        expect(api.moveOutputPill(0, 1)).toBe(true);
        expect(api.moveOutputPill(2, 1)).toBe(false);
        expect(api.focusOutputPill(2, true)).toBe(true);
        expect(api.focusOutputPill(0, false)).toBe(true);
        expect(api.focusOutputPill(9, true)).toBe(false);

        expect(focused).toEqual([
            ["pill-1", true],
            ["pill-2", true],
            ["pill-0", false],
        ]);
    });
});

describe("SoundView visibility, UX, and accessibility contracts", () => {
    test("outputOverview renders above mixerSection with current vs available clarity and empty states", () => {
        const overviewAt = src.indexOf("id: outputOverview");
        const mixerAt = src.indexOf("id: mixerSection");
        const devicesAt = src.indexOf("id: outputDeviceList");
        expect(overviewAt).toBeGreaterThan(-1);
        expect(mixerAt).toBeGreaterThan(overviewAt);
        expect(devicesAt).toBeGreaterThan(mixerAt);

        expect(src).toContain('"No audio outputs available"');
        expect(src).toContain('"No matching outputs"');
        expect(src).toContain('"No matching audio devices"');
        expect(src).toContain('"None available"');
        expect(src).toContain('"Only output"');
        expect(src).toContain('total + " available"');
        expect(src).toContain('!view.activeOutput ? "None" : view.outputMuted ? "Muted" : "Current"');
    });

    test("outputDeviceList, masterStrip, and routeMenu reflect activeOutput instead of raw easyeffects sink", () => {
        expect(src).toMatch(/id: outputDeviceList[\s\S]{0,220}nodes: view\.orderedSinks[\s\S]{0,120}current: view\.activeOutput/);
        expect(src).toMatch(/id: masterStrip[\s\S]{0,320}caption: view\.deviceName\(view\.activeOutput\)/);
        expect(src).toMatch(/id: routeMenu[\s\S]{0,220}enabled: view\.routeFor !== null/);
        expect(src).toContain('view.deviceName(sink) + (sink === view.activeOutput ? " · Current" : "")');
        expect(src).toContain("onShownChanged: if (!shown) routeMenu.close()");
        expect(src).toContain("if (e.key === Qt.Key_Escape && view.back())");
    });

    test("output pills, faders, route chips, and strip scrolling provide keyboard, mouse, and screen-reader support", () => {
        expect(src).toContain("ScrollFade { flickable: strips; horizontal: true; active: view.shown }");
        expect(src).toContain('Accessible.role: Accessible.RadioButton');
        expect(src).toContain('outputPill.label + (outputPill.current ? ", current output" : ", available output")');
        expect(src).toContain('label: strip.title + " volume"');
        expect(src).toContain('!strip.audio ? "Unavailable" : strip.muted ? "Muted, " + Math.round(strip.vol * 100) + "%" : Math.round(strip.vol * 100) + "%"');
        expect(src).toContain("view.moveStrip(strip, \"fader\"");
        expect(src).toContain("view.moveStrip(strip, \"mute\"");
        expect(src).toContain("view.moveStrip(strip, \"route\"");
        expect(src).toContain("view.moveOutputPill(outputPill.index, 1)");
        expect(src).toContain("Qt.Key_Menu || (e.key === Qt.Key_F10 && (e.modifiers & Qt.ShiftModifier))");
        expect(src).toContain("readonly property int cols: width >= Theme.sp(260) ? 2 : 1");
    });
});
