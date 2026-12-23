import { expect, test } from "bun:test";
import { readFileSync } from "node:fs";
import { POSES, at, path, plan, shape, tone, CONTACT_MS } from "../../shell/components/kuuBowl.mjs";
import { barred, command, cue, parse } from "../../shell/services/kuu.mjs";

const see = (event, more = {}) => cue({ event, line: "x", ...more });

test("colour means one thing: a decision, a checked success or a real failure", () => {
    for (const pose of ["rest", "listen", "think", "speak", "miss", "done"]) expect(tone(pose, false)).toBe("ink");
    expect([tone("ask"), tone("failed"), tone("done", true), tone("speak", true), tone("miss", true)]).toEqual(["orange", "red", "green", "ink", "ink"]);
});

test("the bowl arrives exactly at its pose, from wherever it was caught, and rests there", () => {
    for (const pose of Object.keys(POSES)) {
        const mid = at(plan(shape("listen"), "listen", "think"), 90).bowl;
        for (const way of [plan(mid, "think", pose), plan(mid, "think", pose, { still: true }), plan(mid, "think", pose, { ring: true })]) {
            const end = at(way, way.ms).bowl;
            end.forEach((n, i) => expect(n).toBeCloseTo(shape(pose)[i], 1));
            expect(at(way, way.ms).ring).toBe(0);
        }
        expect(plan(mid, "think", pose, { still: true, ring: true }).ms).toBe(0);
    }
    expect(at(plan(shape("think"), "think", "speak"), 0).bowl).toEqual(POSES.think);
});

test("the ring starts on contact, never before, and only for a checked success", () => {
    const way = plan(shape("think"), "think", "done", { ring: true });
    for (let ms = 0; ms < CONTACT_MS; ms += 10) expect(at(way, ms).ring).toBe(0);
    expect(at(way, CONTACT_MS + 20).ring).toBeGreaterThan(0);
    expect(plan(shape("think"), "think", "miss", { ring: true }).ms).toBe(100);
    expect(path(shape("listen"))).toBe("M -9 -6 C -9 4 -5.8500000000000005 7 0 7 S 9 4 9 -6");
});

test("each thing Kuu says has one look, and noise changes nothing", () => {
    expect(see("receipt", { outcome: "did" })).toMatchObject({ pose: "done", verified: true, ring: false });
    expect(see("receipt", { outcome: "did", ceremony: true }).ring).toBe(true);
    expect(see("receipt", { outcome: "failed" })).toMatchObject({ pose: "failed", verified: false });
    expect(see("reply", { outcome: "miss" }).pose).toBe("miss");
    expect(see("reply", { outcome: "not" }).pose).toBe("rest");
    expect(see("reply", { outcome: "tell", speak: false }).pose).toBe("done");
    expect(see("reply", { outcome: "tell", speak: true }).pose).toBe("speak");
    expect(see("ask", { ask: "k1q1", options: ["a", "b"] })).toMatchObject({ pose: "ask", ask: "k1q1", options: ["a", "b"] });
    expect(see("approval").pose).toBe("ask");
    expect(see("listening")).toBeNull();
    for (const e of ["heard", "silence", "partial", "made-up"]) expect(see(e)).toBeUndefined();
});

test("only a line of Kuu's own shape is read", () => {
    for (const bad of ["", "{", "[]", "7", "null", '{"line":"x"}', '{"event":7}', "x".repeat(20000)]) expect(parse(bad)).toBeNull();
    expect(parse('{"event":"reply","line":7}').line).toBe("");
});

test("Kuu runs under the shell, dies with it, and has a microphone only when it was switched on to listen", () => {
    const run = (mic, voice) => command({ bin: "/b", mic, voice }).join(" ");
    expect(run(true, false)).toContain("setpriv --pdeathsig TERM --");
    expect(run(true, false)).toContain("--duplex --quiet");
    expect(run(false, false)).not.toContain("--duplex");
    expect(run(false, true)).toContain("--idle 45");
    expect([barred({ locked: true, away: true, sharing: true }), barred({ sharing: true }), barred({})]).toEqual(["locked", "sharing", ""]);
    const service = readFileSync(new URL("../../shell/services/KuuLive.qml", import.meta.url), "utf8");
    expect(service).toContain("onBarredChanged: if (barred) stop()");
    expect(service).not.toMatch(/running:\s*true/);
});
