import { describe, expect, test } from "bun:test";
import * as A from "../../shell/services/approvals.mjs";
import { CALM, HOLD, HOLD_TOO } from "../helpers/commandRisks.mjs";

describe("what an ask is", () => {
  test("a hook's command becomes a run chip, the tool word dropped", () => {
    const a = A.parse({ what: "Run: bun test tests/shell", tool: "Bash" });
    expect(a.kind).toBe("run");
    expect(a.target).toBe("bun test tests/shell");
    expect(a.verb).toBe("Run");
    expect(a.icon).toBe("terminal-window");
    expect(a.risky).toBe(false);
  });
  test("a hook's edit names the file", () => {
    const a = A.parse({ what: "Edit: ~/Projects/rice/shell/services/Notifs.qml", tool: "Edit" });
    expect(a.kind).toBe("edit");
    expect(a.target).toBe("~/Projects/rice/shell/services/Notifs.qml");
    expect(a.risky).toBe(false);
  });
  test("a T3 request reads its kind", () => {
    expect(A.parse({ prompt: "bun run migrate", kind: "command" }).kind).toBe("run");
    expect(A.parse({ prompt: "shell/x.qml", kind: "file-change" }).kind).toBe("edit");
    expect(A.parse({ prompt: "https://example.com", kind: "network" }).kind).toBe("net");
  });
  test("a typed prompt reads as the same chip, without the Allow and the question mark", () => {
    const a = A.parse({ what: "Allow Bash: bun test in ~/Projects/rice?" });
    expect(a.kind).toBe("run");
    expect(a.target).toBe("bun test in ~/Projects/rice");
    expect(A.parse({ what: "Allow Edit: ~/x.qml?" }).kind).toBe("edit");
  });
  test("a question that names no tool keeps its words", () => {
    const a = A.parse({ what: "Allow it to use the network?" });
    expect(a.kind).toBe("ask");
    expect(a.target).toBe("Allow it to use the network?");
  });
  test("nothing at all is still an ask, with nothing to show", () => {
    const a = A.parse({});
    expect(a.kind).toBe("ask");
    expect(a.target).toBe("");
    expect(a.risky).toBe(false);
  });
  test("spaces fold, but a command's line break stays in sight: it starts another command", () => {
    expect(A.parse({ what: "Run:   ls   -la\n" }).target).toBe("ls -la");
    const a = A.parse({ prompt: "ls\n  rm -rf ~", kind: "command" });
    expect([a.target, a.risky]).toEqual(["ls ⏎ rm -rf ~", true]);
    expect(A.parse({ what: "Which one?\nA or B" }).target).toBe("Which one? A or B");
  });
  test("a character you can't see is shown, and holds", () => {
    const a = A.parse({ prompt: "echo \u202ehsup tig\u202c", kind: "command" });
    expect([a.target, a.risky]).toEqual(["echo \ufffdhsup tig\ufffd", true]);
    expect(A.parse({ prompt: "echo हिन्दी 日本 👍", kind: "command" }).risky).toBe(false);
  });
});

describe("what can't be taken back", () => {
  const run = (/** @type {string} */ c) => A.risky(c, "run");
  test("destructive commands hold to allow", () => {
    for (const c of HOLD)
      expect([c, run(c)]).toEqual([c, true]);
  });
  test("the same commands by another road hold too", () => {
    for (const c of HOLD_TOO)
      expect([c, run(c)]).toEqual([c, true]);
  });
  test("everyday commands are one click", () => {
    for (const c of CALM)
      expect([c, run(c)]).toEqual([c, false]);
  });
  test("edits to keys, shell startup and system folders hold", () => {
    expect(A.risky("~/.ssh/config", "edit")).toBe(true);
    expect(A.risky("/etc/hosts", "edit")).toBe(true);
    expect(A.risky("~/.zshrc", "edit")).toBe(true);
    for (const f of ["~/.zshenv", "~/.claude/settings.json", "~/x/.git/hooks/pre-commit", "~/.config/systemd/user/a.service", "~/a/../.ssh/config", "~/.local/bin/ls"])
      expect([f, A.risky(f, "edit")]).toEqual([f, true]);
    for (const f of ["~/Projects/rice/README.md", "~/x/.claude/skills/a.md", "src/profile/x.ts", "~/x/var/log.ts"])
      expect([f, A.risky(f, "edit")]).toEqual([f, false]);
  });
  test("a question is never risky", () => {
    expect(A.risky("rm -rf /", "ask")).toBe(false);
  });
});

