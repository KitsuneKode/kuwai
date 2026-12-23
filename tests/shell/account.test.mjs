import { describe, expect, test } from "bun:test";
import * as A from "../../shell/services/account.mjs";

describe("names", () => {
  test("the full name, else the user name", () => {
    expect(A.displayName({ realName: " Ada Lovelace ", user: "ada" })).toBe("Ada Lovelace");
    expect(A.displayName({ realName: "", user: "ada" })).toBe("ada");
    expect(A.displayName(null)).toBe("");
  });
  test("initials from the first and the last word", () => {
    expect(A.initials("Ada King Lovelace", "ada")).toBe("AL");
    expect(A.initials("", "kit")).toBe("K");
    expect(A.initials("Łukasz", "l")).toBe("Ł");
    expect(A.initials("", "")).toBe("?");
  });
  test("a name that would break the account file is refused", () => {
    expect(A.nameProblem("Ada Lovelace")).toBe("");
    expect(A.nameProblem("Ada, Countess")).not.toBe("");
    expect(A.nameProblem("Ada: Countess")).not.toBe("");
    expect(A.nameProblem("Ada\nLovelace")).not.toBe("");
    expect(A.nameProblem("x".repeat(129))).not.toBe("");
    expect(A.nameProblem("")).toBe("");
  });
});

describe("password strength", () => {
  const ctx = { user: "kitsunekode", name: "Kitsune Kode", current: "old secret words" };
  test("nothing typed says nothing", () => expect(A.strength("", ctx).score).toBe(-1));
  test("short, personal, common and predictable are refused", () => {
    for (const p of ["abc", "Kitsunekode99", "P@ssw0rd123", "password1", "abcdefghij", "1111111111", "qwertyuiop"])
      expect(A.strength(p, ctx).ok).toBe(false);
  });
  test("the current password is refused", () => expect(A.strength("old secret words", ctx).label).toBe("Same"));
  test("a long passphrase is strong", () => expect(A.strength("correct horse battery staple", ctx).score).toBe(4));
  test("eight lowercase letters are weak, not refused", () => {
    const s = A.strength("mfqtzbxw", ctx);
    expect(s.ok).toBe(true);
    expect(s.score).toBe(1);
    expect(s.hint).not.toBe("");
  });
  test("mixed classes climb", () => expect(A.strength("Vt7#qL9!mZ2$", ctx).score).toBeGreaterThanOrEqual(3));
});

describe("the form", () => {
  const base = { current: "old one here", next: "correct horse battery staple", confirm: "correct horse battery staple", user: "kit" };
  test("sends when everything is there and matches", () => expect(A.form(base).canSend).toBe(true));
  test("a mismatch says so and blocks", () => {
    const f = A.form({ ...base, confirm: "correct horse battery stapel" });
    expect(f.mismatch).toBe(true);
    expect(f.canSend).toBe(false);
  });
  test("no current password blocks", () => expect(A.form({ ...base, current: "" }).canSend).toBe(false));
  test("a refused new password blocks", () => expect(A.form({ ...base, next: "kit12345", confirm: "kit12345" }).canSend).toBe(false));
});

describe("what passwd said", () => {
  test("success with the keyring", () => {
    const o = A.outcome({ result: "ok", keyring: "changed" });
    expect(o.state).toBe("done");
    expect(o.keyring.tone).toBe("ok");
  });
  test("a keyring left behind is a warning", () => expect(A.outcome({ result: "ok", keyring: "kept" }).keyring.tone).toBe("warn"));
  test("no keyring says nothing", () => expect(A.outcome({ result: "ok", keyring: "none" }).keyring.text).toBe(""));
  test("a wrong current password", () => expect(A.outcome({ result: "wrong" }).state).toBe("wrong"));
  test("PAM's reasons, in plain words", () => {
    expect(A.pamReason("BAD PASSWORD: The password is shorter than 8 characters")).toMatch(/Too short/);
    expect(A.pamReason("BAD PASSWORD: The password fails the dictionary check - it is based on a dictionary word")).toMatch(/easy to guess/);
    expect(A.pamReason("Password has been already used. Choose another.")).toMatch(/used this password before/);
    expect(A.pamReason("You must wait longer to change your password")).toMatch(/too recently/);
    expect(A.pamReason("something else entirely")).toBe("This computer didn't accept that password");
  });
  test("a rejected password is a weak state with the reason", () => {
    const o = A.outcome({ result: "rejected", reason: "is too similar to the old one" });
    expect(o.state).toBe("weak");
    expect(o.title).toMatch(/current password/);
  });
  test("anything unknown is an error that changed nothing", () => expect(A.outcome({}).detail).toMatch(/Nothing was changed/));
});

