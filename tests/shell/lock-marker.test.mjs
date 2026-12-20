import { describe, expect, test } from "bun:test";
import { functions } from "../helpers/qml.mjs";
import { finished, initial, next, request, started } from "../../shell/services/lockMarker.mjs";

test("a slow lock hint serializes unlock and only sends the latest state", () => {
    const hint = { running: false, sent: false, wanted: false };
    const lock = functions("shell/modules/lock/Lock.qml", ["lockedHint"], { hint, Quickshell: { env: () => "" } });
    lock.lockedHint(true);
    expect(hint.command.at(-1)).toBe("true");
    lock.lockedHint(false);
    expect(hint.command.at(-1)).toBe("true");
    hint.running = false;
    lock.lockedHint(hint.wanted);
    expect(hint.command.at(-1)).toBe("false");
    lock.lockedHint(true);
    lock.lockedHint(false);
    hint.running = false;
    lock.lockedHint(hint.wanted);
    expect(hint.running).toBe(false);
    lock.Quickshell.env = () => "sandbox";
    lock.lockedHint(true);
    expect(hint.running).toBe(false);
});

function writer() {
    let marker = initial();
    const files = [];
    let running = null;
    const flush = () => {
        const write = next(marker);
        if (!write) return;
        marker = started(marker, write);
        running = write;
    };
    return {
        ask(locked) { marker = request(marker, locked); flush(); },
        finish() {
            if (!running) return;
            files.push(running.locked ? "touch" : "rm");
            running = null;
            marker = finished(marker);
            flush();
        },
        drain() { while (running) this.finish(); },
        get files() { return files; },
        get flag() { return files.length ? files[files.length - 1] === "touch" : false; },
    };
}

describe("the lock flag follows the last lock or unlock", () => {
    test("an unlock while the lock's write still runs removes the flag", () => {
        const w = writer();
        w.ask(true);
        w.ask(false);
        w.drain();
        expect(w.flag).toBe(false);
        expect(w.files).toEqual(["touch", "rm"]);
    });

    test("a lock while the unlock's write still runs leaves the flag", () => {
        const w = writer();
        w.ask(true);
        w.drain();
        w.ask(false);
        w.ask(true);
        w.drain();
        expect(w.flag).toBe(true);
    });

    test("requests made during one write become one more write, the latest", () => {
        const w = writer();
        w.ask(true);
        w.ask(false);
        w.ask(true);
        w.ask(false);
        w.drain();
        expect(w.files).toEqual(["touch", "rm"]);
    });

    test("nothing is written when nothing was asked, and a finish without a write changes nothing", () => {
        const marker = initial();
        expect(next(marker)).toBe(null);
        expect(finished(marker)).toBe(marker);
    });
});
