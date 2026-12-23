import { expect, test } from "bun:test";
import { readFileSync } from "node:fs";

const read = f => readFileSync(new URL("../../shell/" + f, import.meta.url), "utf8");

test("what runs has one surface and one helper: System's tabs and the launcher show the same view", () => {
  expect(read("modules/island/SystemPanel.qml").match(/RunningView \{/g)).toHaveLength(2);
  expect(read("modules/island/LauncherPanel.qml").match(/RunningView \{/g)).toHaveLength(1);
  for (const f of ["modules/island/LauncherPanel.qml", "modules/island/LauncherSources.qml", "modules/island/RunningView.qml", "modules/island/RunningRow.qml"])
    expect(read(f)).not.toContain("kuwai-procs");
});

test("the Agents panel doesn't repeat them, and never stops anything itself", () => {
  const src = read("modules/island/AgentsPanel.qml");
  expect(src).not.toContain('text: "All ports"');
  expect(src).not.toContain("Running.");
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