describe("groups", () => {
  test("the risky ones first, root-equivalent before admin before watch", () => {
    const g = A.groupNotes(["audio", "docker", "input", "kit", "kvm", "libvirt", "tty", "wheel"], "kit");
    expect(g.risky.map(x => x.name)).toEqual(["docker", "libvirt", "wheel", "input", "tty"]);
    expect(g.other).toEqual(["audio", "kvm"]);
    expect(g.risky[0].note).toMatch(/no password/);
  });
  test("no groups", () => expect(A.groupNotes([], "kit")).toEqual({ risky: [], other: [] }));
});

describe("fingers", () => {
  test("named plainly", () => expect(A.fingerName("left-thumb")).toBe("Left thumb"));
  test("the next one to add", () => {
    expect(A.nextFinger([])).toBe("right-index-finger");
    expect(A.nextFinger(["right-index-finger"])).toBe("left-index-finger");
    expect(A.nextFinger(A.FINGERS)).toBe("");
  });
  test("retries say what to do", () => {
    expect(A.retryWord("enroll-finger-not-centered", "press")).toMatch(/middle/);
    expect(A.retryWord("enroll-retry-scan", "swipe")).toMatch(/swipe again/);
  });
  test("endings", () => {
    expect(A.enrollEnd("done").ok).toBe(true);
    expect(A.enrollEnd("cancelled").text).toBe("");
    expect(A.enrollEnd("weird").text).toMatch(/Try again/);
  });
});

describe("read-only lines", () => {
  test("auto-login", () => {
    expect(A.autologinLine({ on: true, where: "greetd" }).on).toBe(true);
    expect(A.autologinLine({ on: false, where: "locked" }).text).toContain("asks for your password");
    expect(A.autologinLine(null).text).toMatch(/always asks/);
  });
  test("disk use", () => {
    expect(A.diskUse({ total: 200, used: 150, free: 40 }).value).toBe(0.75);
    expect(A.diskUse({}).value).toBe(0);
  });
  test("home as ~", () => {
    expect(A.tilde("/home/kit/Pictures", "/home/kit")).toBe("~/Pictures");
    expect(A.tilde("/home/kitty", "/home/kit")).toBe("/home/kitty");
  });
});

describe("the crop", () => {
  test("a landscape picture covers the view by its height", () => expect(A.cover(400, 200, 100)).toBe(0.5));
  test("panning can't uncover the view", () => {
    expect(A.clampPan(10, 10, 200, 100, 100)).toEqual({ x: 0, y: 0 });
    expect(A.clampPan(-500, -500, 200, 100, 100)).toEqual({ x: -100, y: 0 });
  });
  test("the square as fractions of the picture", () => {
    expect(A.cropRect(0, 0, 200, 100, 100)).toEqual({ x: 0, y: 0, side: 0.5 });
    expect(A.cropRect(-100, 0, 200, 100, 100)).toEqual({ x: 0.5, y: 0, side: 0.5 });
    const zoomed = A.cropRect(-150, -50, 400, 200, 100);
    expect(zoomed).toEqual({ x: 0.375, y: 0.25, side: 0.25 });
    expect(zoomed.x + zoomed.side).toBeLessThanOrEqual(1);
  });
});
