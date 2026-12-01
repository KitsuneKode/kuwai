import { expect, test } from "bun:test";
import { readFileSync } from "node:fs";

const src = readFileSync(new URL("../../shell/services/DeviceArt.qml", import.meta.url), "utf8");

test("a device's art is looked up without writing anything (Outputs.live reads it inside a binding)", () => {
  const body = src.slice(src.indexOf("function lookup("), src.indexOf("\n    }\n", src.indexOf("function lookup(")));
  expect(body).not.toMatch(/parse\(\)|entries\s*=|parsed\s*=|present\s*=/);
  expect(src).toContain("Component.onCompleted: if (!parsed) parse()");
});
