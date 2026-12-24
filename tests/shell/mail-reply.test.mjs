import { expect, test } from "bun:test";
import { everyone, peopleLine, promisesFile, wire } from "../../shell/services/mailReply.mjs";

const mark = "0123456789abcdef0123";
const hint = (names, more = {}) => JSON.stringify({ mark, names, count: names.length, ...more });

test("two or more people make a reply to all", () => {
    expect(everyone(hint(["Ana", "Ben"])).names).toEqual(["Ana", "Ben"]);
    for (const bad of ["", null, "{", hint(["Ana"]), hint([]), JSON.stringify({ names: ["a", "b"] }), JSON.stringify({ mark: "x", names: ["a", "b"] })])
        expect(everyone(bad)).toBe(null);
    expect(everyone(hint(["Ana\nBcc: x", "Ben"])).names[0]).toBe("Ana Bcc: x");
});

test("the names are said, and the rest is counted", () => {
    const say = (n, hidden = false, more) => peopleLine(everyone(hint(n, more)), hidden);
    expect(say(["Ana", "Ben"])).toBe("Ana and Ben");
    expect(say(["Ana", "Ben", "Cy", "Di"])).toBe("Ana, Ben, Cy and Di");
    expect(say(["Ana", "Ben", "Cy", "Di", "Eve"])).toBe("Ana, Ben, Cy and 2 more");
    expect(say(["Ana", "Ben", "Cy"], false, { count: 60 })).toBe("Ana, Ben, Cy and 57 more");
    expect(say(["Ana", "Ben", "Cy"], true)).toBe("3 people");
    expect(peopleLine(null, false)).toBe("");
});

test("only a reply to all carries the mark", () => {
    expect(wire(null, "Hi")).toBe("Hi");
    expect(wire(everyone(hint(["Ana", "Ben"])), "Hi\nthere")).toBe(mark + "\nHi\nthere");
});

test("a reply that promises a file is noticed", () => {
    for (const t of ["I've attached the plan.", "Attached.", "Please see the file attached", "See the attachment", "Please find enclosed our offer", "Attaching the photos now",
        "Im Anhang die Rechnung", "Anbei der Plan", "Vous trouverez ci-joint le devis", "Te mando el plan adjunto", "Segue em anexo", "In allegato la fattura"])
        expect([t, promisesFile(t)]).toEqual([t, true]);
});

test("a reply about someone else's file, or none, is not", () => {
    for (const t of ["", "Sounds good, thanks.", "Thanks for the attachment", "Your attachment didn't open", "The file you attached is empty", "You attached the wrong one",
        "I have not attached anything", "There is no attachment", "I can't attach it from here", "ok\n> I've attached the plan", "Detached house"])
        expect([t, promisesFile(t)]).toEqual([t, false]);
});
