import { describe, expect, test } from "bun:test";
import { readFileSync } from "node:fs";
import { push, resolve, last, numberOf, mentionsLast, MAX } from "../../shell/services/calcTape.mjs";

const src = readFileSync(new URL("../../shell/services/calc.js", import.meta.url), "utf8").replace(/^\.pragma library\s*$/m, "");
const { evaluate, looksLikeMath, qalcAnswer } = new Function(src + "\nreturn { evaluate, looksLikeMath, qalcAnswer };")();
const fx = { time: 0, rates: { USD: 1, JPY: 158.18, EUR: 0.92, INR: 83.1, GBP: 0.79 } };
const v = (q) => (evaluate(q, fx) || {}).value;

describe("arithmetic", () => {
  test("12 * 7", () => expect(v("12 * 7")).toBe("84"));
  test("12 x 7", () => expect(v("12 x 7")).toBe("84"));
  test("powers and brackets", () => expect(v("(3 + 4)^2")).toBe("49"));
  test("= prefix", () => expect(v("= 2 + 2")).toBe("4"));
  test("thousands", () => expect(v("1,000 + 5")).toBe("1,005"));
  test("100 + 10/100", () => expect(v("100 + 10/100")).toBe("100.1"));
});

describe("percent, as a calculator does", () => {
  test("100 + 10%", () => expect(v("100 + 10%")).toBe("110"));
  test("250 - 20%", () => expect(v("250 - 20%")).toBe("200"));
  test("12 + 8 * 90 + 10%", () => expect(v("12 + 8 * 90 + 10%")).toBe("805.2"));
  test("15% of 80", () => expect(v("15% of 80")).toBe("12"));
});

describe("units", () => {
  test("10 km to miles", () => expect(v("10 km to miles")).toBe("6.2137 miles"));
  test("72 f in c", () => expect(v("72 f in c")).toBe("22.2222 °C"));
  test("3 gib to mb", () => expect(v("3 gib to mb")).toBe("3,221.23 mb"));
  test("mixed, in the first unit", () => expect(v("6 mi + 376 yd + 4.78 in")).toBe("6.2137 mi"));
  test("mixed, to a unit", () => expect(v("6 mi + 376 yd + 4.78 in to m")).toBe("10,000 m"));
  test("mixed dimensions refuse", () => expect(evaluate("6 mi + 3 kg", fx)).toBe(null));
});

describe("currencies", () => {
  test("20 usd to yen", () => expect(v("20 usd to yen")).toBe("3,163.6 JPY"));
  test("$20 in rupees", () => expect(v("$20 in rupees")).toBe("1,662 INR"));
  test("5€ to £", () => expect(v("5€ to £")).toBe("4.2935 GBP"));
  test("no rates yet: pending", () => expect(evaluate("20 usd to eur", null).pending).toBe(true));
});

describe("not math", () => {
  for (const q of ["firefox", "kitty", "settings", "note buy milk", ""])
    test(JSON.stringify(q), () => {
      expect(evaluate(q, fx)).toBe(null);
      expect(looksLikeMath(q)).toBe(false);
    });
  test("asks qalc for sqrt(2)", () => expect(looksLikeMath("sqrt(2) * 3")).toBe(true));
});

describe("qalc's answers (libqalculate installed)", () => {
  test("a real answer", () => expect(qalcAnswer("sqrt(2)", "1.414213562\n")).toBe("1.414213562"));
  test("= prefix", () => expect(qalcAnswer("= 5 ft to cm", "152.4 cm")).toBe("152.4 cm"));
  test("a date loses its quotes", () => expect(qalcAnswer("today + 30 days", '"2026-12-12"')).toBe("2026-12-12"));
  test("the question re-spaced is no answer", () => expect(qalcAnswer("x+1", "x + 1")).toBe(""));
  test("1/0 re-spaced", () => expect(qalcAnswer("1/0", "1 / 0")).toBe(""));
  test("unit soup", () => expect(qalcAnswer("days until 2027-01-01", "3.36591269i yL\u00b7d\u00b7g\u00b2 \u2212 2")).toBe(""));
  test("an imaginary you asked for", () => expect(qalcAnswer("sqrt(-4)", "2i")).toBe("2i"));
  test("an error", () => expect(qalcAnswer("2+", "error: ...")).toBe(""));
  test("units you multiplied", () => expect(qalcAnswer("3 m * 2 m", "6 m\u00b2")).toBe("6 m\u00b2"));
});

describe("the tape", () => {
  test("newest first, at most MAX", () => {
    let t = [];
    for (let i = 0; i < MAX + 5; i++) t = push(t, { expr: i + " + 1", value: String(i + 1) });
    expect(t.length).toBe(MAX);
    expect(t[0].value).toBe(String(MAX + 5));
  });
  test("the same answer twice is one entry", () => {
    let t = push([], { expr: "2 + 2", value: "4" });
    t = push(t, { expr: "2 + 2", value: "4" });
    expect(t.length).toBe(1);
    t = push(t, { expr: "3 + 1", value: "4" });
    expect(t.length).toBe(2);
  });
  test("nothing pending or empty goes on it", () => {
    expect(push([], { expr: "1 usd", value: "…" })).toEqual([]);
    expect(push([], { expr: "x", value: " " })).toEqual([]);
    expect(push(null, null)).toEqual([]);
  });
  test("push never changes the tape it was given", () => {
    const t = [{ expr: "1", value: "1" }];
    push(t, { expr: "2", value: "2" });
    expect(t.length).toBe(1);
  });
  test("numbers from answers", () => {
    expect(numberOf("1,005")).toBe("1005");
    expect(numberOf("6.2137 miles")).toBe("6.2137");
    expect(numberOf("-12.5")).toBe("-12.5");
    expect(numberOf("2.5e+3")).toBe("2.5e+3");
    expect(numberOf("NaN")).toBe("");
    expect(last([])).toBe("");
  });
  test("ans and _ are the last answer", () => {
    const t = push([], { expr: "1000 + 5", value: "1,005" });
    expect(resolve("= ans * 2", t)).toBe("= 1005 * 2");
    expect(resolve("= _ / 5", t)).toBe("= 1005 / 5");
    expect(v(resolve("= ans * 2", t))).toBe("2,010");
    expect(resolve("= answer + 1", t)).toBe("= answer + 1");
    expect(resolve("= my_var + 1", t)).toBe("= my_var + 1");
    expect(resolve("= ANS+ans", t)).toBe("= 1005+1005");
  });
  test("a negative answer keeps its sign in brackets", () => {
    expect(resolve("= 10 - ans", push([], { expr: "1 - 4", value: "-3" }))).toBe("= 10 - (-3)");
  });
  test("with no tape, nothing changes", () => {
    expect(resolve("= ans + 1", [])).toBe("= ans + 1");
    expect(mentionsLast("= ans + 1")).toBe(true);
    expect(mentionsLast("= answer")).toBe(false);
  });
});
