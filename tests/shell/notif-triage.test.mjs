import { expect, test } from "bun:test";
import { triage, authAsk, tellsAnyway } from "../../shell/services/notifTriage.mjs";
import { functions } from "../helpers/qml.mjs";

const n = (o) => ({ app: "", summary: "", body: "", urgency: 1, actions: [], hints: {}, ...o });
const kitty = { appId: "kitty", class: "kitty", title: "~/Projects/rice" };

test("the shell's and HyDE's own status never reaches the list", () => {
    expect(triage(n({ app: "󰸉 Live Wallpaper", summary: "▶ 27-girl-behind-curtains.mp4" }))).toBe("drop");
    expect(triage(n({ app: "HyDE Alert", summary: "01-kami.jpg" }))).toBe("drop");
    expect(triage(n({ app: "Brightness", summary: "40%", hints: { value: 40 } }))).toBe("drop");
    expect(triage(n({ app: "HyDE Notify", summary: "muted" }))).toBe("drop");
    expect(triage(n({ app: "notify-send", summary: "x", hints: { "x-dunst-stack-tag": "volume" } }))).toBe("drop");
});

test("real news that starts with a number or names a picture stays", () => {
    expect(triage(n({ app: "Thunderbird", summary: "3 new messages" }))).toBe("keep");
    expect(triage(n({ app: "Signal", summary: "1 missed call" }))).toBe("keep");
    expect(triage(n({ app: "Discover", summary: "12 updates available" }))).toBe("keep");
    expect(triage(n({ app: "Calendar", summary: "10:30 Stand-up" }))).toBe("keep");
    expect(triage(n({ app: "KDE Connect", summary: "IMG_2041.jpg" }))).toBe("keep");
    expect(triage(n({ app: "Firefox", summary: "report-final.png" }))).toBe("keep");
    expect(triage(n({ app: "Volume", summary: "Volume: 40%" }))).toBe("drop");
    expect(triage(n({ app: "notify-send", summary: "wall-07.png" }))).toBe("drop");
});

test("an app can't hide its own news behind a level hint, and a short title isn't 'what you're looking at'", () => {
    expect(triage(n({ app: "notify-send", summary: "x", hints: { "x-dunst-stack-tag": "volume" } }))).toBe("drop");
    expect(triage(n({ app: "Firefox", summary: "New sign-in", body: "from a new device", hints: { value: 1 } }))).toBe("keep");
    expect(triage(n({ app: "Firefox", summary: "Downloading", hints: { value: 40 } }))).toBe("keep");
    expect(triage(n({ app: "Bank", summary: "Code 4411", hints: { "x-dunst-stack-tag": "volume" } }))).toBe("keep");
    expect(triage(n({ app: "kitty", summary: "a", body: "x" }), kitty)).toBe("keep");
    expect(triage(n({ app: "kitty", summary: "", body: "x" }), kitty)).toBe("keep");
    expect(triage(n({ app: "kitty", summary: "rice", body: "x" }), kitty)).toBe("drop");
});

test("history keeps rows that only look like status", async () => {
    const { storedStatus } = await import("../../shell/services/notifTriage.mjs");
    expect(storedStatus({ app: "Signal", title: "muted" })).toBe(false);
    expect(storedStatus({ app: "Wallet", title: "receipt.png" })).toBe(false);
    expect(storedStatus({ app: "󰸉 Live Wallpaper", title: "▶ 27.mp4" })).toBe(true);
    expect(storedStatus({ app: "HyDE Alert", title: "01-kami.jpg" })).toBe(true);
});

test("a failure in that status still shows once, and isn't kept", () => {
    expect(triage(n({ app: "HyDE Alert", summary: "Wallpaper not found" }))).toBe("keep");
    expect(triage(n({ app: "󰸉 Live Wallpaper", summary: "mpvpaper not installed" }))).toBe("toast");
});

test("the window you're in telling you what you just saw is dropped", () => {
    expect(triage(n({ app: "kitty", summary: "kitty", body: "Command make finished with status 0" }), kitty)).toBe("drop");
    expect(triage(n({ app: "kitty", summary: "kitty", body: "Command make finished with status 0" }), { appId: "zen", class: "zen", title: "x" })).toBe("keep");
});

test("a chat in the focused app about another conversation is kept", () => {
    const wa = { appId: "zapzap", class: "zapzap", title: "Ada — ZapZap" };
    expect(triage(n({ app: "ZapZap", summary: "Lin", body: "are you around?" }), wa)).toBe("keep");
    expect(triage(n({ app: "ZapZap", summary: "Ada", body: "ok" }), wa)).toBe("drop");
});

test("what needs you stays", () => {
    expect(triage(n({ app: "Gmail", summary: "Invoice", body: "due Friday" }), kitty)).toBe("keep");
    expect(triage(n({ app: "kitty", summary: "Kitty", body: "is asking for your password", actions: [{ identifier: "jump", text: "Jump" }] }), kitty)).toBe("keep");
    expect(triage(n({ app: "Battery", summary: "Battery 4%", urgency: 2, hints: { value: 4 } }))).toBe("keep");
});

test("a transient one toasts and is never written", () => {
    expect(triage(n({ app: "Doctor", summary: "Smoke test", transient: true }))).toBe("toast");
});

