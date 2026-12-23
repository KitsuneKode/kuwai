import { describe, expect, test } from "bun:test";
import { readFileSync } from "node:fs";
import { leftClick, menuInstead, ownsWindow } from "../../shell/services/trayClick.mjs";

describe("a tray icon's left click", () => {
  test("a menu-only item opens its menu", () => {
    expect(leftClick({ onlyMenu: true, hasMenu: true })).toBe("menu");
  });

  test("everything else is asked to activate first (a menu-only item without a menu too)", () => {
    expect(leftClick({ onlyMenu: false, hasMenu: true })).toBe("activate");
    expect(leftClick({ onlyMenu: false, hasMenu: false })).toBe("activate");
    expect(leftClick({ onlyMenu: true, hasMenu: false })).toBe("activate");
  });
});

describe("when activating did nothing, the menu opens instead", () => {
  const app = { id: "vesktop", title: "Vesktop", hasMenu: true, onlyMenu: false };
  const quiet = { app: true, moved: false, windowed: false };

  test("an app with a menu whose click brought no window", () => {
    expect(menuInstead(app, quiet)).toBe(true);
  });

  test("not when a window came, went or took focus", () => {
    expect(menuInstead(app, { ...quiet, moved: true })).toBe(false);
  });

  test("not when the app already has a window (it was in front: nothing to show)", () => {
    expect(menuInstead(app, { ...quiet, windowed: true })).toBe(false);
  });

  test("not for a system or hardware applet: its click may toggle something quietly", () => {
    expect(menuInstead(app, { ...quiet, app: false })).toBe(false);
  });

  test("never without a menu, never twice for a menu-only item", () => {
    expect(menuInstead({ ...app, hasMenu: false }, quiet)).toBe(false);
    expect(menuInstead({ ...app, onlyMenu: true }, quiet)).toBe(false);
  });
});

describe("whose window is it", () => {
  test("its id or title in the window class, either way round, case and punctuation aside", () => {
    expect(ownsWindow({ id: "vesktop", title: "Vesktop" }, ["kitty", "vesktop"])).toBe(true);
    expect(ownsWindow({ id: "steam", title: "" }, ["steam_app_0"])).toBe(false);
    expect(ownsWindow({ id: "chrome_status_icon_1", title: "Telegram Desktop" }, ["org.telegram.desktop"])).toBe(true);
    expect(ownsWindow({ id: "chrome_status_icon_1", title: "Slack" }, ["org.telegram.desktop"])).toBe(false);
    expect(ownsWindow({ id: "", title: "Telegram Desktop" }, ["TelegramDesktop"])).toBe(true);
    expect(ownsWindow({ id: "spotify-client", title: "Spotify" }, ["Spotify"])).toBe(true);
  });

  test("too-short names never match everything", () => {
    expect(ownsWindow({ id: "qt", title: "" }, ["qterminal"])).toBe(false);
    expect(ownsWindow({ id: "discord", title: "" }, ["", "x"])).toBe(false);
    expect(ownsWindow({ id: "discord", title: "" }, [])).toBe(false);
  });
});

describe("the tray row", () => {
  const src = readFileSync(new URL("../../shell/modules/island/TrayRow.qml", import.meta.url), "utf8");

  test("left click goes through the rule, right click opens the menu, and the wait is a Theme token", () => {
    expect(src).toContain('if (TrayClick.leftClick(it.modelData) === "menu") { it.toggleMenu(); return; }');
    expect(src).toContain("if (mouse.button === Qt.RightButton) it.toggleMenu();");
    expect(src).toContain("interval: Theme.trayAnswerMs");
    expect(src).toContain("onActivated:");
    expect(src).toContain("else leftClick();");
    const press = readFileSync(new URL("../../shell/components/Pressable.qml", import.meta.url), "utf8");
    expect(press).toContain("Accessible.onPressAction: press.activate()");
    const controls = readFileSync(new URL("../../shell/modules/notifications/DisplayView.qml", import.meta.url), "utf8");
    expect(controls).toContain("Bar.TrayRow {");
  });

  test("only items that could fall back wait for an answer", () => {
    expect(src).toContain("if (it.modelData.hasMenu && !it.modelData.onlyMenu) answer.restart();");
  });
});
