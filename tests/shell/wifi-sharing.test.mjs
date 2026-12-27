import { expect, test } from "bun:test";
import { functions } from "../helpers/qml.mjs";

const network = { ssid: 'Cafe ; $(echo test) "🎋"', hotspot: "busy", canShare: true };
const png = "iVBORw0KGgoAAAANSUhEUgAAAAEAAAAB";
const answer = { ...network, ok: true, png };
function panel(overrides = {}) {
    const scope = {
        info: network, worker: { running: false }, Paths: { bin: "/bin" },
        blocked: false, live: true, visible: true, pending: "", received: false, refreshNeeded: false,
        busy: false, png: "", error: "", prompt: "", active: false, showing: false,
        ...overrides,
    };
    return functions("shell/modules/notifications/WifiSharing.qml",
        ["clearPrivate", "run", "accept", "finished"], scope);
}

test("status cannot retain a code or credential and QR needs an explicit action", () => {
    const ui = panel();
    ui.run("status");
    expect(ui.worker.command).toEqual(["setpriv", "--pdeathsig", "KILL", "--", "/bin/kuwai-wifi-share", "status"]);
    ui.accept({ ...answer, password: "fixture" });
    expect(ui.png).toBe("");
    expect(ui.info).not.toHaveProperty("password");
    expect(ui.info).not.toHaveProperty("png");
    ui.finished();
    ui.worker.running = false;
    ui.run("qr");
    expect(ui.worker.command).toEqual(["setpriv", "--pdeathsig", "KILL", "--", "/bin/kuwai-wifi-share", "qr", network.ssid]);
    ui.accept(answer);
    expect(ui.png).toBe(png);
    ui.clearPrivate();
    expect(ui.png).toBe("");
    ui.accept(answer);
    expect(ui.png).toBe("");
});

test("private, closed and stale requests never reveal a late response", () => {
    for (const state of [{ blocked: true }, { live: false }, { visible: false }]) {
        const ui = panel(state);
        ui.run("qr");
        expect(ui.worker.running).toBe(false);
        const pending = panel();
        pending.run("qr");
        Object.assign(pending, state);
        pending.accept(answer);
        expect(pending.png).toBe("");
    }
    for (const result of [{ ssid: "other" }, { hotspot: "active" }, { png: "file:///tmp/test" }, { ok: false, code: "secret" }]) {
        const ui = panel();
        ui.run("qr");
        ui.accept({ ...answer, ...result });
        expect(ui.png).toBe("");
        expect(ui.error).toBeTruthy();
    }
});

test("only confirmed actions in a compatible state reach NetworkManager", () => {
    for (const action of ["start", "stop", "invalid"]) {
        for (const state of [{}, { prompt: action }, { prompt: action, live: false }]) {
            const ui = panel(state);
            ui.run(action);
            expect(ui.worker.running).toBe(false);
        }
    }
    for (const [action, hotspot] of [["start", "ready"], ["stop", "active"]]) {
        const ui = panel({ info: { hotspot }, active: hotspot === "active", prompt: action });
        ui.run(action);
        expect(ui.worker.command).toEqual(["setpriv", "--pdeathsig", "KILL", "--", "/bin/kuwai-wifi-share", action]);
        expect(ui.prompt).toBe("");
        ui.run("status");
        expect(ui.pending).toBe(action);
        ui.finished();
        expect(ui.error).toBe("backend");
    }
});

test("only a personal network gets the password field and saved enterprise still connects", () => {
    let calls = 0, edits = 0;
    const network = { name: "Campus", security: 2, known: false, connect() { calls++; } };
    const ui = functions("shell/modules/notifications/WifiList.qml", ["secured", "personal", "join"], {
        signIn: null, advanced() { edits++; }, WifiSecurityType: { Wpa2Eap: 2, WpaEap: 4, Wpa2Psk: 3, Sae: 1, WpaPsk: 5, Owe: 9, Open: 10 }, asking: null, failed: {},
    });
    ui.join(network);
    expect(ui.asking).toBeNull();
    expect(ui.signIn).toEqual({ network: "Campus" });
    ui.signIn = null;
    ui.join({ ...network, security: 4 });
    expect(ui.signIn).toEqual({ network: "Campus" });
    for (const security of [0, 6, 7, 8, 11]) ui.join({ ...network, security });
    expect(edits).toBe(5);
    expect(calls).toBe(0);
    ui.join({ ...network, known: true });
    ui.join({ ...network, security: 10 });
    expect(calls).toBe(2);
    ui.join({ ...network, security: 3 });
    expect(ui.asking?.name).toBe("Campus");
});
