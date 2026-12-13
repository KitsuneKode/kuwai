import { expect, test } from "bun:test";
import { readFileSync } from "node:fs";
import { functions } from "../helpers/qml.mjs";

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

test("notification activation uses the launcher's tray recovery and falls back to focus for an unknown class", () => {
    const entry = { id: "com.rtosta.zapzap", command: ["zapzap"] };
    const calls = [];
    const Apps = functions("shell/services/Apps.qml", ["launch"], {
        bringBack: () => "tray", lastUserLaunchAt: 0, backing: null,
        backCheck: { restart: () => calls.push("verify") }
    });
    const n = functions("shell/services/Notifs.qml", ["wakeApp"], {
        Apps, DesktopEntries: { byId: id => id === entry.id ? entry : null },
        focusDelay: { focus: cls => calls.push(cls) }
    });
    n.wakeApp(entry.id);
    n.wakeApp("unknown");
    expect(Apps.backing.entry).toBe(entry);
    expect(calls).toEqual(["verify", "unknown"]);
});
