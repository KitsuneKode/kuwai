import { expect, test } from "bun:test";
import { readFileSync } from "node:fs";

const read = path => readFileSync(new URL("../../" + path, import.meta.url), "utf8");
const panel = read("shell/modules/island/SettingsPanel.qml");
const page = name => read(`shell/modules/island/Settings${name}Page.qml`);

test("seen notifications kept with no time limit say until cleared, not never", () => {
    expect(panel).toContain("SettingsNotificationsPage {}");
    expect(page("Notifications")).toContain('{ id: "0", label: "Until cleared" }]\n                current: String(Settings.notifKeepSeenHours)');
});

test("More… beside the films opens Themes on its Screensaver tab", () => {
    expect(panel).toContain("SettingsSaverPage { settings: settings }");
    expect(page("Saver")).toContain('text: "More…"\n                    onClicked: { Island.themeMode = "saver"; Island.open("theme", Island.screen, Island.via); }');
});

test("the diagnose prompt opens Settings on Agents & Assistant, where the opt-in is", () => {
    const crashes = read("shell/services/Crashes.qml");
    expect(crashes).toMatch(/if \(!Settings\.assistantOptIn\) \{\n\s*Settings\.set\("seenAssistantPrompt", true\);\n\s*Island\.settingsPage = "agents";\n\s*Island\.open\("settings"/);
});

test("Music at rest is a row of the bar at rest, not of On hover; the workspace count has one control", () => {
    expect(/id: islandPage\n\s*SettingsIslandPage \{/.test(panel)).toBe(true);
    const bar = page("Island");
    const hover = bar.slice(bar.indexOf('title: "On hover"'));
    expect(bar).toContain('label: "Music at rest"');
    expect(hover).not.toContain('label: "Music at rest"');
    const every = panel + ["Lock", "Launcher", "Time", "Notifications", "Appearance", "Keyboard", "Pointer", "Displays", "Island", "Power", "Saver"].map(page).join("\n");
    expect(every.match(/key: "workspaceCount"/g).length).toBe(1);
    const schema = JSON.parse(read("shell/config/settings-schema.json"));
    expect(schema.settings.find(e => e.key === "restMedia").group).toBe("At rest");
});
