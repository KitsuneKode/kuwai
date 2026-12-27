import { expect, test } from "bun:test";
import { functions } from "../helpers/qml.mjs";
import { readFileSync } from "node:fs";

const src = readFileSync(new URL("../../shell/services/DeviceArt.qml", import.meta.url), "utf8");

test("a device's art is looked up without writing anything (Outputs.live reads it inside a binding)", () => {
  const body = src.slice(src.indexOf("function lookup("), src.indexOf("\n    }\n", src.indexOf("function lookup(")));
  expect(body).not.toMatch(/parse\(\)|entries\s*=|parsed\s*=|present\s*=/);
  expect(src).not.toContain("blockLoading: true");
  expect(src).toContain("onLoaded: root.parse(text())");
});

test("the last readable device list survives an interrupted write", () => {
  const s = functions("shell/services/DeviceArt.qml", ["parse", "lookup"], { entries: [], present: {} });
  s.parse('[{"match":"buds","label":"Studio"}]');
  s.parse("[");
  expect(s.lookup("Buds").label).toBe("Studio");
  s.parse("[]");
  expect(s.lookup("Buds")).toBeNull();
});