test("auth prompts are recognised for retiring once answered", () => {
    expect(authAsk({ app: "kitty", body: "sudo is asking for your password" })).toBe(true);
    expect(authAsk({ app: "kitty", body: "pkexec is waiting for a yes or a no" })).toBe(true);
    expect(authAsk({ app: "Gmail", body: "your password was changed" })).toBe(false);
});

test("a toast-only notification is never written to the history file", async () => {
    const { persisted } = await import("../../shell/services/notifUndo.mjs");
    const items = [{ id: 1, discard: false, fleeting: true }, { id: 2, discard: false }];
    expect(persisted(items, [], null, null).map(i => i.id)).toEqual([2]);
});

test("a fleeting update never takes over a kept card, and a kept one makes its card kept", () => {
    const src = require("node:fs").readFileSync(new URL("../../shell/services/Notifs.qml", import.meta.url), "utf8");
    expect(src).toContain("const twin = near && !(fleeting && !near.fleeting) ? near : null;");
    expect(src).toContain("twin.fleeting = fleeting;");
});

test("Ghostty and external terminal agent notices are recognized as agents and deduplicated", async () => {
    const { isAgent, kindOf, placeFor, agentEcho, fromTerminal } = await import("../../shell/services/notifTriage.mjs");
    expect(fromTerminal({ desktopEntry: "com.mitchellh.ghostty", app: "" })).toBe(true);
    expect(agentEcho({ desktopEntry: "com.mitchellh.ghostty", summary: "Claude Code", body: "Agent turn complete" })).toBe("done");
    expect(agentEcho({ desktopEntry: "com.mitchellh.ghostty", summary: "Codex", body: "Approval requested" })).toBe("needs");

    const claudeNeeds = { app: "Claude Code", title: "Claude needs your permission", body: "", severity: "normal", urgency: 1 };
    const claudeDone = { app: "Claude Code", title: "Task completed", body: "", severity: "normal", urgency: 1 };
    const codexLimit = { app: "Codex", title: "Usage limit reached", body: "", severity: "normal", urgency: 1 };
    expect(isAgent(claudeNeeds)).toBe(true);
    expect(kindOf(claudeNeeds)).toBe("agent-needs");
    expect(placeFor(claudeNeeds, { bar: "island" })).toBe("notch");
    expect(isAgent(claudeDone)).toBe(true);
    expect(kindOf(claudeDone)).toBe("agent-done");
    expect(placeFor(claudeDone, { bar: "island" })).toBe("none");
    expect(kindOf(codexLimit)).toBe("agent-limit");
});

test("Notifs.deliver never double-fires on both a side toast and Moments/peek", async () => {
    const { functions } = await import("../helpers/qml.mjs");
    const calls = [];
    const mk = (ctx) => functions("shell/services/Notifs.qml", ["deliver"], {
        Settings: { bar: ctx.bar || "island", islandTucked: !!ctx.tucked },
        Moments: {
            agentNote: () => calls.push("agentNote"),
            kittyNote: () => calls.push("kittyNote")
        },
        Triage: { isAgent: i => i.app === "T3 Code" || !!i.jump || i.app === "Claude Code" },
        placeOf: () => ctx.place || "notch",
        islandFor: () => !!ctx.islandFor,
        showPeek: () => calls.push("peek"),
        arrived: () => calls.push("arrived")
    });

    calls.length = 0;
    mk({ bar: "island", place: "side" }).deliver({ app: "T3 Code", popup: true }, false);
    expect(calls).toEqual(["arrived"]);

    calls.length = 0;
    mk({ bar: "waybar", place: "notch" }).deliver({ app: "T3 Code", popup: false }, false);
    expect(calls).toEqual(["arrived"]);

    calls.length = 0;
    mk({ bar: "island", tucked: true, place: "notch" }).deliver({ app: "Codex", jump: "1:2", popup: false }, false);
    expect(calls).toEqual(["arrived"]);

    calls.length = 0;
    mk({ bar: "island", tucked: false, place: "notch" }).deliver({ app: "T3 Code", popup: false }, false);
    expect(calls).toEqual(["agentNote", "arrived"]);

    calls.length = 0;
    mk({ bar: "island", islandFor: true, place: "notch" }).deliver({ app: "Battery", popup: true }, false);
    expect(calls).toEqual(["arrived"]);
});

test("a short-lived notice the notch would show is told, then leaves", () => {
    const now = { away: false, calm: false, place: "notch" };
    const critical = { app: "Battery", urgency: 2, severity: "critical" };
    expect(tellsAnyway(critical, now)).toBe(true);
    expect(tellsAnyway(critical, Object.assign({}, now, { away: true }))).toBe(false);
    expect(tellsAnyway(critical, Object.assign({}, now, { place: "centre" }))).toBe(false);
    expect(tellsAnyway({ app: "Codex", severity: "critical" }, now)).toBe(false);
    const gone = [];
    const peek = { fleeting: true }, waiting = { fleeting: true }, read = { fleeting: true }, toast = { fleeting: true, popup: true }, told = { fleeting: true }, kept = {};
    functions("shell/services/Notifs.qml", ["endFleeting"], { items: [peek, waiting, read, toast, told, kept], peek, peekQueue: [waiting], reading: read, dismiss: i => gone.push(i) }).endFleeting();
    expect(gone).toEqual([told]);
});
