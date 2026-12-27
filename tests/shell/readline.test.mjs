import { describe, expect, test } from "bun:test";
import { readFileSync } from "node:fs";
import { ALT, CTRL, KEY_BACKSPACE, KEY_DELETE, META, SHIFT, applyReadline, handleKey, lineEnd, lineStart, spaceWordStart, wordEnd, wordStart } from "../../shell/services/readline.mjs";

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

describe("word deletes the desktop way", () => {
  const BS = KEY_BACKSPACE, DEL = KEY_DELETE;

  test("Ctrl+Backspace takes the word before the cursor and keeps the space before it", () => {
    expect(applyReadline(BS, CTRL, "hello world", 11)).toEqual({ handled: true, text: "hello ", cursor: 6 });
    expect(applyReadline(BS, CTRL, "git commit   ", 13)).toEqual({ handled: true, text: "git ", cursor: 4 });
    expect(applyReadline(BS, CTRL, "one", 3)).toEqual({ handled: true, text: "", cursor: 0 });
  });

  test("punctuation is its own word, so a path goes one piece at a time", () => {
    let r = applyReadline(BS, CTRL, "foo/bar-baz", 11);
    expect(r).toEqual({ handled: true, text: "foo/bar-", cursor: 8 });
    r = applyReadline(BS, CTRL, r.text, r.cursor);
    expect(r).toEqual({ handled: true, text: "foo/bar", cursor: 7 });
    r = applyReadline(BS, CTRL, r.text, r.cursor);
    expect(r).toEqual({ handled: true, text: "foo/", cursor: 4 });
    r = applyReadline(BS, CTRL, r.text, r.cursor);
    expect(r).toEqual({ handled: true, text: "foo", cursor: 3 });
    expect(applyReadline(BS, CTRL, "see https://x.io", 16).text).toBe("see https://x.");
    expect(applyReadline(BS, CTRL, "a ...", 5).text).toBe("a ");
  });

  test("mid-word, only the part before the cursor goes", () => {
    expect(applyReadline(BS, CTRL, "one two", 5)).toEqual({ handled: true, text: "one wo", cursor: 4 });
    expect(applyReadline(DEL, CTRL, "one two", 5)).toEqual({ handled: true, text: "one t", cursor: 5 });
  });

  test("Alt+Backspace is the same delete, Alt+Delete the same forward", () => {
    expect(applyReadline(BS, ALT, "hello world", 11)).toEqual({ handled: true, text: "hello ", cursor: 6 });
    expect(applyReadline(DEL, ALT, "hello world", 0)).toEqual({ handled: true, text: " world", cursor: 0 });
  });

  test("Ctrl+Delete takes the spaces and the word after the cursor", () => {
    expect(applyReadline(DEL, CTRL, "hello world", 5)).toEqual({ handled: true, text: "hello", cursor: 5 });
    expect(applyReadline(DEL, CTRL, "foo/bar", 0)).toEqual({ handled: true, text: "/bar", cursor: 0 });
    expect(applyReadline(DEL, CTRL, "foo/bar", 3)).toEqual({ handled: true, text: "foobar", cursor: 3 });
  });

  test("a selection is what a word delete removes", () => {
    expect(applyReadline(BS, CTRL, "abc def ghi", 7, 4, 7)).toEqual({ handled: true, text: "abc  ghi", cursor: 4 });
    expect(applyReadline(DEL, CTRL, "abc def ghi", 4, 7, 4)).toEqual({ handled: true, text: "abc  ghi", cursor: 4 });
    expect(applyReadline(BS, ALT, "abcdef", 6, 0, 6)).toEqual({ handled: true, text: "", cursor: 0 });
  });

  test("nothing to delete passes: an empty field, the start for Backspace, the end for Delete", () => {
    expect(applyReadline(BS, CTRL, "", 0).handled).toBe(false);
    expect(applyReadline(DEL, CTRL, "", 0).handled).toBe(false);
    expect(applyReadline(BS, CTRL, "abc", 0).handled).toBe(false);
    expect(applyReadline(DEL, CTRL, "abc", 3).handled).toBe(false);
  });

  test("Ctrl+Shift+Backspace and other chords pass, so a surface's own binding runs", () => {
    expect(applyReadline(BS, CTRL | SHIFT, "abc", 3).handled).toBe(false);
    expect(applyReadline(BS, CTRL | ALT, "abc", 3).handled).toBe(false);
    expect(applyReadline(BS, META, "abc", 3).handled).toBe(false);
    expect(applyReadline(BS, 0, "abc", 3).handled).toBe(false);
    expect(applyReadline(DEL, SHIFT, "abc", 0).handled).toBe(false);
    expect(applyReadline(0x57, ALT, "abc def", 7).handled).toBe(false);
  });

  test("protected deletion stops at the caret or the selection, never a word break", () => {
    const secret = { secret: true };
    for (const [key, mods] of [[BS, CTRL], [BS, ALT], [0x57, CTRL], [0x55, CTRL]])
      expect(applyReadline(key, mods, "one two tail", 7, undefined, undefined, secret)).toEqual({ handled: true, text: " tail", cursor: 0 });
    for (const key of [DEL, 0x4b])
      expect(applyReadline(key, CTRL, "one two tail", 3, undefined, undefined, secret)).toEqual({ handled: true, text: "one", cursor: 3 });
    expect(applyReadline(BS, CTRL, "abc", 0, undefined, undefined, secret).handled).toBe(false);
    expect(applyReadline(BS, CTRL, "abc", 1, 1, 2, secret).text).toBe("ac");
  });

  test("selectAll leaves Ctrl+A to the field's own select all", () => {
    expect(applyReadline(0x41, CTRL, "abc", 2, undefined, undefined, { selectAll: true }).handled).toBe(false);
    expect(applyReadline(0x41, CTRL, "abc", 2).handled).toBe(true);
  });

  test("multiline: line kills stay on the line, and a word delete at a line start joins the lines", () => {
    const ml = { multiline: true };
    const t = "one two\nthree four";
    expect(applyReadline(0x55, CTRL, t, 13, undefined, undefined, ml)).toEqual({ handled: true, text: "one two\n four", cursor: 8 });
    expect(applyReadline(0x4b, CTRL, t, 3, undefined, undefined, ml)).toEqual({ handled: true, text: "one\nthree four", cursor: 3 });
    expect(applyReadline(0x4b, CTRL, t, 7, undefined, undefined, ml)).toEqual({ handled: true, text: "one twothree four", cursor: 7 });
    expect(applyReadline(0x41, CTRL, t, 13, undefined, undefined, ml)).toEqual({ handled: true, text: t, cursor: 8 });
    expect(applyReadline(0x45, CTRL, t, 9, undefined, undefined, ml)).toEqual({ handled: true, text: t, cursor: 18 });
    expect(applyReadline(BS, CTRL, t, 8, undefined, undefined, ml)).toEqual({ handled: true, text: "one twothree four", cursor: 7 });
    expect(applyReadline(BS, CTRL, "a\n   b", 5, undefined, undefined, ml)).toEqual({ handled: true, text: "a\nb", cursor: 2 });
    expect(applyReadline(DEL, CTRL, t, 7, undefined, undefined, ml)).toEqual({ handled: true, text: "one twothree four", cursor: 7 });
    expect(applyReadline(0x57, CTRL, t, 8, undefined, undefined, ml)).toEqual({ handled: true, text: "one twothree four", cursor: 7 });
  });

  test("the boundary helpers", () => {
    expect(wordStart("foo_bar9 x", 8)).toBe(0);
    expect(wordStart("héllo wörld", 11)).toBe(6);
    expect(wordEnd("  foo.bar", 0)).toBe(5);
    expect(wordEnd("abc", 3)).toBe(3);
    expect(spaceWordStart("git commit -m", 13)).toBe(11);
    expect(lineStart("ab\ncd", 4)).toBe(3);
    expect(lineEnd("ab\ncd", 1)).toBe(2);
    expect(lineEnd("ab\ncd", 4)).toBe(5);
  });
});

