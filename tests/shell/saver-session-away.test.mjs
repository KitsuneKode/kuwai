import { describe, expect, test } from "bun:test";
import { readdirSync, readFileSync } from "node:fs";

const saver = readFileSync(new URL("../../shell/services/Saver.qml", import.meta.url), "utf8");

function binding(name) {
  const m = saver.match(new RegExp(String.raw`^\s*readonly property bool ${name}: (.+)$`, "m"));
  return m ? m[1].trim() : "";
}

describe("Saver.sessionAway", () => {
  test("services use the shared flag for both away and awake checks", () => {
    const services = new URL("../../shell/services/", import.meta.url);
    const duplicates = [];
    for (const file of readdirSync(services).filter(name => name.endsWith(".qml"))) {
      const source = readFileSync(new URL(file, services), "utf8");
      const chains = source.match(/Saver\.\w+(?:\s*(?:\|\||&&)\s*!?Saver\.\w+){2,}/g) || [];
      for (const chain of chains) {
        const flags = chain.match(/Saver\.(?:showing|locked|screensOff)\b/g);
        if (new Set(flags).size === 3) duplicates.push(file + ": " + chain);
      }
    }
    expect(duplicates).toEqual([]);
  });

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
