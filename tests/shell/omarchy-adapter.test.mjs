import { describe, expect, test } from "bun:test";
import { readFileSync } from "node:fs";
import { actionArgv, lockPam, notifExtras, parseActions, parseArgv, safeGlyph } from "../../shell/services/omarchy.mjs";

const src = p => readFileSync(new URL("../../shell/" + p, import.meta.url), "utf8");

describe("click commands (omarchy-exec-argv)", () => {
    test("a JSON argv of Omarchy's own commands is kept as words", () => {
        expect(parseArgv('["omarchy-system","reboot"]')).toEqual(["omarchy-system", "reboot"]);
        expect(parseArgv('["xdg-open","/home/u/file name.pdf"]')).toEqual(["xdg-open", "/home/u/file name.pdf"]);
        expect(parseArgv(["omarchy-kernel", "set", "x; rm -rf ~"])).toEqual(["omarchy-kernel", "set", "x; rm -rf ~"]);
    });
    test("anything else is refused", () => {
        for (const bad of ['["sh","-c","id"]', '["/usr/bin/omarchy-x"]', '["-omarchy"]', '[]', '"omarchy-x"', "not json",
                           '["omarchy-x",1]', '["omarchy-x","a\\u0000b"]', JSON.stringify(Array(33).fill("omarchy-x")),
                           JSON.stringify(["omarchy-x", "a".repeat(3000)]), "", null, undefined])
            expect(parseArgv(bad)).toBeNull();
    });
});

describe("buttons (omarchy-actions)", () => {
    const hints = { "omarchy-actions": JSON.stringify([{ label: "Reboot", argv: ["omarchy-system", "reboot"] }, { label: "Later\n", argv: ["omarchy-snooze"] }]) };
    test("up to three, each a label and an argv", () => {
        expect(parseActions(hints["omarchy-actions"])).toEqual([{ text: "Reboot", argv: ["omarchy-system", "reboot"] }, { text: "Later", argv: ["omarchy-snooze"] }]);
        expect(parseActions(JSON.stringify(Array(4).fill({ label: "x", argv: ["omarchy-x"] })))).toEqual([]);
        expect(parseActions(JSON.stringify([{ label: "ok", argv: ["omarchy-x"] }, { label: "bad", argv: ["sh"] }]))).toEqual([]);
    });
    test("the first is also the click; ids map back to their argv", () => {
        const x = notifExtras(hints);
        expect(x.click).toEqual(["omarchy-system", "reboot"]);
        expect(x.actions.map(a => [a.id, a.text])).toEqual([["omarchy-action-0", "Reboot"], ["omarchy-action-1", "Later"]]);
        expect(actionArgv(hints, "omarchy-action-1")).toEqual(["omarchy-snooze"]);
        expect(actionArgv(hints, "default")).toBeNull();
        expect(actionArgv(hints, "omarchy-action-7")).toBeNull();
    });
    test("an explicit click command wins over the first button", () => {
        expect(notifExtras({ ...hints, "omarchy-exec-argv": '["xdg-open","/tmp/x"]' }).click).toEqual(["xdg-open", "/tmp/x"]);
    });
    test("no hints: nothing", () => {
        expect(notifExtras({})).toEqual({ click: null, actions: [], glyph: "" });
        expect(notifExtras(undefined)).toEqual({ click: null, actions: [], glyph: "" });
    });
});

describe("glyph (omarchy-glyph)", () => {
    test("a few printable code points", () => {
        expect(safeGlyph("\u{f0026}")).toBe("\u{f0026}");
        expect(safeGlyph("a\nb")).toBe("");
        expect(safeGlyph("x".repeat(17))).toBe("");
        expect(safeGlyph(3)).toBe("");
    });
});

describe("lock PAM stacks", () => {
    test("arch: the login stack for both", () => {
        expect(lockPam(false, false)).toEqual({ password: "login", finger: "login" });
        expect(lockPam(false, true)).toEqual({ password: "login", finger: "login" });
    });
    test("omarchy: its own password and fingerprint files", () => {
        expect(lockPam(true, true)).toEqual({ password: "omarchy-lock-password", finger: "omarchy-lock-fingerprint" });
        expect(lockPam(true, false)).toEqual({ password: "omarchy-lock-password", finger: "omarchy-lock-password" });
    });
});

describe("wiring stays behind the platform", () => {
    test("notifications run hint commands only on Omarchy, through Apps.run", () => {
        const n = src("services/Notifs.qml");
        expect(n).toContain("const argv = Platform.omarchy && n ? Omarchy.clickArgv(n.hints) : null;");
        expect(n).toContain("const argv = Platform.omarchy && n ? Omarchy.actionArgv(n.hints, id) : null;");
        expect((n.match(/if \(argv\) \{ Apps\.run\(argv\); return/g) || []).length).toBe(2);
        expect(src("services/NotifAdapters.qml")).toContain("if (Platform.omarchy) Omarchy.adaptNotif(h, out);");
    });
    test("idle holds for Omarchy's stay-awake only on Omarchy", () => {
        expect(src("services/Idle.qml")).toContain("|| (Platform.omarchy && Omarchy.stayAwake)");
        expect(src("services/Omarchy.qml")).toContain('path: root.active ? root.indicators + "/stay-awake" : ""');
    });
    test("a lock PAM file that appears or goes while the shell runs is picked up", () => {
        const o = src("services/Omarchy.qml");
        expect(o).toContain("readonly property var lockPam: Contract.lockPam(pamPassword.loaded, pamFinger.loaded)");
        expect(o).toContain('path: root.active ? "/etc/pam.d" : ""');
        expect(o).not.toMatch(/\blockPam = /);
        expect(src("modules/lock/Lock.qml")).toContain("onPamFingerChanged: if (locked && !leaving && !talking) { enrolled.running = false; enrolled.running = true; }");
    });
    test("the lock answers lock status as JSON", () => {
        expect(src("modules/lock/Lock.qml")).toContain("function status(): string { return JSON.stringify({ secure: root.secure, requested: root.locked }); }");
    });
    test("apps the shell opens don't inherit the shell's allocator tuning", () => {
        const a = src("services/Apps.qml");
        expect((a.match(/environment: \(\{ MALLOC_CONF: null \}\)|environment: scrub/g) || []).length).toBeGreaterThan(0);
    });
});