describe("handleKey applies an edit to a field in place", () => {
  const field = (text, cursor, extra = {}) => ({
    text, cursorPosition: cursor, selectionStart: cursor, selectionEnd: cursor, readOnly: false, inputMethodComposing: false,
    echoMode: 0, removed: [], deselected: 0,
    get length() { return this.text.length; },
    getText(a, b) { return this.text.slice(a, b); },
    remove(a, b) { this.removed.push([a, b]); this.text = this.text.slice(0, a) + this.text.slice(b); this.cursorPosition = a; },
    deselect() { this.deselected++; },
    ...extra,
  });
  const ev = (key, modifiers) => ({ key, modifiers, accepted: false });

  test("Ctrl+Backspace removes the word through remove(), so the field's undo keeps it", () => {
    const f = field("foo/bar-baz", 11), e = ev(KEY_BACKSPACE, CTRL);
    expect(handleKey(f, e)).toBe(true);
    expect(e.accepted).toBe(true);
    expect(f.text).toBe("foo/bar-");
    expect(f.removed).toEqual([[8, 11]]);
    expect(f.cursorPosition).toBe(8);
  });

  test("Ctrl+A is left to the field unless the surface asks for readline's start of line", () => {
    const f = field("abc", 2);
    const e = ev(0x41, CTRL);
    expect(handleKey(f, e)).toBe(false);
    expect(e.accepted).toBe(false);
    expect(handleKey(f, e, { home: true })).toBe(true);
    expect(f.cursorPosition).toBe(0);
    expect(f.deselected).toBe(1);
  });

  test("Ctrl+Backspace at the end of a password clears it", () => {
    const f = field("hunter2 x", 9, { echoMode: 1 });
    expect(handleKey(f, ev(KEY_BACKSPACE, CTRL))).toBe(true);
    expect(f.text).toBe("");
  });

  test("secret protections leave AltGr chords and composition alone", () => {
    const f = field("a", 1, { echoMode: 1 });
    for (const key of [0x43, 0x58, 0x59, 0x5a]) {
      expect(handleKey(f, ev(key, CTRL | ALT))).toBe(false);
      expect(handleKey(f, ev(key, CTRL))).toBe(true);
    }
    f.inputMethodComposing = true;
    expect(handleKey(f, ev(KEY_BACKSPACE, CTRL))).toBe(false);
    expect(f.text).toBe("a");
  });

  test("a TextEdit (it has lineCount) gets the multiline rules", () => {
    const f = field("one\ntwo", 4, { lineCount: 2 });
    expect(handleKey(f, ev(KEY_BACKSPACE, CTRL))).toBe(true);
    expect(f.text).toBe("onetwo");
  });

  test("read-only, composing, already taken or missing: hands off", () => {
    expect(handleKey(field("abc", 3, { readOnly: true }), ev(KEY_BACKSPACE, CTRL))).toBe(false);
    expect(handleKey(field("abc", 3, { inputMethodComposing: true }), ev(KEY_BACKSPACE, CTRL))).toBe(false);
    expect(handleKey(field("abc", 3), { key: KEY_BACKSPACE, modifiers: CTRL, accepted: true })).toBe(false);
    expect(handleKey(null, ev(KEY_BACKSPACE, CTRL))).toBe(false);
    expect(handleKey(field("abc", 3), null)).toBe(false);
  });

  test("a plain key passes untouched", () => {
    const f = field("abc", 3), e = ev(KEY_BACKSPACE, 0);
    expect(handleKey(f, e)).toBe(false);
    expect(f.text).toBe("abc");
    expect(e.accepted).toBe(false);
  });
});

