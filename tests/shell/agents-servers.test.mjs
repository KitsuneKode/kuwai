import { expect, test } from "bun:test";
import { readFileSync } from "node:fs";

const path = "shell/modules/island/AgentsPanel.qml";
const src = () => readFileSync(new URL("../../" + path, import.meta.url), "utf8");

test("local servers in Agents are one line to System → Ports, never a second list", () => {
  const s = src();
  expect(s).toContain('Island.openSystem("ports")');
  expect(s).toContain("local servers");
  expect(s).not.toContain("Ports.openUrl");
  expect(s).not.toContain("Ports.press");
  expect(s).not.toContain("model: Ports.rows");
  expect(s).not.toContain("stopServer");
  expect(s).not.toContain("kuwai-procs");
});

test("provider trouble in Agents is a door to Usage, not the provider's setup text", () => {
  const s = src();
  expect(s).toContain("Providers.troubleLine");
  expect(s).toContain('Island.open("usage"');
  expect(s).not.toContain("Providers.why");
});
