import { expect, test } from "bun:test";
import { readFileSync } from "node:fs";

const read = f => readFileSync(new URL("../../shell/" + f, import.meta.url), "utf8");

test("local servers have one surface, System → Ports, with Open and Stop", () => {
  const ports = read("modules/island/PortsView.qml");
  expect(ports).toContain("Ports.openUrl(row.port, row.host)");
  expect(ports).toContain("Ui.HoldPill {");
  expect(ports).toContain("Ports.confirmRow(row.key, action, row.title)");
  expect(ports).toContain("on this network");
});

test("the Agents panel doesn't repeat them, and never stops anything itself", () => {
  const src = read("modules/island/AgentsPanel.qml");
  expect(src).not.toContain('text: "All ports"');
  expect(src).not.toContain("Ports.watch");
  expect(src).not.toContain("serverSubline");
  expect(src).not.toContain("stopServer");
  expect(src).not.toContain("Force stop");
  expect(src).not.toContain("kuwai-procs");
});

test("provider trouble in Agents is a door to Usage, not the provider's setup text", () => {
  const s = read("modules/island/AgentsPanel.qml");
  expect(s).toContain("Providers.troubleLine");
  expect(s).toContain('Island.open("usage"');
  expect(s).not.toContain("Providers.why");
});
