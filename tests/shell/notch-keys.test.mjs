import { test, expect } from "bun:test";
import { readFileSync } from "node:fs";
import { join } from "node:path";
import { KEY, MOD } from "../../shell/services/keynav.mjs";
import {
    CHAR, smartGrab, dismissTarget, railKinds, railStep, jumpable, primaryOf, centerEnter,
    cardKey, walk, keyHints, primaryLabel, RAIL_ORDER,
} from "../../shell/services/notchKeys.mjs";
import { essentialsOf, chordId, ESSENTIALS } from "../../shell/services/shortcutMeta.mjs";

const ROOT = join(import.meta.dir, "..", "..");
const read = p => readFileSync(join(ROOT, p), "utf8");

test("smart grab: a held surface is released before anything else", () => {
    for (const held of ["card", "toasts", "rail", "menu"])
        expect(smartGrab({ held, card: true, toasts: 3 })).toBe("release");
});

test("smart grab: card, then toasts, then the capsule rail (the menu when no capsule answers)", () => {
    expect(smartGrab({ card: true, toasts: 2 })).toBe("card");
    expect(smartGrab({ card: false, toasts: 2 })).toBe("toasts");
    expect(smartGrab({ card: false, toasts: 0 })).toBe("rail");
    expect(smartGrab({})).toBe("rail");
});

test("dismiss latest: peek, then the front toast, then a card (never a ringing alarm), banner, moment", () => {
    expect(dismissTarget({ peek: true, toasts: 1, card: true, banner: true })).toBe("peek");
    expect(dismissTarget({ toasts: 2, card: true })).toBe("toast");
    expect(dismissTarget({ card: true, banner: true })).toBe("card");
    expect(dismissTarget({ card: true, alarm: true, banner: true })).toBe("banner");
    expect(dismissTarget({ card: true, alarm: true })).toBe("");
    expect(dismissTarget({ moment: true })).toBe("moment");
    expect(dismissTarget({})).toBe("");
});

test("capsule rail: a waiting agent leads, an idle one trails, the rest keep the fixed order", () => {
    expect(railKinds(["sys", "music", "agents", "min"], true)).toEqual(["agents", "music", "min", "sys"]);
    expect(railKinds(["sys", "music", "agents", "min"], false)).toEqual(["music", "min", "sys", "agents"]);
    expect(railKinds(["caffeine", "limits"], false)).toEqual(["limits", "caffeine"]);
    expect(railKinds([], true)).toEqual([]);
    expect(railKinds(["unknown"], false)).toEqual([]);
    expect(RAIL_ORDER.indexOf("music")).toBeLessThan(RAIL_ORDER.indexOf("min"));
    expect(RAIL_ORDER.indexOf("min")).toBeLessThan(RAIL_ORDER.indexOf("limits"));
    expect(RAIL_ORDER.indexOf("caffeine")).toBeLessThan(RAIL_ORDER.indexOf("sys"));
});

test("capsule rail: ← → cycle and wrap; an unknown current starts at an end", () => {
    const k = ["agents", "music", "sys"];
    expect(railStep(k, "agents", 1)).toBe("music");
    expect(railStep(k, "sys", 1)).toBe("agents");
    expect(railStep(k, "agents", -1)).toBe("sys");
    expect(railStep(k, "", 1)).toBe("agents");
    expect(railStep(k, "", -1)).toBe("sys");
    expect(railStep([], "music", 1)).toBe("");
    expect(railStep(["music"], "music", 1)).toBe("music");
});

test("jumpable: a jump, file, window, default action or web link; nothing else", () => {
    expect(jumpable({ jump: "1:2" })).toBe(true);
    expect(jumpable({ file: "/tmp/x.png" })).toBe(true);
    expect(jumpable({ focusClass: "kitty" })).toBe(true);
    expect(jumpable({ hasDefault: true })).toBe(true);
    expect(jumpable({ url: "https://example.com" })).toBe(true);
    expect(jumpable({ url: "javascript:alert(1)" })).toBe(false);
    expect(jumpable({ actions: [{ id: "a", text: "Mark read" }] })).toBe(false);
    expect(jumpable({})).toBe(false);
    expect(jumpable(null)).toBe(false);
});

test("primary: a code copies, an emphatic action runs, else open, else read", () => {
    expect(primaryOf({ otp: "123456", hasDefault: true })).toEqual({ kind: "otp" });
    expect(primaryOf({ actions: [{ id: "x", text: "Mark read" }, { id: "ok", text: "Approve" }] })).toEqual({ kind: "action", id: "ok" });
    expect(primaryOf({ critical: true, actions: [{ id: "s", text: "Snooze" }] })).toEqual({ kind: "action", id: "s" });
    expect(primaryOf({ actions: [{ id: "del", text: "Delete" }], hasDefault: true })).toEqual({ kind: "open" });
    expect(primaryOf({ actions: [{ id: "del", text: "Delete" }] })).toEqual({ kind: "preview" });
    expect(primaryOf({})).toEqual({ kind: "preview" });
    expect(primaryOf(null)).toEqual({ kind: "preview" });
});