describe("one state model", () => {
  const now = 1_000_000;
  test("asking until answered, expired once its time is up", () => {
    expect(A.stateOf({ answer: null, until: now + 5000, now })).toBe("asking");
    expect(A.stateOf({ answer: null, until: now, now })).toBe("expired");
    expect(A.stateOf({ answer: null, until: 0, now })).toBe("asking");
  });
  test("both answer paths read the same", () => {
    expect(A.stateOf({ answer: { busy: true } })).toBe("busy");
    expect(A.stateOf({ answer: { done: "allow" } })).toBe("approved");
    expect(A.stateOf({ answer: { done: "accept" } })).toBe("approved");
    expect(A.stateOf({ answer: { done: "deny" } })).toBe("denied");
    expect(A.stateOf({ answer: { done: "decline" } })).toBe("denied");
    expect(A.stateOf({ answer: { done: "", why: "gone" } })).toBe("failed");
  });
  test("an answer outranks the clock", () => {
    expect(A.stateOf({ answer: { done: "allow" }, until: now - 1, now })).toBe("approved");
  });
  test("each state has one tone, one word and one mark", () => {
    expect(["asking", "busy", "failed"].map(s => A.toneOf(/** @type {any} */ (s)))).toEqual(["needs", "needs", "needs"]);
    expect(A.toneOf("approved")).toBe("done");
    expect(A.toneOf("denied")).toBe("denied");
    expect(A.toneOf("expired")).toBe("dim");
    expect(A.outcome("approved")).toBe("Allowed");
    expect(A.outcome("denied")).toBe("Denied");
    expect(A.outcome("expired")).toBe("Expired");
    expect(A.outcome("asking")).toBe("");
    expect(A.outcomeIcon("approved")).toBe("check");
    expect(A.outcomeIcon("asking")).toBe("");
  });
  test("a failure never names a helper, an exit status or a scope", () => {
    for (const r of ["gone", "changed", "closed", "hook", "scope", "offline", "failed", "exit 3", ""]) {
      const w = A.failure(r);
      expect(w).not.toMatch(/kittymux|\bexit\b|operate|orchestration|token|hook|stderr|\(\d/i);
      expect(w.length).toBeLessThan(32);
    }
  });
  test("time left", () => {
    expect(A.msLeft(now + 4000, now)).toBe(4000);
    expect(A.msLeft(now - 4000, now)).toBe(0);
    expect(A.msLeft(0, now)).toBe(-1);
  });
});

describe("keys", () => {
  test("Ctrl+Enter allows what is safe and holds what is not", () => {
    expect(A.keyIntent({ key: "Enter", ctrl: true }, false)).toBe("allow");
    expect(A.keyIntent({ key: "Enter", ctrl: true }, true)).toBe("hold");
    expect(A.keyIntent({ key: "Enter", ctrl: true, kind: "release" }, true)).toBe("release");
    expect(A.keyIntent({ key: "Enter", ctrl: true, kind: "release" }, false)).toBe("");
  });
  test("plain Enter never answers, a held key never repeats an answer", () => {
    expect(A.keyIntent({ key: "Enter" }, false)).toBe("");
    expect(A.keyIntent({ key: "Enter", ctrl: true, repeat: true }, false)).toBe("");
  });
  test("Ctrl+Backspace denies", () => {
    expect(A.keyIntent({ key: "Backspace", ctrl: true }, true)).toBe("deny");
    expect(A.keyIntent({ key: "Backspace" }, false)).toBe("");
  });
});

describe("notification actions", () => {
  test("the yes of an action carries the primary fill, no stays plain", () => {
    expect(A.actionTone("Allow", 1, false)).toBe("go");
    expect(A.actionTone("Approve", 0, false)).toBe("go");
    expect(A.actionTone("Deny", 0, false)).toBe("plain");
    expect(A.actionTone("Mark read", 0, false)).toBe("plain");
  });
  test("a critical message's first action is the way out, in red", () => {
    expect(A.actionTone("Dismiss", 0, true)).toBe("stop");
    expect(A.actionTone("Allow", 1, true)).toBe("go");
  });
  test("answering a call is never drawn as something dangerous, and one action carries the fill", () => {
    expect(A.actionTone("Answer", 0, true)).toBe("go");
    expect(A.yesAt([{ text: "Answer" }, { text: "Answer with a message" }, { text: "Decline" }])).toBe(0);
    expect(A.yesAt([{ text: "Deny" }, { text: "Allow" }])).toBe(1);
    expect(A.yesAt([{ text: "Mark read" }])).toBe(-1);
  });
});

describe("promptPin", () => {
  test("returns fp:cols only for matching unread bound permission events", () => {
    const ev = { status: "unread", kind: "permission", pid: 7, w: 2, prompt_fp: "0123456789abcdef", prompt_cols: 100 };
    expect(A.promptPin({ key: "w7.2" }, [ev])).toBe("0123456789abcdef:100");
    expect(A.promptPin({ key: "w7.3" }, [ev])).toBe("");
    expect(A.promptPin({ key: "w7.2" }, [{ ...ev, prompt_changed: true }])).toBe("");
    expect(A.promptPin({ key: "w7.2" }, [{ ...ev, prompt_jump: "long" }])).toBe("");
    expect(A.promptPin({ key: "w7.2" }, [{ ...ev, source: "tool" }])).toBe("");
    expect(A.promptPin({ key: "w7.2" }, [{ ...ev, status: "read" }])).toBe("");
    expect(A.promptPin({ key: "w7.2" }, [{ ...ev, prompt_fp: "short" }])).toBe("");
    expect(A.promptPin({ key: "w7.2" }, [{ ...ev, prompt_cols: 0 }])).toBe("");
  });
});
