import { describe, expect, test } from "bun:test";
import { mkdirSync, mkdtempSync, readFileSync, writeFileSync } from "node:fs";
import { spawnSync } from "node:child_process";
import { tmpdir } from "node:os";
import { blind, noteOf, syncOf, troubled } from "../../shell/services/calendarSync.mjs";

const read = p => readFileSync(new URL("../../" + p, import.meta.url), "utf8");
const src = read("shell/services/Calendar.qml");
const m = /command: \["sh", "-c", (`[\s\S]*?`), "sh", root\.cacheDir, root\.listPath, Paths\.bin \+ "\/kuwai-ics-utc"\]/.exec(src);
const utc = new URL("../../bin/kuwai-ics-utc", import.meta.url).pathname;

function fetchWith(list, curl, cached) {
  const d = mkdtempSync(tmpdir() + "/cal-sync-");
  const bin = d + "/bin";
  mkdirSync(bin);
  mkdirSync(d + "/cache");
  writeFileSync(bin + "/curl", "#!/bin/sh\n" + curl, { mode: 0o755 });
  writeFileSync(bin + "/secret-tool", "#!/bin/sh\nexit 1\n", { mode: 0o755 });
  for (const [name, body] of Object.entries(cached || {})) writeFileSync(d + "/cache/" + name, body);
  writeFileSync(d + "/list", list(d));
  const r = spawnSync("sh", ["-c", eval(m[1]), "sh", d + "/cache", d + "/list", utc], { encoding: "utf8", env: { PATH: `${bin}:/usr/bin:/bin`, HOME: d } });
  return { r, d };
}

describe("the fetch says how each calendar went", () => {
  test("the command keeps its shape (links stay out of argv)", () => {
    expect(m).toBeTruthy();
  });

  test("a fetched link, a stale one, a missing one, a local file, a missing file, a keyring name and plain http", () => {
    const ics = "BEGIN:VCALENDAR\nX-WR-CALNAME:Home\nEND:VCALENDAR\n";
    const { r } = fetchWith(d => {
      writeFileSync(d + "/a.ics", ics);
      return ["https://ok.invalid/x.ics", "https://user:tok@down.invalid/secret-token/basic.ics", "https://gone.invalid/y.ics",
              d + "/a.ics", d + "/nope.ics", "keyring:family", "http://plain.invalid/z.ics"].join("\n") + "\n";
    }, 'case "$(cat)" in *ok.invalid*) while [ $# -gt 0 ]; do [ "$1" = -o ] && { printf "BEGIN:VCALENDAR\\nX-WR-CALNAME:Work\\nEND:VCALENDAR\\n" > "$2"; }; shift; done; exit 0 ;; esac\nexit 22\n',
    { "2.ics": "BEGIN:VCALENDAR\nEND:VCALENDAR\n" });
    expect(r.status).toBe(0);
    const accounts = syncOf(r.stdout);
    expect(accounts.map(a => [a.index, a.state, a.label, a.name])).toEqual([
      [1, "ok", "ok.invalid", "Work"],
      [2, "stale", "down.invalid", ""],
      [3, "failed", "gone.invalid", ""],
      [4, "ok", "a.ics", "Home"],
      [5, "missing", "nope.ics", ""],
      [6, "keyring", "family", ""],
      [7, "insecure", "plain.invalid", ""]
    ]);
    expect(r.stdout).not.toContain("secret-token");
    expect(r.stdout).not.toContain("tok@");
  });

  test("a failed download leaves no half file behind", () => {
    const { r, d } = fetchWith(() => "https://gone.invalid/y.ics\n", 'while [ $# -gt 0 ]; do [ "$1" = -o ] && : > "$2"; shift; done\nexit 22\n');
    expect(r.status).toBe(0);
    expect(spawnSync("ls", [d + "/cache"], { encoding: "utf8" }).stdout.trim()).toBe("");
  });
});

describe("reading the status lines", () => {
  test("a calendar's own name wins, unknown states count as failed, end markers close a file", () => {
    const text = "X-KUWAI-SYNC:1:ok:a.invalid\nBEGIN:VCALENDAR\nX-WR-CALNAME:Team\\, all\nEND:VCALENDAR\nX-RICE-END-OF-FILE\nX-WR-CALNAME:Stray\nX-KUWAI-SYNC:2:weird:b\n";
    expect(syncOf(text)).toEqual([
      { index: 1, state: "ok", label: "a.invalid", name: "Team, all" },
      { index: 2, state: "failed", label: "b", name: "" }
    ]);
    expect(syncOf("")).toEqual([]);
  });

  test("names are kept short", () => {
    expect(syncOf("X-KUWAI-SYNC:1:ok:" + "x".repeat(200))[0].label.length).toBe(80);
  });

  test("only trouble is shown; nothing to show is not the same as nothing scheduled", () => {
    const ok = { index: 1, state: "ok", label: "a", name: "" };
    const stale = { index: 2, state: "stale", label: "b", name: "" };
    const failed = { index: 3, state: "failed", label: "c", name: "" };
    expect(troubled([ok, stale, failed])).toEqual([stale, failed]);
    expect(blind([failed])).toBe(true);
    expect(blind([failed, stale])).toBe(false);
    expect(blind([ok])).toBe(false);
    expect(blind([])).toBe(false);
  });

  test("each trouble says what happened, in words, never a path or a helper", () => {
    const at = state => noteOf({ index: 4, state, label: "cal.invalid", name: "" });
    expect(at("stale")).toMatchObject({ title: "cal.invalid", severe: false });
    expect(at("failed").severe).toBe(true);
    expect(noteOf({ index: 4, state: "failed", label: "", name: "" }).title).toBe("Calendar 4");
    for (const s of ["stale", "failed", "missing", "keyring", "insecure"]) {
      expect(at(s).detail).toMatch(/^[A-Z]/);
      expect(at(s).detail).not.toMatch(/\/|kuwai-|curl|secret-tool|exit/);
    }
  });
});

describe("the calendar panel", () => {
  const panel = read("shell/modules/island/CalendarPanel.qml");

  test("shows each troubled calendar with a way to sync again, and doesn't claim an empty day it couldn't read", () => {
    expect(panel).toContain("model: Calendar.troubled");
    expect(panel).toContain('action: Calendar.syncing ? "" : "Sync again"');
    expect(panel).toContain("onActed: Calendar.retry()");
    expect(panel).toContain("!Calendar.blind && dayList.dayEvents.length === 0");
    expect(src).toContain("root.accounts = Sync.syncOf(text);");
  });

  test("rehearsal has a failed and a stale scene", () => {
    const ids = JSON.parse(read("tests/ui/scenes.json")).scenes.map(s => s.id);
    expect(ids).toContain("calendar/sync-failed");
    expect(ids).toContain("calendar/sync-stale-worst");
  });
});
