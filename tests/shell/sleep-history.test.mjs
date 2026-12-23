import { describe, expect, test } from "bun:test";
import { costly, lastLine, news, parse } from "../../shell/services/sleepHistory.mjs";

const HEAD = "when\tmode\tseconds\ton_ac\tbattery_pct\tbattery_wh\tpct_per_hour\twatts\ts0ix_pct";
const row = (at, secs, ac, pct, ph) => [at, "deep", secs, ac, pct, "1.2", ph, "0.4", "-"].join("\t");
const file = (...rows) => parse([HEAD, ...rows].join("\n") + "\n");

describe("what a sleep cost", () => {
    test("the last one, in words", () => {
        expect(lastLine(file(row(1000, 25800, 0, "4.10", "0.57")))).toBe("7 h 10 min · used 4%");
        expect(lastLine(file(row(1000, 25800, 0, "0.40", "0.05")))).toBe("7 h 10 min · used under 1%");
        expect(lastLine(file(row(1000, 4827, 1, "-", "-")))).toBe("1 h 20 min · plugged in");
        expect(lastLine(file(row(1000, 11, 1, "-", "-")))).toBe("");
        expect(lastLine(parse(""))).toBe("");
        expect(lastLine(parse(HEAD + "\nbroken line\n"))).toBe("");
    });
    test("said only when it cost too much, just now, and not again for a week", () => {
        const bad = file(row(5000000, 21600, 0, "18.0", "3.00"));
        expect(news(bad, 0, 5000060)).toEqual({ at: 5000000, title: "Sleep used 18% of the battery", sub: "3% an hour, usually under 1%" });
        expect(news(bad, 5000000 - 86400, 5000060)).toBeNull();
        expect(news(bad, 0, 5000000 + 3600)).toBeNull();
        expect(news(file(row(5000000, 21600, 0, "4.0", "0.66")), 0, 5000060)).toBeNull();
    });
    test("a short nap or a plugged-in night is never costly", () => {
        expect(costly(file(row(1, 900, 0, "6.0", "24.0"))[0])).toBe(false);
        expect(costly(file(row(1, 30000, 1, "-", "-"))[0])).toBe(false);
    });
});
