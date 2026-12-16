import { describe, expect, test } from "bun:test";
import { readFileSync } from "node:fs";
import { ALT, CTRL, SHIFT, applyReadline, wordStart } from "../../shell/services/readline.mjs";

const KEY = { A: 0x41, E: 0x45, K: 0x4b, U: 0x55, W: 0x57, X: 0x58 };
const KEYPAD = 0x20000000;

describe("readline editing in a one-line field", () => {
  test("Ctrl+A and Ctrl+E move to the start and the end", () => {
    expect(applyReadline(KEY.A, CTRL, "hello world", 5)).toEqual({ handled: true, text: "hello world", cursor: 0 });
    expect(applyReadline(KEY.E, CTRL, "hello world", 5)).toEqual({ handled: true, text: "hello world", cursor: 11 });
  });

  test("Ctrl+K kills to the end, Ctrl+U to the start", () => {
    expect(applyReadline(KEY.K, CTRL, "hello world", 5)).toEqual({ handled: true, text: "hello", cursor: 5 });
    expect(applyReadline(KEY.U, CTRL, "hello world", 5)).toEqual({ handled: true, text: " world", cursor: 0 });
  });

  test("Ctrl+W removes the word before the cursor and the spaces after it", () => {
    expect(applyReadline(KEY.W, CTRL, "git commit -m", 13)).toEqual({ handled: true, text: "git commit ", cursor: 11 });
    expect(applyReadline(KEY.W, CTRL, "git commit   ", 13)).toEqual({ handled: true, text: "git ", cursor: 4 });
    expect(applyReadline(KEY.W, CTRL, "one two", 5)).toEqual({ handled: true, text: "one wo", cursor: 4 });
    expect(wordStart("  spaced", 8)).toBe(2);
  });

  test("a key with nothing to do passes, so the surface's own binding runs", () => {
    expect(applyReadline(KEY.A, CTRL, "", 0).handled).toBe(false);
    expect(applyReadline(KEY.A, CTRL, "abc", 0).handled).toBe(false);
    expect(applyReadline(KEY.E, CTRL, "abc", 3).handled).toBe(false);
    expect(applyReadline(KEY.K, CTRL, "abc", 3).handled).toBe(false);
    expect(applyReadline(KEY.U, CTRL, "abc", 0).handled).toBe(false);
    expect(applyReadline(KEY.W, CTRL, "abc", 0).handled).toBe(false);
  });

  test("a selection is what Ctrl+K, Ctrl+U and Ctrl+W delete", () => {
    expect(applyReadline(KEY.K, CTRL, "abcdef", 4, 1, 4)).toEqual({ handled: true, text: "aef", cursor: 1 });
    expect(applyReadline(KEY.U, CTRL, "abcdef", 6, 0, 6)).toEqual({ handled: true, text: "", cursor: 0 });
    expect(applyReadline(KEY.W, CTRL, "abcdef", 2, 4, 2)).toEqual({ handled: true, text: "abef", cursor: 2 });
    expect(applyReadline(KEY.A, CTRL, "abc", 0, 0, 3)).toEqual({ handled: true, text: "abc", cursor: 0 });
  });

  test("only a bare Ctrl chord counts; Keypad is ignored", () => {
    expect(applyReadline(KEY.K, CTRL | SHIFT, "abc", 1).handled).toBe(false);
    expect(applyReadline(KEY.K, CTRL | ALT, "abc", 1).handled).toBe(false);
    expect(applyReadline(KEY.K, 0, "abc", 1).handled).toBe(false);
    expect(applyReadline(KEY.X, CTRL, "abc", 1).handled).toBe(false);
    expect(applyReadline(KEY.K, CTRL | KEYPAD, "abc", 1).handled).toBe(true);
    expect(applyReadline("k", CTRL, "abc", 1)).toEqual({ handled: true, text: "a", cursor: 1 });
  });

  test("an out-of-range cursor is clamped", () => {
    expect(applyReadline(KEY.U, CTRL, "abc", 99)).toEqual({ handled: true, text: "", cursor: 0 });
    expect(applyReadline(KEY.K, CTRL, "abc", -4)).toEqual({ handled: true, text: "", cursor: 0 });
  });

  test("the modifier bits match Qt's", () => {
    expect([SHIFT, CTRL, ALT]).toEqual([0x02000000, 0x04000000, 0x08000000]);
  });
});

describe("where readline is wired", () => {
  const read = p => readFileSync(new URL("../../" + p, import.meta.url), "utf8");

  test("the launcher, clipboard and lock fields take it, the type check covers it", () => {
    for (const f of ["shell/modules/island/LauncherPanel.qml", "shell/modules/island/SettingsPanel.qml", "shell/modules/clipboard/ClipboardKeys.qml", "shell/modules/lock/PasswordPill.qml"])
      expect(read(f)).toContain("Readline.applyReadline(");
    expect(read("tsconfig.check.json")).toContain('"shell/services/readline.mjs"');
  });

  test("the clipboard search edits only while it has focus in browse, so Ctrl+A on an empty search still marks all", () => {
    const src = read("shell/modules/clipboard/ClipboardKeys.qml");
    expect(read("shell/modules/clipboard/ClipboardPanel.qml")).toContain("function key(event) { shelfKeys.key(event); }");
    const at = src.indexOf("Readline.applyReadline(");
    const guard = src.slice(src.lastIndexOf('if (panel.mode === "browse"', at), at);
    expect(guard).toContain('panel.mode === "browse"');
    expect(guard).toContain("field.activeFocus");
    expect(guard).toContain('field.text !== ""');
    expect(guard).toContain("Qt.Key_Left");
    expect(guard).toContain("Qt.Key_Right");
    expect(src).toContain("ctrl && k === Qt.Key_A && field && field.text === \"\") panel.markAll()");
  });
});
