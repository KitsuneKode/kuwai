import { expect, test } from "bun:test";
import { appOf, meaning } from "../../shell/services/crashCard.mjs";

const apps = [
  { id: "firefox", name: "Firefox", startupClass: "firefox", command: ["/usr/lib/firefox/firefox", "%u"] },
  { id: "google-chrome", name: "Google Chrome", startupClass: "Google-chrome", command: ["/usr/bin/google-chrome-stable", "%U"] },
  { id: "dev.zed.Zed", name: "Zed", command: ["zeditor", "%U"] },
  { id: "org.kde.dolphin", name: "Dolphin", command: ["dolphin", "%u"] },
  { id: "terminal-app", name: "Some Script", command: ["python3", "/x.py"] },
  { id: "hidden", name: "Hidden", command: ["/usr/bin/hidden-helper"], noDisplay: true },
];
const id = exe => { const a = appOf(exe, apps); return a ? a.id : ""; };

test("the app behind a crashed program is found by path, name and folder", () => {
  expect(id("/usr/lib/firefox/firefox")).toBe("firefox");
  expect(id("/opt/google/chrome/chrome")).toBe("google-chrome");
  expect(id("/usr/lib/zed/zeditor")).toBe("dev.zed.Zed");
  expect(id("/usr/bin/dolphin")).toBe("org.kde.dolphin");
  expect(id("/usr/bin/dolphin (deleted)")).toBe("org.kde.dolphin");
  expect(id("zed")).toBe("dev.zed.Zed");
});

test("a helper, a language and a hidden entry are not an app to reopen", () => {
  for (const exe of ["/usr/lib/xdg-desktop-portal-hyprland", "/usr/bin/python3", "/usr/bin/python3.14", "/usr/lib/electron39/electron", "/usr/bin/hidden-helper", "/usr/bin/env", "", null, "/"])
    expect([exe, id(exe)]).toEqual([exe, ""]);
  expect(appOf("/usr/bin/firefox", null)).toBe(null);
});

test("a click reopens when there is something to reopen, else explains", () => {
  expect(meaning("default", true)).toBe("reopen");
  expect(meaning("reopen", true)).toBe("reopen");
  expect(meaning("default", false)).toBe("why");
  expect(meaning("why", true)).toBe("why");
  expect(meaning("dismiss", true)).toBe("");
});
