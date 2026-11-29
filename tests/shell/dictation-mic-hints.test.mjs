import { expect, test } from "bun:test";
import { readFileSync } from "node:fs";
import { LIVE } from "../../shell/services/dictationLive.mjs";

const qml = readFileSync(new URL("../../shell/modules/island/DictationPanel.qml", import.meta.url), "utf8");
const block = (() => {
  const i = qml.indexOf("readonly property string detail: {");
  for (let k = qml.indexOf("{", i), d = 0; k < qml.length; k++) {
    if (qml[k] === "{") d++;
    else if (qml[k] === "}" && --d === 0) return qml.slice(qml.indexOf("{", i), k + 1);
  }
})();
const detail = (phase) => new Function("phase", "live", "app", "commanding", "panel", "DictationLive", block)(
  phase, LIVE.indexOf(phase) >= 0, "Zen", false, { asking: "", options: [] }, { clock: "0:12", ending: null, hidden: false });

test("the mic hints show while the take is still live", () => {
  expect(LIVE).toContain("quiet");
  expect(detail("quiet")).toBe("Speak a little closer to the mic.");
  for (const p of ["muted", "silent-mic", "silent"]) expect(detail(p)).toBe("Check the microphone in Sound.");
});

test("an ordinary live take still shows where it goes and for how long", () => {
  expect(detail("listening")).toBe("Into Zen · 0:12");
});
