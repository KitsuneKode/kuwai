import { expect, test } from "bun:test";
import { readFileSync } from "node:fs";
import { card, ends, names, open } from "../../shell/services/leaving.mjs";

const read = p => readFileSync(new URL("../../" + p, import.meta.url), "utf8");
const win = (name, cls = name.toLowerCase(), address = "a" + name.length) => ({ name, cls, address });

test("only leaving the session asks apps to close", () => {
  expect(["logout", "reboot", "poweroff", "suspend", ""].map(ends)).toEqual([true, true, true, false, false]);
  expect(ends("constructor")).toBe(false);
});

test("kuwai's own windows and nameless ones aren't waited for", () => {
  expect(open([win("Krita"), win("", "kuwai-term"), win("", "xdg-desktop-portal-gtk"), { name: "x", cls: "x", address: "" }])).toEqual([win("Krita")]);
});

test("the card names who is still open and never shuts down on Enter", () => {
  const said = [];
  const c = card("poweroff", [win("Krita"), win("Krita")], () => said.push("anyway"), () => said.push("cancel"));
  expect(c).toMatchObject({ title: "Krita is still open", sub: "It may be asking you to save", sticky: true, named: true });
  expect(c.act.primary[0]).toBe("Cancel");
  expect(c.act.secondary[0]).toBe("Shut Down Anyway");
  c.act.secondary[1](); c.act.primary[1]();
  expect(said).toEqual(["anyway", "cancel"]);
  expect(card("reboot", [win("Krita"), win("Kate")], () => {}, () => {}).title).toBe("Krita and Kate are still open");
  expect(card("logout", [win("Krita"), win("Kate"), win("Zed")], () => {}, () => {}).title).toBe("3 apps are still open");
  expect(card("logout", [win("Visual Studio Code"), win("GNU Image Manipulation Program")], () => {}, () => {})).toMatchObject({ title: "2 apps are still open", sub: "Visual Studio Code, GNU Image Manipulation Program" });
  expect(names([{ name: "", cls: "", address: "1" }])).toEqual(["An app"]);
});

test("a rehearsal, a lock screen and the switch in Settings leave at once", () => {
  const qml = read("shell/services/Leaving.qml");
  for (const why of ["!Settings.closeAppsFirst", "Saver.locked", 'Quickshell.env("KUWAI_DRYRUN") === "1"', "!read().length"]) expect(qml).toContain(why);
  expect(read("shell/modules/island/PowerPanel.qml")).toContain("Leaving.start(a.bye, a.cmd)");
  expect(read("shell/services/Boot.qml")).toContain('Leaving.start("reboot"');
});
