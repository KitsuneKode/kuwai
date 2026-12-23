import { expect, test } from "bun:test";
import { changeOf, doing, endingOf, nameOf, pictureOf, ringOf, stageOf } from "../../shell/services/appChange.mjs";
import { commitOf, hints, removable, spokenOf, verbOf } from "../../shell/modules/island/launcherModes.mjs";

test("a run is an app change only when it installs or removes and updates nothing", () => {
  expect(changeOf({ add: ["obs-studio"] })).toEqual({ op: "add", ids: ["obs-studio"] });
  expect(changeOf({ flatpakAdd: ["flathub:com.obsproject.Studio"] })).toEqual({ op: "add", ids: ["com.obsproject.Studio"] });
  expect(changeOf({ remove: ["a", "b"] })).toEqual({ op: "remove", ids: ["a", "b"] });
  expect(changeOf({ repo: true, add: ["obs-studio"] })).toBe(null);
  expect(changeOf({ flatpak: ["org.x.Y"], add: ["a"] })).toBe(null);
  expect(changeOf({ add: ["a"], remove: ["b"] })).toBe(null);
  expect(changeOf({})).toBe(null);
  expect(changeOf(null)).toBe(null);
});

test("one AUR package is an install only when you asked for that one", () => {
  expect(changeOf({ aur: ["localsend-bin"] })).toBe(null);
  expect(changeOf({ aur: ["localsend-bin"] }, { id: "other" })).toBe(null);
  expect(changeOf({ aur: ["localsend-bin"] }, { id: "localsend-bin" })).toEqual({ op: "add", ids: ["localsend-bin"] });
  expect(changeOf({ aur: ["localsend-bin", "b"] }, { id: "localsend-bin" })).toBe(null);
});

test("the name is the app's own, then what you clicked, then the package", () => {
  const c = changeOf({ add: ["obs-studio"] });
  expect(nameOf(c, null, "OBS Studio")).toBe("OBS Studio");
  expect(nameOf(c, { id: "obs-studio", title: "obs-studio" })).toBe("obs-studio");
  expect(nameOf(c, { id: "gimp", title: "GIMP" })).toBe("obs-studio");
  expect(nameOf(changeOf({ flatpakAdd: ["flathub:com.obsproject.Studio"] }), null)).toBe("Studio");
  expect(nameOf(changeOf({ remove: ["a", "b", "c"] }), null)).toBe("3 packages");
  expect(doing(c, "OBS Studio")).toBe("Installing OBS Studio");
  expect(doing(null, "")).toBe("");
});

test("the ring only moves forward and the word follows pacman", () => {
  const feed = [{ e: "phase", id: "check" }, { e: "phase", id: "add" }, { e: "progress", phase: "add", what: "checking keys", k: 1, n: 1 },
    { e: "progress", phase: "add", what: "installing obs-studio", k: 1, n: 2 }, { e: "log" }, { e: "progress", phase: "add", what: "installing qt6", k: 2, n: 2 }, { e: "phase", id: "after" }];
  let ring = 0.02, stage = "Starting";
  const seen = [];
  for (const ev of feed) {
    const next = ringOf(ev, ring);
    expect(next).toBeGreaterThanOrEqual(ring);
    ring = next; stage = stageOf(ev, stage); seen.push(stage);
  }
  expect(seen).toEqual(["Starting", "Downloading", "Checking", "Installing", "Installing", "Installing", "Finishing"]);
  expect(ring).toBeLessThan(1);
  expect(ringOf({ e: "progress", phase: "add", k: undefined, n: 0 }, 0.3)).toBeGreaterThanOrEqual(0.3);
});

test("the ending says what happened and offers the one next step", () => {
  const change = { op: "add", ids: ["obs-studio"] }, name = "OBS Studio";
  expect(endingOf({ change, name, openable: true, result: { ok: true }, size: "82 MB" })).toEqual({ ok: true, title: "OBS Studio is ready", sub: "Installed · 82 MB", act: "open" });
  expect(endingOf({ change, name, openable: false, result: { ok: true } }).act).toBe("done");
  expect(endingOf({ change, name, openable: true, result: { ok: false, reason: "No space" } })).toEqual({ ok: false, title: "Couldn’t install OBS Studio", sub: "No space", act: "details" });
  expect(endingOf({ change, name, openable: true, result: { ok: false }, error: "obs-studio wasn't installed (see the log). If it couldn't be downloaded, update first." }).sub).toBe("Details say why, and what to try");
  expect(endingOf({ change, name, openable: true, result: { ok: true, unknown: true } }).ok).toBe(false);
  expect(endingOf({ change: { op: "remove", ids: ["x"] }, name, openable: false, result: { ok: true } }).title).toBe("OBS Studio removed");
  expect(endingOf({ change, name, openable: false, result: null }).ok).toBe(false);
});

test("a package borrows the same app's picture, an AUR one never does", () => {
  const hits = [{ name: "OBS Studio", flatpak: true, icon: "/i/obs.png" }, { name: "OBS Studio", icon: "/fake.png" }];
  expect(pictureOf({ name: "obs-studio" }, hits).icon).toBe("/i/obs.png");
  expect(pictureOf({ name: "obs-studio", aur: true }, hits).icon).toBe("");
  expect(pictureOf({ name: "obs-vkcapture" }, hits).icon).toBe("");
  expect(pictureOf({ name: "obs-studio", app: "com.obsproject.Studio" }, hits)).toEqual({ app: "com.obsproject.Studio", icon: "" });
});

test("an installed app opens on Enter and is removed only by holding Control Enter; the row and the footer agree", () => {
  const row = { kind: "pkg", name: "OBS", pkg: { installed: true, app: "com.obsproject.Studio" } };
  expect(commitOf(row)).toBe("tap");
  expect(verbOf(row)).toBe("Open");
  expect(removable(row)).toBe(true);
  expect(hints({ query: "+ obs", row })).toEqual([["↵", "Open"], ["Hold Ctrl+↵", "Remove"], ["esc", "Clear"]]);
  expect(spokenOf({ rows: [row], current: 0 })).toContain("Enter to open, hold Control Enter to remove");
  const library = { kind: "pkg", name: "ripgrep", pkg: { installed: true } };
  expect(removable(library)).toBe(false);
  expect(commitOf(library)).toBe("hold");
  expect(removable({ kind: "pkg", pkg: { app: "x" } })).toBe(false);
});
