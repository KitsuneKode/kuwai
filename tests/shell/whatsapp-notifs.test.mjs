import { expect, test } from "bun:test";
import { readFileSync } from "node:fs";

const read = (p) => readFileSync(new URL("../../shell/" + p, import.meta.url), "utf8");

test("WhatsApp and ZapZap notifications map to WhatsApp with focusClass, per-chat grouping and icon fallback", () => {
    const src = read("services/NotifAdapters.qml");
    expect(src).toContain('n.desktopEntry === "com.rtosta.zapzap"');
    expect(src).toContain('app: "WhatsApp"');
    expect(src).toContain('focusClass: "com.rtosta.zapzap"');
    expect(src).toContain('groupKey: n.summary ? "whatsapp:" + n.summary : ""');
    expect(src).toContain('icon: root.imageOrIcon(n) || root.entryIcon("com.rtosta.zapzap")');
    expect(src).toContain('"zapzap": "com.rtosta.zapzap"');
});

test("clicking a history notification with focusClass wakes a tray-hidden or closed app", () => {
    const src = read("services/Notifs.qml");
    expect(src).toContain("function wakeApp(cls)");
    expect(src).toContain("if (entry && Apps.bringBack(entry)) return;");
    expect(src).toContain("if (entry) Apps.launch(entry);");
});
