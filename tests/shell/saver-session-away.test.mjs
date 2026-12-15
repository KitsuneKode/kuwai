import { describe, expect, test } from "bun:test";
import { readFileSync } from "node:fs";

const saver = readFileSync(new URL("../../shell/services/Saver.qml", import.meta.url), "utf8");

function binding(name) {
  const m = saver.match(new RegExp(String.raw`^\s*readonly property bool ${name}: (.+)$`, "m"));
  return m ? m[1].trim() : "";
}

describe("Saver.sessionAway", () => {
  test("is true exactly when the screensaver shows, the session is locked or the screens are off", () => {
    const expr = binding("sessionAway");
    expect(expr).not.toBe("");
    expect(expr).toMatch(/^[\w\s|]+$/);
    const evaluate = new Function("showing", "locked", "screensOff", `return ${expr};`);
    for (const showing of [false, true]) {
      for (const locked of [false, true]) {
        for (const screensOff of [false, true]) {
          expect(evaluate(showing, locked, screensOff)).toBe(showing || locked || screensOff);
        }
      }
    }
  });

  test("does not wait out the settling time that Saver.away keeps after a wake", () => {
    expect(binding("sessionAway")).not.toContain("settling");
    expect(binding("away")).toBe("locked || screensOff || settling.running");
    expect(saver).toContain("Timer { id: settling; interval: 8000 }");
  });
});
