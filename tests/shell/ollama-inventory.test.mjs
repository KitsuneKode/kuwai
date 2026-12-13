import { expect, test } from "bun:test";
import { functions } from "../helpers/qml.mjs";

function service(model = "", messages = []) {
  return functions("shell/services/OllamaService.qml", ["applyInventory", "defaultModel", "hasCap", "contextFor"],
    { model, messages, sessions: [], busyHere: false });
}

const ready = JSON.stringify({ status: "ready", models: ["plain", "agent"], running: [{ name: "agent", contextLength: 4096 }],
  info: { plain: { contextLength: 2048 }, agent: { capabilities: ["tools", "vision"], contextLength: 32768 } } });

test("only a fresh chat defaults to an installed model; missing choices survive refresh", () => {
  for (const [model, messages, expected] of [["", [], "agent"], ["missing", [{}], "missing"], ["", [{}], ""]]) {
    const s = service(model, messages);
    s.applyInventory(ready);
    expect(s.model).toBe(expected);
    for (const response of ["", "{", '{"status":"offline"}', '{"status":"ready","models":[]}']) {
      s.applyInventory(ready);
      s.applyInventory(response);
      expect(s.availableModels).toEqual([]);
      expect(s.runningModels).toEqual([]);
      expect(s.modelInfo).toEqual({});
      expect(s.model).toBe(model);
    }
  }
});

test("picker separates requested context from model limit and unknown capabilities", () => {
  const s = service();
  s.applyInventory(ready);
  const menu = functions("shell/modules/assistant/ai/ModelPickerMenu.qml", ["guidance", "tokens", "describe"], { OllamaService: s });
  expect(s.contextFor("plain")).toBe(2048);
  expect(menu.describe("agent")).toContain("4096 context requested · 32768 max");
  expect(menu.guidance("agent")).toMatch(/Tools.*Vision/);
  expect(menu.guidance("plain")).toContain("unknown");
});
