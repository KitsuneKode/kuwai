import { test, expect } from "bun:test";
import * as D from "../../shell/services/drawGestures.mjs";

function trace(points) {
    const s = D.begin(0, 0);
    for (const [x, y] of points) D.add(s, x, y);
    return D.recognize(s);
}

test("dead zone, overshoot, cancellation, diagonals and extra turns refuse", () => {
    expect(trace([[8, -5], [22, -16]])).toBe("");
    expect(trace([[0, -80], [0, -12], [80, -8]])).toBe("cancel");
    expect(trace([[0, 80]])).toBe("D");
    for (const p of [[[80, 80]], [[90, 0], [80, 42]], [[90, 0], [50, 0]], [[0, 80], [90, 80], [90, 15]], [[0, 80], [18, 80]]])
        expect(D.strokes.some(d => d.code === trace(p))).toBe(false);
});

test("only reviewed palette entries bypass confirmation", () => {
    expect(D.action({aid:"SUPER+V", text:"Clipboard",drawInstant:true}).confirm).toBe(false);
    expect(D.action({aid:"SUPER+Q", text:"Close window"}).confirm).toBe(true);
    expect(D.action({aid:"SUPER+V", text:"Power off"}).confirm).toBe(true);
    expect(D.action({aid:"SUPER+V", text:"Clipboard", fixed:true})).toBeNull();
    expect(D.action({aid:"A')", text:"Delete"})).toBeNull();
    expect(D.choices([{aid:"SUPER+A", text:"Launcher", group:"Shell"}], "launcher")).toHaveLength(1);
});

test("seeded noisy strokes across lengths, origins and sample rates", () => {
    let seed = 39421, hit = 0, wrong = 0, max = 0, n = 0;
    function random() { seed = (Math.imul(seed, 1664525) + 1013904223) >>> 0; return seed / 4294967296; }
    for (let trial = 0; trial < 200; trial++) for (const {code} of D.strokes) {
        let x = random()*4000-2000, y = random()*2400-1200;
        const s = D.begin(x,y);
        for (const d of code) {
            const len = 52 + random()*240, count = Math.floor(4 + random()*100);
            const bend = (random()-0.5)*0.48*len;
            const dx = d === "L" ? -len : d === "R" ? len : bend;
            const dy = d === "U" ? -len : d === "D" ? len : bend;
            for (let i=1; i<=count; i++) {
                D.add(s,x+dx*i/count+random()*6-3,y+dy*i/count+random()*6-3);
                const start = performance.now();
                D.recognize(s);
                max = Math.max(max,performance.now()-start);
                n++;
            }
            x += dx; y += dy;
        }
        const got = D.recognize(s);
        if (got === code) hit++;
        else if (D.strokes.some(d=>d.code===got)) wrong++;
        expect(s.path.length).toBeLessThanOrEqual(128);
    }
    console.log({hit,wrong,n,max});
    expect(hit).toBeGreaterThanOrEqual(980);
    expect(wrong).toBeLessThan(5);
});

test("drawing starts disabled and the shell only loads the listener on opt-in", async () => {
    const schema = await Bun.file("shell/config/settings-schema.json").json();
    for (const key of ["drawGestures", "drawForward"])
        expect(schema.settings.find(s => s.key === key).default).toBe(false);
    expect(await Bun.file("shell/shell.qml").text()).toMatch(/LazyLoader\s*\{\s*active: Settings.loaded && Settings.drawGestures[^}]*DrawGestures \{\}/);
});
