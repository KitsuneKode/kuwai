import { describe, expect, test } from "bun:test";
import { readFileSync } from "node:fs";
import { hintLine, keyboardCue, pillLine } from "../../shell/modules/lock/lockCues.mjs";

const read = (p) => readFileSync(new URL("../../" + p, import.meta.url), "utf8");
const kb = (o) => Object.assign({ name: "kb", layout: "us", active_keymap: "English (US)", capsLock: false, main: false }, o);

describe("the keyboard under the password pill", () => {
    test("one layout says nothing; several name the one typing", () => {
        expect(keyboardCue({ keyboards: [kb({ main: true })] })).toEqual({ caps: false, layout: "" });
        expect(keyboardCue({ keyboards: [kb({ name: "video-bus" }), kb({ layout: "us,de", active_keymap: "German", main: true })] })).toEqual({ caps: false, layout: "German" });
    });

    test("the main keyboard decides; without one, the first with several layouts", () => {
        expect(keyboardCue({ keyboards: [kb({ layout: "us,ru", active_keymap: "Russian" }), kb({ main: true })] }).layout).toBe("");
        expect(keyboardCue({ keyboards: [kb({ main: undefined }), kb({ layout: "us,ru", active_keymap: "Russian", main: undefined })] }).layout).toBe("Russian");
        expect(keyboardCue({ keyboards: [kb({ layout: "us,", main: true })] }).layout).toBe("");
    });

    test("Caps Lock on any keyboard counts, as before", () => {
        expect(keyboardCue({ keyboards: [kb({ main: true }), kb({ capsLock: true })] }).caps).toBe(true);
    });

    test("odd answers say nothing and a long keymap name is cut", () => {
        for (const d of [null, undefined, {}, { keyboards: "x" }, { keyboards: [null, 3, "kb"] }]) expect(keyboardCue(d)).toEqual({ caps: false, layout: "" });
        const long = keyboardCue({ keyboards: [kb({ layout: "us,de", active_keymap: "x".repeat(80), main: true })] }).layout;
        expect(long.length).toBe(40);
        expect(long.endsWith("…")).toBe(true);
    });
});

describe("the line under the pill", () => {
    test("checking and errors come first, as before", () => {
        expect(pillLine({ checking: true, note: "", caps: true })).toBe("Checking…");
        expect(pillLine({ checking: true, note: "Touch the sensor again" })).toBe("Touch the sensor again");
        expect(pillLine({ error: "Incorrect password", caps: true, layout: "German" })).toBe("Incorrect password");
    });

    test("Caps Lock, then a missed touch, then the layout, then the sensor", () => {
        expect(pillLine({ caps: true })).toBe("Caps Lock on");
        expect(pillLine({ caps: true, layout: "German", fingerSaid: "Fingerprint not recognised · try again" })).toBe("Caps Lock on · German");
        expect(pillLine({ fingerSaid: "Fingerprint not recognised · try again", layout: "German" })).toBe("Fingerprint not recognised · try again");
        expect(pillLine({ layout: "German" })).toBe("German");
        expect(pillLine({ layout: "German", finger: true })).toBe("German · or touch the sensor");
        expect(pillLine({ finger: true })).toBe("Or touch the sensor");
        expect(pillLine({})).toBe(" ");
    });

    test("the hint over a closed pill tells a missed touch, then how to unlock", () => {
        expect(hintLine({ fingerSaid: "Fingerprint not recognised · try again", finger: true })).toBe("Fingerprint not recognised · try again");
        expect(hintLine({ finger: true })).toBe("Touch the sensor or press any key");
        expect(hintLine({})).toBe("Press any key to unlock");
    });
});

describe("wiring", () => {
    test("the pill reads layout and Caps Lock from one hyprctl answer and re-asks when it opens", () => {
        const pill = read("shell/modules/lock/PasswordPill.qml");
        expect(pill).toContain('command: ["hyprctl", "devices", "-j"]');
        expect(pill).toContain("const cue = Cues.keyboardCue(JSON.parse(text));");
        expect(pill).toContain("onAskingChanged: if (asking && !preview) capsAsk.restart()");
        expect(pill).toContain("text: entry.line");
        expect(pill).toMatch(/Spoken \{ [^}]*key: "password"; lock: true; [^}]*text: entry\.line\.trim\(\)/);
    });

    test("the lock says a missed touch for a few seconds and only from a finger turn", () => {
        const lock = read("shell/modules/lock/Lock.qml");
        expect(lock).toContain("if (root.fingerTurn && PamTurn.fingerMiss(message)) { root.fingerSaid = root.note; fingerSaidFor.restart(); }");
        expect(lock).toContain('Timer { id: fingerSaidFor; interval: 4000; onTriggered: root.fingerSaid = "" }');
        expect(lock).toMatch(/function lock\(\) \{[\s\S]*?fingerSaid = "";/);
        expect(read("shell/modules/lock/LockView.qml")).toContain('words: Cues.hintLine({ finger: !!view.lock.fingerReady, fingerSaid: view.lock.fingerSaid || "" })');
    });

    test("every answer PAM gets goes through answer(), so a finger-only run is known", () => {
        const lock = read("shell/modules/lock/Lock.qml");
        expect(lock.match(/pam\.respond\(/g) || []).toHaveLength(1);
        expect(lock).toContain("function answer(word) {\n        gaveWord = true;\n        pam.respond(word);");
        expect(lock).toContain("gaveWord = false;\n        PamSession.begin(pamRun, finger);");
        expect(lock).not.toMatch(/^\s+respond\(/m);
        expect(lock).toContain('PamTurn.failure(result === PamResult.Error ? "error" : result === PamResult.MaxTries ? "maxtries" : "failed", root.fingerTurn && !root.gaveWord)');
        expect(lock).toContain("root.missed = failed.missed;");
        expect(lock).not.toContain('"Incorrect password"');
    });
});