test("primary label follows the primary", () => {
    expect(primaryLabel({ kind: "otp" })).toBe("Copy code");
    expect(primaryLabel({ kind: "preview" })).toBe("Read");
    expect(primaryLabel({ kind: "open" })).toBe("Open");
    expect(primaryLabel({ kind: "action", id: "ok" }, [{ id: "ok", text: "Approve" }])).toBe("Approve");
    expect(primaryLabel({ kind: "action", id: "gone" }, [])).toBe("Open");
});

test("center Enter: opens what can open, else the readable preview; P or Shift+Enter always preview", () => {
    expect(centerEnter({ hasDefault: true }, false)).toBe("open");
    expect(centerEnter({}, false)).toBe("preview");
    expect(centerEnter({ actions: [{ id: "a", text: "Archive" }] }, false)).toBe("preview");
    expect(centerEnter({ hasDefault: true }, true)).toBe("preview");
    expect(centerEnter(null, false)).toBe("preview");
});

test("card grammar: one set of keys on every surface", () => {
    const toast = { surface: "toast", actions: 2, canReply: true };
    expect(cardKey(KEY.Return, 0, toast)).toEqual({ cmd: "primary" });
    expect(cardKey(KEY.Enter, 0, toast)).toEqual({ cmd: "primary" });
    expect(cardKey(KEY.Space, 0, toast)).toEqual({ cmd: "primary" });
    expect(cardKey(KEY.Return, MOD.Shift, toast)).toEqual({ cmd: "preview" });
    expect(cardKey(CHAR.One, 0, toast)).toEqual({ cmd: "action", index: 0 });
    expect(cardKey(CHAR.Two, 0, toast)).toEqual({ cmd: "action", index: 1 });
    expect(cardKey(CHAR.Three, 0, toast)).toEqual({ cmd: "" });
    expect(cardKey(CHAR.R, 0, toast)).toEqual({ cmd: "reply" });
    expect(cardKey(CHAR.R, 0, { surface: "toast" })).toEqual({ cmd: "" });
    expect(cardKey(CHAR.C, 0, toast)).toEqual({ cmd: "copy" });
    expect(cardKey(CHAR.S, 0, toast)).toEqual({ cmd: "snooze" });
    expect(cardKey(CHAR.P, 0, toast)).toEqual({ cmd: "preview" });
    expect(cardKey(CHAR.D, 0, toast)).toEqual({ cmd: "dismiss" });
    expect(cardKey(KEY.Delete, 0, toast)).toEqual({ cmd: "dismiss" });
    expect(cardKey(KEY.Backspace, 0, toast)).toEqual({ cmd: "dismiss" });
    expect(cardKey(KEY.Delete, MOD.Shift, toast)).toEqual({ cmd: "clear-all" });
    expect(cardKey(KEY.Escape, 0, toast)).toEqual({ cmd: "release" });
    expect(cardKey(KEY.Escape, MOD.Control, toast)).toEqual({ cmd: "release" });
});

test("card grammar: modifier chords never fire a card key", () => {
    const toast = { surface: "toast", actions: 3, canReply: true };
    for (const k of [CHAR.One, CHAR.R, CHAR.C, CHAR.S, KEY.Return, KEY.Delete])
        for (const m of [MOD.Control, MOD.Alt, MOD.Meta])
            expect(cardKey(k, m, toast)).toEqual({ cmd: "" });
});

test("card grammar: arrows walk toasts, buttons, capsules or rows by surface", () => {
    const toast = { surface: "toast" };
    expect(cardKey(KEY.Down, 0, toast)).toEqual({ cmd: "walk", delta: 1 });
    expect(cardKey(KEY.Tab, 0, toast)).toEqual({ cmd: "walk", delta: 1 });
    expect(cardKey(KEY.Up, 0, toast)).toEqual({ cmd: "walk", delta: -1 });
    expect(cardKey(KEY.Backtab, MOD.Shift, toast)).toEqual({ cmd: "walk", delta: -1 });
    expect(cardKey(KEY.Right, 0, toast)).toEqual({ cmd: "button", delta: 1 });
    expect(cardKey(KEY.Left, 0, toast)).toEqual({ cmd: "button", delta: -1 });
    expect(cardKey(KEY.Home, 0, toast)).toEqual({ cmd: "edge", delta: -1 });
    expect(cardKey(KEY.End, 0, toast)).toEqual({ cmd: "edge", delta: 1 });

    expect(cardKey(KEY.Down, 0, { surface: "peek", expanded: false })).toEqual({ cmd: "expand" });
    expect(cardKey(KEY.Down, 0, { surface: "peek", expanded: true })).toEqual({ cmd: "button", delta: 1 });
    expect(cardKey(KEY.Up, 0, { surface: "peek" })).toEqual({ cmd: "button", delta: -1 });
    expect(cardKey(KEY.Tab, 0, { surface: "peek", expanded: false })).toEqual({ cmd: "button", delta: 1 });
    expect(cardKey(KEY.Backtab, MOD.Shift, { surface: "peek" })).toEqual({ cmd: "button", delta: -1 });
    expect(cardKey(KEY.Home, 0, { surface: "peek" })).toEqual({ cmd: "" });

    const rail = { surface: "rail" };
    expect(cardKey(KEY.Right, 0, rail)).toEqual({ cmd: "capsule", delta: 1 });
    expect(cardKey(KEY.Left, 0, rail)).toEqual({ cmd: "capsule", delta: -1 });
    expect(cardKey(KEY.Down, 0, rail)).toEqual({ cmd: "row", delta: 1 });
    expect(cardKey(KEY.Up, 0, rail)).toEqual({ cmd: "row", delta: -1 });
    expect(cardKey(CHAR.M, 0, rail)).toEqual({ cmd: "menu" });
    expect(cardKey(CHAR.M, 0, toast)).toEqual({ cmd: "" });
    expect(cardKey(KEY.Delete, MOD.Shift, rail)).toEqual({ cmd: "dismiss" });
});

