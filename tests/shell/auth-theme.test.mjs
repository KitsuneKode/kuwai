import { expect, test } from "bun:test";
import { functions } from "../helpers/qml.mjs";

const look = (accent, extra = {}) => JSON.stringify({ schema: 1, role: { accent, bg: "#0d0d0d" }, mode: "dark", ...extra });

function theme(lookText, dcol, extra = {}) {
  const s = { accent: "blue", colorMode: 0, themeName: "", Qt: { color: c => c },
    kuwaiLook: { ok: lookText !== null, text: () => lookText }, themeDcol: { ok: false }, themeKitty: { ok: false },
    wallDcol: { ok: !!dcol, text: () => dcol }, vivid: c => "vivid " + c, ...extra };
  return functions("shell-auth/config/Theme.qml", ["lookInfo", "dcolAccent", "kittyAccent", "recolor"], s);
}

test("the password prompt takes the kuwai theme's accent, as the shell does", () => {
  const t = theme(look("#d45e73"), 'dcol_1xa7="336699"');
  t.recolor();
  expect(t.accent).toBe("#d45e73");
});

test("a wallpaper look does not override a named HyDE theme in theme colour mode", () => {
  const t = theme(look("#f5e683", { source: { kind: "wallpaper" } }), 'dcol_1xa7="336699"', {
    themeName: "Lantern Rain",
    themeKitty: { ok: true, text: () => "active_tab_background #ef7d4a\ncolor4 #224466\n" }
  });
  t.recolor();
  expect(t.accent).toBe("vivid #ef7d4a");
});

test("without a kuwai look it keeps HyDE's wallpaper colour", () => {
  const t = theme(null, 'dcol_1xa7="336699"');
  t.recolor();
  expect(t.accent).toBe("vivid #336699");
});

test("a look file that isn't one is not a colour", () => {
  for (const bad of ["{", look("red"), look("#12345"), JSON.stringify({ schema: 2, role: { accent: "#ffffff" } })]) {
    const t = theme(bad, 'dcol_1xa7="336699"');
    t.recolor();
    expect(t.accent).toBe("vivid #336699");
  }
});
