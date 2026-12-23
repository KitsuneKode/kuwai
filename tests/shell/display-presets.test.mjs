import { describe, expect, test } from "bun:test";
import { readFileSync } from "node:fs";
import * as P from "../../shell/services/displayPresets.mjs";

const read = p => readFileSync(new URL("../../" + p, import.meta.url), "utf8");

describe("display presets", () => {
  test("the shell knows every preset Hyprland knows", () => {
    const lua = read("hypr/kuwai/display.lua");
    const list = lua.match(/list = \{([^}]*)\}/)[1].match(/"(\w+)"/g).map(s => s.slice(1, -1));
    expect(P.PRESETS.map(p => p.id)).toEqual(list);
    const creator = lua.match(/creator = \{([^}]*)\}/)[1].match(/(\w+) = true/g).map(s => s.split(" ")[0]);
    expect([...P.CREATOR].sort()).toEqual(creator.sort());
  });
  test("the CLI knows them too", () => {
    const cli = read("bin/kuwai");
    expect(cli).toContain('local all="' + P.PRESETS.map(p => p.id).join(" ") + '"');
  });
  test("creator presets hold light; the rest don't", () => {
    for (const id of ["accurate", "design", "photo", "video"]) expect(P.holdsLight(id)).toBe(true);
    for (const id of ["everyday", "movie", "gaming", "battery", "", undefined]) expect(P.holdsLight(id)).toBe(false);
  });
  test("the top row groups the creator presets under Accurate", () => {
    expect(P.topOptions().map(o => o.id)).toEqual(["everyday", "accurate", "movie", "gaming", "battery"]);
    expect(P.topOptions(false).map(o => o.id)).toEqual(["everyday", "accurate", "movie", "gaming"]);
    expect(P.topOf("photo")).toBe("accurate");
    expect(P.topOf("movie")).toBe("movie");
    expect(P.pickTop("accurate", "video")).toBe("video");
    expect(P.pickTop("accurate", "everyday")).toBe("accurate");
    expect(P.pickTop("battery", "design")).toBe("battery");
    expect(P.creatorOptions().map(o => o.id)).toEqual(["accurate", "design", "photo", "video"]);
  });
  test("an unknown id falls back to everyday", () => {
    expect(P.info("nope").id).toBe("everyday");
  });
  test("no copy claims a calibration or a reference standard", () => {
    const words = P.PRESETS.map(p => p.about).join(" ") + P.creatorOptions().map(o => o.label).join(" ")
      + P.profileNote([{ name: "DP-1", profile: true, profileSelected: true }], "video")
      + P.profileNote([{ name: "DP-1" }], "video") + P.profileDetail({ name: "DP-1", profile: true, profileSelected: true }, "video");
    expect(words).not.toMatch(/calibrat|certif|709|reference|qualif|guarantee/i);
  });
});

describe("measured profile notes", () => {
  const dell = { name: "DP-1", description: "Dell Inc. DELL U2723QE 0x1A2B", profile: true, profileSelected: true };
  const panel = { name: "eDP-1", description: "BOE 0x0BCA", profile: false, profileSelected: false };
  test("creator preset names which screens have one and which don't", () => {
    expect(P.profileNote([dell, panel], "photo")).toBe("ICC profile available for Dell Inc. DELL U2723QE · none on Built-in");
    expect(P.profileNote([dell], "design")).toBe("ICC profile available for Dell Inc. DELL U2723QE");
    expect(P.profileNote([panel], "accurate")).toBe("No ICC profile yet · colors follow each screen's own settings");
  });
  test("plain presets mention a profile only when one is kept on", () => {
    expect(P.profileNote([{ ...dell, profileSelected: false }, panel], "everyday")).toBe("");
    expect(P.profileNote([dell, panel], "everyday")).toBe("ICC profile selected for Dell Inc. DELL U2723QE");
  });
  test("nothing read, nothing said", () => {
    expect(P.profileNote([], "photo")).toBe("");
    expect(P.profileNote(null, "photo")).toBe("");
  });
  test("per-screen detail is truthful about when it loads", () => {
    expect(P.profileDetail(panel, "photo")).toBe("None yet · colors follow the screen's own settings");
    expect(P.profileDetail(dell, "photo")).toBe("ICC profile selected");
    expect(P.profileDetail({ ...dell, profileSelected: false }, "everyday")).toBe("ICC profile for Accurate presets");
    expect(P.profileDetail({ ...dell, profileSelected: false, hdr: true, profileUse: "always" }, "everyday")).toBe("ICC profile off while HDR is on");
    expect(P.profileDetail({ ...dell, profileSelected: false, profileUse: "always" }, "gaming")).toBe("ICC profile off in Game");
  });
});

describe("the Display service wires them", () => {
  const svc = read("shell/services/Display.qml");
  test("holds come from the preset table, not one preset's name", () => {
    expect(svc).toMatch(/nightHeld: Presets\.holdsLight\(preset\)/);
    expect(svc).toMatch(/hdrHeld: Presets\.holdsLight\(preset\)/);
    expect(svc).not.toMatch(/preset === "accurate"/);
  });
  test("the profile choice goes through kuwai screen as arguments", () => {
    expect(svc).toMatch(/\[kuwaiBin, "screen", String\(name\), "icc", always \? "always" : "creator"\]/);
  });
});
