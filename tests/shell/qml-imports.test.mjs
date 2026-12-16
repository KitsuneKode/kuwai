import { expect, test } from "bun:test";
import { readFileSync } from "node:fs";
import { execSync } from "node:child_process";
import { join } from "node:path";
import { blankCode } from "../helpers/qmlsource.mjs";

const ROOT = join(import.meta.dir, "..", "..");

const PROVIDERS = {
    "Quickshell": ["Quickshell", "PanelWindow", "FloatingWindow", "PopupWindow", "ShellRoot", "Variants", "Scope", "LazyLoader", "ScriptModel", "DesktopEntries", "SystemClock"],
    "Quickshell.Io": ["Process", "FileView", "StdioCollector", "SplitParser", "IpcHandler", "JsonAdapter", "Socket"],
    "Quickshell.Wayland": ["WlrLayer", "WlrLayershell", "WlrKeyboardFocus", "WlSessionLock", "WlSessionLockSurface", "ScreencopyView", "IdleMonitor", "IdleInhibitor", "ToplevelManager"],
    "Quickshell.Hyprland": ["Hyprland", "HyprlandFocusGrab", "GlobalShortcut"],
    "Quickshell.Widgets": ["ClippingRectangle", "IconImage", "WrapperItem", "WrapperRectangle", "WrapperMouseArea"],
    "Quickshell.Services.Pipewire": ["Pipewire", "PwObjectTracker", "PwNodeLinkTracker"],
    "Quickshell.Services.Mpris": ["Mpris", "MprisPlaybackState"],
    "Quickshell.Services.UPower": ["UPower", "UPowerDeviceState", "UPowerDeviceType", "PowerProfiles", "PowerProfile"],
    "Quickshell.Services.Pam": ["PamContext", "PamResult"],
    "Quickshell.Services.Notifications": ["NotificationServer", "NotificationUrgency"],
    "Quickshell.Services.SystemTray": ["SystemTray"],
    "Quickshell.Bluetooth": ["Bluetooth", "BluetoothDeviceState", "BluetoothAdapterState"],
    "Quickshell.Networking": ["Networking"],
    "QtQuick.Effects": ["MultiEffect"],
    "QtQuick.Layouts": ["RowLayout", "ColumnLayout", "GridLayout", "Layout"],
    "QtQuick.Shapes": ["Shape", "ShapePath"],
};

export function missingImports(source) {
    const imported = new Set();
    const lines = blankCode(source).split("\n").map((line, n) => {
        const m = line.match(/^\s*import\s+([A-Za-z_][\w.]*)(?:\s+\d+(?:\.\d+)?)?\s*(as\s+\w+)?\s*;?\s*$/);
        if (m && !m[2]) imported.add(m[1]);
        return /^\s*(import|pragma)\b/.test(line) ? "" : line;
    });
    const missing = [];
    for (const [module, names] of Object.entries(PROVIDERS)) {
        if (imported.has(module)) continue;
        for (const name of names) {
            const use = new RegExp(`(?<![\\w$.])${name}(?![\\w$])(?!\\s*:)`);
            const at = lines.findIndex(l => use.test(l));
            if (at >= 0) missing.push({ name, module, line: at + 1 });
        }
    }
    return missing;
}

test("every QML file imports the module of each Quickshell or Qt type it uses", () => {
    const files = execSync("git ls-files 'shell/*.qml' 'shell/**/*.qml'", { cwd: ROOT, encoding: "utf8" })
        .split("\n").filter(Boolean);
    expect(files.length).toBeGreaterThan(100);
    const bad = [];
    for (const f of files) {
        for (const m of missingImports(readFileSync(join(ROOT, f), "utf8")))
            bad.push(`${f}:${m.line} uses ${m.name} without import ${m.module}`);
    }
    expect(bad).toEqual([]);
});

test("a provided name is never shadowed by a kuwai QML file", () => {
    const files = execSync("git ls-files 'shell/*.qml' 'shell/**/*.qml'", { cwd: ROOT, encoding: "utf8" }).split("\n");
    const own = new Set(files.map(f => f.split("/").pop().replace(/\.qml$/, "")));
    expect(Object.values(PROVIDERS).flat().filter(n => own.has(n))).toEqual([]);
});

test("a Settings page without import Quickshell.Hyprland is caught", () => {
    const source = readFileSync(join(ROOT, "shell/modules/island/SettingsIslandPage.qml"), "utf8");
    expect(source).toContain("import Quickshell.Hyprland\n");
    const reverted = source.replace("import Quickshell.Hyprland\n", "");
    expect(missingImports(reverted).map(m => m.name)).toContain("Hyprland");
});

test("comments, strings, qualified names and property keys are not uses", () => {
    const src = [
        "import QtQuick",
        "import Quickshell.Services.Mpris as M",
        "// Hyprland.focusedMonitor and MultiEffect { }",
        "/* PanelWindow {",
        "   } */",
        "Item {",
        "    property string a: \"Hyprland.dispatch\"",
        "    property string b: 'Layout.fillWidth'",
        "    property var c: ({ Hyprland: 1 })",
        "    property var d: M.Mpris.players",
        "    property var e: root.Process",
        "    property string f: `Pipewire.ready`",
        "    property string g: x.replace(/'/g, \"'\") // Hyprland.x",
        "    property real h: 4 / 2 // Hyprland.y",
        "}",
    ].join("\n");
    expect(missingImports(src)).toEqual([]);
    expect(missingImports("import QtQuick\nConnections { target: Hyprland }").map(m => m.module)).toEqual(["Quickshell.Hyprland"]);
    expect(missingImports("import QtQuick\nItem { MultiEffect { } }").map(m => m.module)).toEqual(["QtQuick.Effects"]);
    expect(missingImports("import QtQuick\nItem { Layout.fillWidth: true }").map(m => m.module)).toEqual(["QtQuick.Layouts"]);
    expect(missingImports("import QtQuick\nimport Quickshell.Services.Mpris as M\nItem { x: Mpris.players }").map(m => m.name)).toEqual(["Mpris"]);
});