test("walk wraps within the visible toasts and clamps a stale index", () => {
    expect(walk(0, 3, 1)).toBe(1);
    expect(walk(2, 3, 1)).toBe(0);
    expect(walk(0, 3, -1)).toBe(2);
    expect(walk(7, 3, 1)).toBe(0);
    expect(walk(0, 0, 1)).toBe(0);
});

test("keycap hints name only what the card can do", () => {
    expect(keyHints({ primary: "Read" })).toEqual([["↵", "Read"], ["C", "Copy"], ["⌫", "Dismiss"], ["Esc", "Done"]]);
    expect(keyHints({ actions: 1, canReply: true, otp: true, primary: "Copy code" }).map(h => h[0])).toEqual(["↵", "1", "R", "C", "⌫", "Esc"]);
    expect(keyHints({ actions: 5 })[1]).toEqual(["1–3", "Actions"]);
});

test("Essentials: the daily keys, pinned in order, found by their default chord", () => {
    expect(chordId("SUPER + SHIFT + ALT + n")).toBe("SUPER+ALT+SHIFT+N");
    expect(chordId("ALT + SUPER + SHIFT + N")).toBe(chordId("SUPER + SHIFT + ALT + N"));
    expect(chordId("SUPER + CTRL + Return")).toBe("SUPER+CTRL+RETURN");
    const entries = [
        { id: "b1", kind: "bind", group: "Shell", text: "Launcher", keys: "SUPER + A" },
        { id: "b2", kind: "bind", group: "Shell", text: "Notch card", keys: "SUPER + CTRL + ALT + K", aid: "SUPER+CTRL+RETURN" },
        { id: "b3", kind: "bind", group: "Shell", text: "Open newest", keys: "SUPER + SHIFT + ALT + N" },
        { id: "b4", kind: "bind", group: "Windows|Focus", text: "Other", keys: "SUPER + Q" },
        { id: "f:x", kind: "feature", group: "Features", text: "SUPER + A", keys: "SUPER + A" },
    ];
    const got = essentialsOf(entries);
    expect(got.map(e => e.id)).toEqual(["b2", "b3", "b1"]);
    expect(got.every(e => e.group === "Essentials" && e.sub === "Shell" && e.essential)).toBe(true);
    expect(entries[0].group).toBe("Shell");
    expect(ESSENTIALS.length).toBeGreaterThanOrEqual(8);
});

test("every Essentials chord is a real kuwai bind", () => {
    const binds = read("hypr/kuwai/binds.lua");
    const chords = [...binds.matchAll(/bind\(S \.\. "([^"]+)"/g)].map(m => chordId("SUPER" + m[1]));
    for (const id of ESSENTIALS) expect(chords).toContain(id);
});

test("the shell wires the new global shortcuts and the key grammar", () => {
    const sc = read("shell/modules/Shortcuts.qml");
    expect(sc.includes('name: "island-card"')).toBe(true);
    expect(sc.includes('name: "dismiss-latest"')).toBe(true);
    expect(sc.includes("NK.smartGrab(")).toBe(true);
    expect(sc.includes("NK.dismissTarget(")).toBe(true);
    for (const f of ["shell/modules/notifications/Popups.qml", "shell/modules/island/NotifPeek.qml", "shell/modules/island/IslandSplit.qml"])
        expect(read(f).includes("NK.cardKey(")).toBe(true);
    const view = read("shell/modules/notifications/NotificationsView.qml");
    expect(view.includes("Notifs.openOrPreview(")).toBe(true);
    expect(/function openItem\(item\) \{\s*if \(!root\.jumpable\(item\)\)/.test(read("shell/services/Notifs.qml"))).toBe(true);
});
