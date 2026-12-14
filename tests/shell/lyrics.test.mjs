import { describe, expect, test } from "bun:test";
import { readFileSync } from "node:fs";
import * as L from "../../shell/modules/island/lyrics.mjs";

const read = p => readFileSync(new URL("../../" + p, import.meta.url), "utf8");

describe("LRC parsing", () => {
  test("timestamps in mm:ss.xx, mm:ss.xxx, mm:ss and mm:ss:xx", () => {
    const lines = L.parseLrc("[00:01.50]one\n[01:02.250]two\n[02:03]three\n[03:04:10]four");
    expect(lines.map(l => l.t)).toEqual([1.5, 62.25, 123, 184.1]);
    expect(lines.map(l => l.text)).toEqual(["one", "two", "three", "four"]);
  });

  test("a line with several timestamps repeats, in time order", () => {
    const lines = L.parseLrc("[00:30.00][00:10.00]chorus\n[00:20.00]verse");
    expect(lines).toEqual([{ t: 10, text: "chorus" }, { t: 20, text: "verse" }, { t: 30, text: "chorus" }]);
  });

  test("metadata tags are skipped and an offset shifts every line", () => {
    const lines = L.parseLrc("[ar:Someone]\n[ti:Song]\n[offset:+500]\n[00:02.00]late");
    expect(lines).toEqual([{ t: 1.5, text: "late" }]);
  });

  test("bad seconds, empty and non-text input give nothing", () => {
    expect(L.parseLrc("[00:75.00]no")).toEqual([]);
    expect(L.parseLrc("")).toEqual([]);
    expect(L.parseLrc(null)).toEqual([]);
    expect(L.parseLrc("just words")).toEqual([]);
  });

  test("an empty timed line stays as a gap, control characters go", () => {
    const lines = L.parseLrc("[00:01.00]\n[00:02.00]a\u0007b");
    expect(lines).toEqual([{ t: 1, text: "" }, { t: 2, text: "ab" }]);
  });

  test("lines and text are bounded", () => {
    const many = Array.from({ length: L.MAX_LINES + 50 }, (_, i) => "[00:01.00]x").join("\n");
    expect(L.parseLrc(many).length).toBe(L.MAX_LINES);
    expect(L.parseLrc("[00:01.00]" + "a".repeat(L.MAX_TEXT * 2))[0].text.length).toBe(L.MAX_TEXT);
  });
});

describe("the active line", () => {
  const lines = L.parseLrc("[00:05.00]a\n[00:10.00]b\n[00:15.00]c");
  test("before the first line nothing is active", () => {
    expect(L.activeIndex(lines, 0)).toBe(-1);
    expect(L.activeIndex(lines, 4.99)).toBe(-1);
  });
  test("each line holds until the next begins", () => {
    expect(L.activeIndex(lines, 5)).toBe(0);
    expect(L.activeIndex(lines, 9.9)).toBe(0);
    expect(L.activeIndex(lines, 10)).toBe(1);
    expect(L.activeIndex(lines, 600)).toBe(2);
  });
  test("plain lyrics and empty lists never highlight", () => {
    expect(L.activeIndex(L.parsePlain("a\nb"), 30)).toBe(-1);
    expect(L.activeIndex([], 30)).toBe(-1);
    expect(L.activeIndex(lines, NaN)).toBe(-1);
  });
});

describe("the helper's answer", () => {
  test("synced wins over plain", () => {
    const l = L.fromHelper({ status: "found", synced: "[00:01.00]hi", plain: "hi", source: "lrclib" });
    expect(l.status).toBe("synced");
    expect(l.synced).toBe(true);
    expect(l.lines).toEqual([{ t: 1, text: "hi" }]);
  });
  test("plain text falls back when there is no timing", () => {
    const l = L.fromHelper({ status: "found", synced: "", plain: "first\nsecond", source: "cache" });
    expect(l.status).toBe("plain");
    expect(l.lines.map(x => x.text)).toEqual(["first", "second"]);
    expect(l.source).toBe("cache");
  });
  test("instrumental, none and errors are their own states", () => {
    expect(L.fromHelper({ status: "found", instrumental: true }).status).toBe("instrumental");
    expect(L.fromHelper({ status: "none", synced: "", plain: "" }).status).toBe("none");
    expect(L.fromHelper({ status: "error" }).status).toBe("error");
    expect(L.parseHelperLine("not json").status).toBe("error");
    expect(L.parseHelperLine("").status).toBe("error");
  });
});

describe("asking for lyrics", () => {
  test("the track reaches the helper as arguments, cleaned and bounded", () => {
    expect(L.helperArgs({ title: " Slow Tide ", artist: "Lanterns", album: "", length: 243.4 }))
      .toEqual(["--title", "Slow Tide", "--artist", "Lanterns", "--duration", "243"]);
    expect(L.helperArgs({ title: "x; rm -rf ~", artist: "$(id)", album: "A", length: 0 }))
      .toEqual(["--title", "x; rm -rf ~", "--artist", "$(id)", "--album", "A"]);
  });
  test("no title or artist: nothing is asked", () => {
    expect(L.helperArgs({ title: "", artist: "a", album: "", length: 1 })).toEqual([]);
    expect(L.trackKey({ title: "t", artist: "", album: "", length: 1 })).toBe("");
  });
  test("clicking a line seeks only when the player can", () => {
    expect(L.seekFraction({ t: 60, text: "" }, true, 240)).toBe(0.25);
    expect(L.seekFraction({ t: 60, text: "" }, false, 240)).toBe(-1);
    expect(L.seekFraction({ t: -1, text: "" }, true, 240)).toBe(-1);
    expect(L.seekFraction({ t: 60, text: "" }, true, 0)).toBe(-1);
  });
});

describe("the panel keeps the house rules", () => {
  const panel = read("shell/modules/island/MediaPanel.qml");
  test("the helper runs only from the open Lyrics view, as argv", () => {
    expect(panel).toMatch(/lyricsProc\.command = \[Paths\.bin \+ "\/kuwai-lyrics"\]\.concat\(L\.helperArgs\(np\.track\)\)/);
    expect(panel).toMatch(/if \(!np\.lyricsOpen \|\| np\.lyricsStage \|\| np\.lyricsKey === ""\) return;/);
    expect(panel).toMatch(/else \{ Island\.popLayer\("media-lyrics"\); lyricsSoon\.stop\(\); lyricsProc\.running = false; \}/);
  });
  test("scrolling follows reduced motion and the height stays inside panelMaxH", () => {
    expect(panel).toMatch(/highlightMoveDuration: Theme\.reduceMotion \? 0 : Theme\.durSlow/);
    expect(panel).toMatch(/np\.lyricsOpen \|\| np\.shazamOpen \? Math\.min\(Theme\.panelMaxH - Theme\.s5 \* 2, Theme\.sp\(396\)\)/);
  });
  test("lyrics scenes exist", () => {
    const ids = JSON.parse(read("tests/ui/scenes.json")).scenes.map(s => s.id);
    for (const id of ["media/lyrics", "media/lyrics-plain", "media/lyrics-none"]) expect(ids).toContain(id);
  });
});