describe("where readline is wired", () => {
  const read = p => readFileSync(new URL("../../" + p, import.meta.url), "utf8");
  const FIELDS = [
    "shell/components/ui/Field.qml", "shell/components/ui/SearchField.qml",
    "shell/modules/island/LauncherPanel.qml", "shell/modules/island/ThemePanel.qml", "shell/modules/island/PackagesView.qml",
    "shell/modules/island/CommandsPanel.qml", "shell/modules/island/MediaPanel.qml", "shell/modules/island/KeysPanel.qml",
    "shell/modules/island/KuraPanel.qml", "shell/modules/island/ShortcutsPage.qml",
    "shell/modules/clipboard/ClipboardPanel.qml", "shell/modules/clipboard/QuickLook.qml", "shell/modules/clipboard/ClipboardKeys.qml",
    "shell/modules/notes/NoteField.qml", "shell/modules/notes/NoteBlock.qml",
    "shell/modules/island/launcher/LauncherAssign.qml", "shell/modules/assistant/ai/ChatMessage.qml", "shell/modules/island/ReadPanel.qml", "shell/modules/notifications/CenterRow.qml", "shell/modules/notifications/NotifCard.qml",
    "shell/modules/notifications/CenterContent.qml", "shell/modules/lock/PasswordPill.qml",
    "shell/modules/assistant/ai/PromptInput.qml", "shell/modules/assistant/ai/ChatSidebar.qml", "shell/modules/assistant/AssistantOverlay.qml",
  ];

  test("every editable field in the shell takes it, the type check covers it", () => {
    for (const f of FIELDS) expect(read(f), f).toContain("Readline.handleKey(");
    expect(read("tsconfig.check.json")).toContain('"shell/services/readline.mjs"');
  });

  test("the launcher, lock and desktop leave Ctrl+A to Qt", () => {
    expect(read("shell/modules/island/LauncherPanel.qml")).toContain("Readline.handleKey(field, event)");
    expect(read("shell/modules/lock/PasswordPill.qml")).toContain("Readline.handleKey(field, event)");
    expect(read("shell/components/ui/SearchField.qml")).toContain("Readline.handleKey(input, event)");
    expect(read("shell/components/ui/Field.qml")).toContain("Readline.handleKey(input, e)");
  });

  test("the clipboard's save-as name field edits through the panel's name keys, which it forwards to", () => {
    expect(read("shell/modules/clipboard/ClipboardShelf.qml")).toContain("Keys.forwardTo: [panel.nameKeys]");
    expect(read("shell/modules/clipboard/ClipboardPanel.qml")).toContain("else Readline.handleKey(root.nameField, event);");
  });

  test("password selection cannot export a value or enable normal echo", () => {
    const line = read("shell/components/LineInput.qml");
    expect(line).toContain("selectByMouse: true");
    expect(line).toContain("Accessible.passwordEdit: protectedText");
    expect(line).toContain("Qt.ImhHiddenText | Qt.ImhSensitiveData");
    expect(read("shell/components/ui/Field.qml")).toContain("echoMode: field.secret ? TextInput.NoEcho : TextInput.Normal");
    expect(read("shell/modules/notifications/WifiList.qml")).toContain("secret: true");
  });

  test("the notification search edits words before the list sees Delete", () => {
    const src = read("shell/modules/notifications/CenterContent.qml");
    expect(src.indexOf("Readline.handleKey(search, event)")).toBeGreaterThan(0);
    expect(src.indexOf("Readline.handleKey(search, event)")).toBeLessThan(src.indexOf("content.currentView().key(event"));
  });

  test("the clipboard search edits only while it has focus in browse, so Ctrl+A on an empty search still marks all", () => {
    const src = read("shell/modules/clipboard/ClipboardKeys.qml");
    expect(read("shell/modules/clipboard/ClipboardPanel.qml")).toContain("function key(event) { shelfKeys.key(event); }");
    const at = src.indexOf("Readline.handleKey(");
    const guard = src.slice(src.lastIndexOf('if (panel.mode === "browse"', at), at);
    expect(guard).toContain('panel.mode === "browse"');
    expect(guard).toContain("field.activeFocus");
    expect(guard).toContain('field.text !== ""');
    expect(guard).toContain("Qt.Key_Left");
    expect(guard).toContain("Qt.Key_Right");
    expect(src).toContain("ctrl && k === Qt.Key_A && field && field.text === \"\") panel.markAll()");
    expect(src).toContain('if (ctrl && shift && k === Qt.Key_Backspace) return "wipe"');
  });
});

test("the password prompt edits exactly like every other field", () => {
  const read = p => readFileSync(new URL("../../" + p, import.meta.url), "utf8");
  expect(read("shell-auth/components/readline.mjs")).toBe(read("shell/services/readline.mjs"));
});
