import { expect, test } from "bun:test";
import { readFileSync } from "node:fs";
import { begin, current, finish, session, settled, submitDuring } from "../../shell/services/pamSession.mjs";

const read = p => readFileSync(new URL("../../" + p, import.meta.url), "utf8");

function lock({ split = true, quickshellOrder = true } = {}) {
  const s = session();
  const pam = { active: false, config: "", started: [] };
  const out = { unlocked: 0, misses: 0 };
  let later = [];
  const lk = { fingerTurn: false, talking: false, held: "" };
  const finger = "finger", password = split ? "password" : "finger";
  function startPam(f) {
    lk.fingerTurn = f;
    begin(s, f);
    pam.config = f ? finger : password;
    pam.active = true;
    pam.started.push(pam.config);
  }
  function afterAbort() {
    if (!settled(s, pam.active)) return;
    lk.talking = true;
    later.push(() => startPam(false));
  }
  function onActive() { if (!pam.active) afterAbort(); }
  function onCompleted(success) {
    const end = finish(s, success);
    if (end === "stale") return;
    lk.talking = false;
    if (end === "unlock") out.unlocked++;
    else out.misses++;
  }
  return {
    s, pam, out, lk,
    listen() { lk.talking = true; startPam(true); },
    submit(pw) {
      lk.held = pw;
      if (lk.talking) {
        if (submitDuring(s, finger !== password) === "switch") { if (pam.active) { pam.active = false; onActive(); } afterAbort(); }
        return;
      }
      lk.talking = true;
      startPam(false);
    },
    end(success) {
      if (quickshellOrder) { pam.active = false; onActive(); onCompleted(success); }
      else { onCompleted(success); pam.active = false; onActive(); }
    },
    stale(success) { onCompleted(success); },
    flush() { const l = later; later = []; l.forEach(f => f()); },
  };
}

for (const quickshellOrder of [true, false]) {
  const order = quickshellOrder ? "inactive before completed" : "completed before inactive";

  test(`a password typed during a separate fingerprint scan switches and is checked once (${order})`, () => {
    const l = lock({ quickshellOrder });
    l.listen();
    l.submit("right");
    expect(l.pam.active).toBe(false);
    l.flush();
    expect(l.pam.started).toEqual(["finger", "password"]);
    l.end(true);
    expect(l.out).toEqual({ unlocked: 1, misses: 0 });
  });

  test(`a late result from the aborted fingerprint scan never shows as a wrong password (${order})`, () => {
    const l = lock({ quickshellOrder });
    l.listen();
    l.submit("right");
    l.stale(false);
    l.flush();
    l.end(true);
    expect(l.out).toEqual({ unlocked: 1, misses: 0 });
  });

  test(`a natural end of a session is taken exactly once (${order})`, () => {
    const l = lock({ quickshellOrder });
    l.listen();
    l.end(false);
    expect(l.out).toEqual({ unlocked: 0, misses: 1 });
    l.stale(true);
    expect(l.out.unlocked).toBe(0);
  });
}

test("one PAM stack for both: the password waits for the stack's own prompt instead of restarting the scan", () => {
  const l = lock({ split: false });
  l.listen();
  l.submit("right");
  l.flush();
  expect(l.pam.started).toEqual(["finger"]);
  expect(l.pam.active).toBe(true);
  expect(current(l.s)).toBe(true);
  l.end(true);
  expect(l.out).toEqual({ unlocked: 1, misses: 0 });
});

test("a second submit while the switch is pending does not abort twice or lose the session", () => {
  const l = lock();
  l.listen();
  l.submit("one");
  l.submit("two");
  l.flush();
  expect(l.pam.started).toEqual(["finger", "password"]);
  expect(l.lk.held).toBe("two");
});

test("nothing unlocks without a successful result from the live session", () => {
  let seed = 7;
  const rnd = n => { seed = (seed * 1103515245 + 12345) & 0x7fffffff; return seed % n; };
  for (let run = 0; run < 2000; run++) {
    const l = lock({ split: rnd(2) === 0, quickshellOrder: rnd(2) === 0 });
    let successes = 0;
    for (let step = 0; step < 12; step++) {
      const a = rnd(6);
      if (a === 0 && !l.lk.talking) l.listen();
      else if (a === 1) l.submit("pw");
      else if (a === 2 && l.pam.active) l.end(false);
      else if (a === 3 && l.pam.active && current(l.s)) { successes++; l.end(true); }
      else if (a === 4 && !current(l.s)) l.stale(rnd(2) === 0);
      else l.flush();
    }
    expect(l.out.unlocked).toBeLessThanOrEqual(successes);
  }
  const s = session();
  expect(finish(s, true)).toBe("stale");
  begin(s, true);
  expect(finish(s, false)).toBe("retry");
  expect(finish(s, true)).toBe("stale");
  begin(s, false);
  expect(finish(s, "yes")).toBe("retry");
});

test("the lock leaves only on an unlock from PamSession.finish", () => {
  const src = read("shell/modules/lock/Lock.qml");
  expect(src).not.toMatch(/\bswitching\b/);
  expect((src.match(/root\.leaving = true/g) || []).length).toBe(1);
  expect((src.match(/release\.restart\(\)/g) || []).length).toBe(1);
  const done = src.match(/onCompleted: result => \{([\s\S]*?)\n {8}\}\n/);
  expect(done).not.toBeNull();
  const body = done[1];
  expect(body.trim().startsWith('const end = PamSession.finish(root.pamRun, result === PamResult.Success);\n            if (end === "stale") return;')).toBe(true);
  const unlock = body.indexOf('if (end === "unlock") {');
  expect(unlock).toBeGreaterThan(-1);
  expect(body.indexOf("root.leaving = true")).toBeGreaterThan(unlock);
  expect(body.indexOf("} else", unlock)).toBeGreaterThan(body.indexOf("release.restart()"));
  expect(src).toMatch(/onError: err => \{\s*if \(!PamSession\.current\(root\.pamRun\)\) return;/);
  expect(src).toMatch(/if \(PamSession\.submitDuring\(pamRun, pamFinger !== pamPassword\) === "switch"\) \{ pam\.abort\(\); afterAbort\(\); \}/);
  expect(src).toMatch(/function afterAbort\(\) \{\s*if \(!PamSession\.settled\(pamRun, pam\.active\)\) return;[\s\S]*?Qt\.callLater\(\(\) => root\.startPam\(false\)\);/);
  expect(src).toMatch(/function startPam\(finger\) \{\s*fingerTurn = finger;\s*gaveWord = false;\s*PamSession\.begin\(pamRun, finger\);\s*pam\.start\(\);/);
});
