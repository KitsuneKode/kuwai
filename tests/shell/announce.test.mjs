import { describe, expect, test } from "bun:test";
import { GAP_MS, LONGEST, NAG_MS, REPEAT_MS, allowed, due, drop, firstIn, fresh, plain, push, readable, results, sentence, split, take } from "../../shell/services/announce.mjs";

const said = (state, now) => {
    const out = [];
    for (let t = now; state.waiting.length && t < now + 5000; t += 10) {
        const got = take(state, t);
        state = got.state;
        if (got.text) out.push([t - now, got.text]);
    }
    return { state, out };
};

describe("one voice for the whole shell", () => {
    test("arrowing fast through a list says only where you stopped", () => {
        let s = fresh();
        for (const [i, text] of ["kitty, 1 of 3", "Files, 2 of 3", "Notes, 3 of 3"].entries()) s = push(s, i * 5, { text, key: "launcher", wait: 40 });
        expect(said(s, 10).out.map(x => x[1])).toEqual(["Notes, 3 of 3"]);
    });
    test("two different things are both said, far enough apart that Orca keeps both", () => {
        const s = push(push(fresh(), 0, { text: "Wi-Fi off", key: "a" }), 0, { text: "Battery at 10%", key: "b" });
        const { out } = said(s, 0);
        expect(out.map(x => x[1])).toEqual(["Wi-Fi off", "Battery at 10%"]);
        expect(out[1][0] - out[0][0]).toBeGreaterThanOrEqual(GAP_MS);
        expect(GAP_MS).toBeGreaterThan(100);
    });
    test("the same thing is not said twice, but is again later or after something else", () => {
        const first = said(push(fresh(), 0, { text: "3 results", key: "s" }), 0).state;
        expect(push(first, 300, { text: "3 results", key: "s" }).waiting).toEqual([]);
        expect(push(first, REPEAT_MS + 1, { text: "3 results", key: "s" }).waiting.length).toBe(1);
        const other = said(push(first, 300, { text: "2 results", key: "s" }), 300).state;
        expect(push(other, 700, { text: "3 results", key: "s" }).waiting.length).toBe(1);
    });
    test("going back to what was just said takes the unsaid news away", () => {
        const first = said(push(fresh(), 0, { text: "On", key: "k" }), 0).state;
        const gone = push(push(first, 100, { text: "Off", key: "k", wait: 300 }), 200, { text: "On", key: "k" });
        expect(gone.waiting).toEqual([]);
    });
    test("nothing left to say cancels what was waiting", () => {
        expect(push(push(fresh(), 0, { text: "No results", key: "k", wait: 200 }), 50, { text: "", key: "k" }).waiting).toEqual([]);
    });
    test("the timer sleeps until the next thing and stops when there is none", () => {
        expect(due(fresh(), 0)).toBe(-1);
        expect(due(push(fresh(), 0, { text: "a", key: "k", wait: 250 }), 0)).toBe(250);
    });
    test("behind the lock only the lock screen speaks", () => {
        expect(allowed({ text: "Mail: hello" }, true)).toBe(false);
        expect(allowed({ text: "Wrong password", lock: true }, true)).toBe(true);
        expect(drop(push(fresh(), 0, { text: "Mail: hello", key: "n" })).waiting).toEqual([]);
    });
});

describe("words", () => {
    test("no markup, no icon characters, no direction tricks, one line", () => {
        expect(plain("<b>Mail</b>\n\u{f0026} \ue0b0hi\u202e there")).toBe("Mail hi there");
        expect(plain("a\n\nb\u202ec\ue0b0")).toBe("a b c");
        expect(plain(null)).toBe("");
        expect(plain("x".repeat(900)).length).toBe(LONGEST);
    });
    test("counts", () => {
        expect(results(0)).toBe("No results");
        expect(results(1)).toBe("1 result");
        expect(results(4, "copied item")).toBe("4 copied items");
    });
    test("parts become sentences", () => {
        expect(sentence(["Mail", "Ann", "", "Are you there?"])).toBe("Mail. Ann. Are you there?");
    });
});

test("a long answer is read in whole sentences, in order, without markup", () => {
    const text = readable("## Title\n\n- **One** `x`\n- [two](https://e.x/y)\n\n```js\nlet a = 1;\n```\n| a | b |\n|---|---|\n| 1 | 2 |");
    expect(text).toBe("Title. One x. two. let a = 1; a, b. 1, 2.");
    const long = Array.from({ length: 40 }, (_, i) => "Sentence number " + i + " says something.").join(" ");
    const parts = split(long);
    expect(parts.length).toBeGreaterThan(2);
    for (const p of parts) expect(p.length).toBeLessThanOrEqual(LONGEST);
    expect(parts.join(" ")).toBe(long);
    expect(split("a".repeat(LONGEST * 20)).length).toBe(7);
});

test("coming back to a field says its row again, however soon", () => {
    const s = take(push(fresh(), 1000, { text: "Editor", key: "row" }), 1000).state;
    expect(push(s, 1200, { text: "Editor", key: "row" }).waiting).toEqual([]);
    expect(push(s, 1200, { text: "Editor", key: "row", again: true }).waiting.length).toBe(1);
});

test("only the named kind is dropped", () => {
    let s = push(push(fresh(), 0, { text: "a", key: "answer-1", wait: 50 }), 0, { text: "b", key: "toast", wait: 50 });
    expect(drop(s, "answer-").waiting.map(w => w.key)).toEqual(["toast"]);
    expect(drop(s).waiting).toEqual([]);
});

test("an alert that hovers around its limit is said once in five minutes, a worse one at once", () => {
    const told = {};
    expect(firstIn(told, "mem:warn", 1000)).toBe(true);
    expect(firstIn(told, "mem:warn", 9000)).toBe(false);
    expect(firstIn(told, "mem:crit", 9000)).toBe(true);
    expect(firstIn(told, "mem:warn", 1000 + NAG_MS)).toBe(true);
});

test("what waits to be said again is still said when the text settles on the same words", () => {
    let s = push(fresh(), 0, { key: "list", text: "1 notification" });
    s = take(s, 0).state;
    s = push(s, 500, { key: "list", text: "No notifications", wait: 200, again: true });
    s = push(s, 600, { key: "list", text: "1 notification", wait: 200 });
    expect(take(s, 900).text).toBe("1 notification");
});

test("reopening a speaking field keeps only the keys still eligible for deduplication", () => {
    let s = fresh();
    for (let i = 0; i < 1000; i++) {
        const now = i * GAP_MS;
        s = take(push(s, now, { text: "Results", key: "spoken-" + i }), now).state;
    }
    expect(Object.keys(s.said).length).toBe(Math.ceil(REPEAT_MS / GAP_MS));
    const recent = { text: "Results", key: "spoken-999" };
    expect(push(s, s.lastAt + REPEAT_MS - 1, recent).waiting).toEqual([]);
    expect(push(s, s.lastAt + REPEAT_MS, recent).waiting).toHaveLength(1);
    expect(push(s, s.lastAt + 1, { ...recent, key: "spoken-998" }).waiting).toEqual([]);
});
