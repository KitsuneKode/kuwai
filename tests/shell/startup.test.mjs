import { describe, expect, test } from "bun:test";
import { detail, read, switched, total } from "../../shell/services/startup.mjs";

const item = more => ({ id: "ollama.service", name: "Ollama", about: "", on: true, running: true, once: false, bytes: 26e6, ...more });

describe("what starts when you log in", () => {
  test("only whole rows with a service's name are taken", () => {
    expect(read("nope")).toBeNull();
    expect(read("{}")).toBeNull();
    expect(read(JSON.stringify([item(), null, item({ id: "--now" }), item({ id: "a.socket" }), item({ name: "" })]))).toEqual([item()]);
    expect(read(JSON.stringify([{ id: "x.service", name: "X", bytes: "much" }]))[0]).toEqual({ id: "x.service", name: "X", about: "", on: false, running: false, once: false, bytes: 0 });
  });
  test("each row says what it uses, and that turning it off waits for the next login", () => {
    expect(detail(item())).toBe("Uses 26 MB now");
    expect(detail(item({ on: false }))).toBe("Uses 26 MB now. Stays until you log out");
    expect(detail(item({ running: false }))).toBe("Not running now");
    expect(detail(item({ running: false, once: true }))).toBe("Runs once and ends");
  });
  test("the sum counts what runs", () => {
    expect(total([item(), item({ bytes: 100e6 }), item({ running: false, bytes: 9e9 })])).toBe("Together they use 126 MB. A change counts from your next login.");
    expect(total([item({ running: false })])).toBe("A change counts from your next login.");
    expect(total([])).toBe("Nothing you added starts by itself.");
  });
  test("a switch moves at once and alone", () => {
    const before = [item(), item({ id: "b.service" })];
    expect(switched(before, "b.service", false).map(i => i.on)).toEqual([true, false]);
    expect(before[1].on).toBe(true);
  });
});
