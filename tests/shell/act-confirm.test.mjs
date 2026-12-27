import { expect, test } from "bun:test";
import { changeTargets, createRequest, createBroker, pressTarget } from "../../shell/services/actConfirm.mjs";
import { createRegistry } from "../../shell/services/controlsRegistry.mjs";

const request = { principal: "agent:demo", action: "ui.press", target: "Reset", summary: "press",
    confirmText: "Reset settings?", steps: [{ ref: "reset", action: "press" }] };

test("only the first of eight requests can be answered and approval can be spent once", () => {
    const broker = createBroker(() => 1);
    const ids = Array.from({ length: 8 }, () => broker.submit(request).id);
    expect(new Set(ids).size).toBe(8);
    expect(broker.submit(request).error).toBe("confirmation_queue_full");
    expect(broker.approve(ids[1])).toBe(false);
    expect(broker.deny(ids[1])).toBe(false);
    expect(broker.consumeApproved(ids[0])).toBeNull();
    expect(broker.approve(ids[0])).toBe(true);
    expect(broker.active().id).toBe(ids[1]);
    expect(broker.consumeApproved(ids[0]).steps).toEqual(request.steps);
    expect(broker.consumeApproved(ids[0])).toBeNull();
    expect(broker.deny(ids[1])).toBe(true);
    expect(broker.approve(ids[1])).toBe(false);
    expect(broker.poll(ids[1]).status).toBe("denied");
});

test("expiry applies to waiting and approved requests without a timer tick", () => {
    let now = 4;
    const broker = createBroker(() => now);
    const r = createRequest(request, now);
    expect(r.status).toBe("pending");
    expect(r.expiresAt).toBe(30004);
    expect(createRequest(Object.assign({}, request, { timeoutMs: 80000 }), now).expiresAt).toBe(60004);
    const a = broker.submit(request).id;
    const b = broker.submit(Object.assign({}, request, { timeoutMs: 10 })).id;
    now += 10;
    broker.expire(now);
    expect(broker.poll(b).error).toBe("timeout");
    expect(broker.approve(a)).toBe(true);
    now = r.expiresAt + 5000;
    expect(broker.consumeApproved(a)).toBeNull();
    expect(broker.size()).toBe(0);
});

test("approving near deadline grants a short execution grace window", () => {
    let now = 1000;
    const broker = createBroker(() => now);
    const id = broker.submit(request).id;
    now = 30900;
    expect(broker.approve(id)).toBe(true);
    now = 31500;
    expect(broker.consumeApproved(id)).not.toBeNull();
});

for (const reason of ["locked", "away", "shutdown"]) {
    test(reason + " revokes both queued and granted permissions", () => {
        const broker = createBroker();
        const ids = [broker.submit(request).id, broker.submit(request).id, broker.submit(request).id];
        broker.approve(ids[0]);
        broker.denyAll(reason);
        expect(broker.active()).toBeNull();
        for (const id of ids) {
            expect(broker.approve(id)).toBe(false);
            expect(broker.poll(id).error).toBe(reason);
            expect(broker.consumeApproved(id)).toBeNull();
        }
    });
}

test("preflight gates the whole batch, including later confirmations and external callers", () => {
    const reg = createRegistry();
    let hits = 0;
    const spec = { actions: ["press"], request: () => ++hits > 0 };
    reg.register(Object.assign({}, spec, { name: "A" }));
    reg.register(Object.assign({}, spec, { name: "B", confirm: "Reset?" }));
    const steps = ["a", "b"].map(ref => ({ ref, action: "press" }));
    expect(reg.act(steps, "person").confirm).toBe("Reset?");
    expect(reg.act(steps.slice(0, 1), "agent").error).toBe("needs_confirmation");
    expect(reg.act(steps, "ipc", { approved: "true" }).error).toBe("needs_confirmation");
    expect(reg.invoke("a", "press", null, "agent").code).toBe("needs_confirmation");
    expect(reg.act(Array(13).fill(steps[0]), "agent", { approved: true }).ok).toBe(false);
    expect(reg.act([], "agent", { approved: true }).ok).toBe(false);
    expect(hits).toBe(0);
    expect(reg.act(Array(12).fill(steps[0]), "agent", { approved: true }).done).toBe(12);
});

test("compact delta includes only changed public values, stops at refusal and never echoes secrets", () => {
    const reg = createRegistry();
    const state = { a: 0, b: 0, password: "old" };
    for (const key of Object.keys(state)) {
        reg.register({ name: key, secret: key === "password", value: () => state[key], actions: ["set"],
            request: v => { state[key] = v; return true; } });
    }
    reg.register({ name: "stop", actions: ["press"], request: () => false });
    const steps = [{ ref: "a", action: "set", value: 1 }, { ref: "b", action: "set", value: 0 },
        { ref: "password", action: "set", args: { value: "sensitive" } }, { ref: "stop", action: "press" },
        { ref: "a", action: "set", value: 2 }];
    const plan = reg.prepare(steps);
    expect(JSON.stringify(plan)).not.toContain("sensitive");
    const delta = reg.act(steps, "agent", { approved: true, targets: plan.targets });
    expect(delta.ok).toBe(false);
    expect(delta.error).toBe("cancelled");
    expect(delta.done).toBe(3);
    expect(delta.results).toHaveLength(3);
    expect(delta.changed).toEqual([{ ref: "a", value: 1 }]);
    expect(delta.etag).toBe(reg.snapshot().etag);
    expect(state.password).toBe("sensitive");
    expect(JSON.stringify(delta)).not.toContain("sensitive");
});

test("an approval cannot follow a replacement control or a protected surface", () => {
    const reg = createRegistry();
    let hits = 0;
    const spec = { name: "Reset", actions: ["press"], request: () => ++hits > 0 };
    const handle = reg.register(spec);
    const targets = reg.prepare(request.steps).targets;
    reg.unregister(handle);
    reg.register(spec);
    expect(reg.act(request.steps, "agent", { approved: true, targets }).error).toBe("changed");
    expect(reg.act(request.steps, "agent", { approved: true, blocked: () => true }).error).toBe("locked");
    for (const surface of ["lock", "shell-auth/login", "auth"]) {
        expect(reg.register(Object.assign({}, spec, { surface }))).toBeNull();
    }
    expect(hits).toBe(0);
});

test("one delta replaces six compact reads on a 40-switch panel", () => {
    const reg = createRegistry();
    const steps = [];
    for (let i = 0; i < 40; i++) {
        let value = false;
        reg.register({ panel: "settings", group: "bar", name: "Setting " + i, role: "switch",
            actions: ["toggle", "set"], value: () => value, request: v => { value = v; return true; } });
        if (i < 6) steps.push({ ref: "settings/bar/setting-" + i, action: "set", value: true });
    }
    const delta = reg.act(steps, "agent", { approved: true });
    expect(delta.done).toBe(6);
    expect(delta.changed).toHaveLength(6);
    expect(JSON.stringify(delta).length).toBeLessThan(0.2 * steps.length * JSON.stringify(reg.snapshot()).length);
});

test("a clock rollback cancels pending and approved requests", () => {
    let now = 20000;
    const broker = createBroker(() => now);
    const first = broker.submit(request).id;
    const next = broker.submit(request).id;
    now += 2000;
    expect(broker.approve(first)).toBe(true);
    now -= 1000;
    expect(broker.consumeApproved(first)).toBeNull();
    expect(broker.poll(next).error).toBe("timeout");
    expect(broker.approve(broker.submit(request).id)).toBe(true);
});

test("direction and line controls are visible in approval text, with the original value used on approval", () => {
    const reg = createRegistry();
    let written;
    const value = "visible\u202eabc\u2069\u2028next";
    reg.register({ name: "Edit\u202eabc", ref: "edit", actions: ["set"],
        confirm: "Apply\u2066?", request: v => { written = v; return true; } });
    const steps = [{ ref: "edit", action: "set", value }];
    const plan = reg.prepare(steps);
    expect(plan.ok).toBe(true);
    const [target] = plan.targets;
    expect(target.summary).toContain("\\u202eabc\\u2069\\u2028next");
    expect(target.target).toContain("\\u202e");
    expect(target.confirmText).toContain("\\u2066");
    expect(reg.act(steps, "agent", { approved: true, targets: plan.targets }).ok).toBe(true);
    expect(written).toBe(value);
});

test("an interruption withdraws only Kuu's request, including a just-approved one", () => {
    const broker = createBroker();
    const kuu = { ...request, principal: "agent:kuu-session", action: "ui.set" };
    const other = broker.submit(request).id;
    const queued = broker.submit(kuu).id;
    expect(broker.withdraw(other)).toBe(false);
    expect(broker.withdraw(queued)).toBe(true);
    expect(broker.poll(queued).error).toBe("changed");
    expect(broker.active().id).toBe(other);
    expect(broker.deny(other)).toBe(true);
    const first = broker.submit(kuu).id;
    expect(broker.approve(first)).toBe(true);
    expect(broker.withdraw(first)).toBe(true);
    expect(broker.consumeApproved(first)).toBeNull();
});

test("the card for a button in an app names the button and the app, and only Kuu's session can ask for it", () => {
    const ask = (over = {}, step = {}) => pressTarget({ principal: "agent:kuu-session", action: "app.press", steps: [{ label: "Run backup", app: "Backups", ...step }], ...over });
    expect(ask().summary).toBe("Press “Run backup” in Backups");
    expect(ask({ principal: "agent:claude" })).toBeNull();
    expect(ask({ steps: [] })).toBeNull();
    expect(ask({ steps: [{ label: "a", app: "b" }, { label: "c", app: "d" }] })).toBeNull();
    for (const label of ["", "  ", "x".repeat(81), "Cancel\nAllow", "Run\u202Epukcab", "Al\u200Blow", "Run\u{E0041}", 7]) expect(ask({}, { label })).toBeNull();
});

test("a change on a private desktop shows every step or is refused whole", () => {
    const step = { target: "Private desktop a1", summary: "Press", ref: "Save", confirmText: "Once." };
    expect(changeTargets({ target: step })).toEqual([step]);
    expect(changeTargets({ targets: [step, step] })).toHaveLength(2);
    expect(changeTargets({ target: step, targets: [step, { ...step, summary: 4 }] })).toBeNull();
    for (const targets of [[], Array(13).fill(step), [step, null], [{ ...step, ref: "x".repeat(4097) }]])
        expect(changeTargets({ targets })).toBeNull();
    expect(changeTargets({})).toBeNull();
});

import { functions } from "../helpers/qml.mjs";
test("focus never moves a review and a press cannot outlive a screen change", () => {
    const broker = createBroker();
    const id = broker.submit(request).id;
    const s = functions("shell/services/ActConfirm.qml", ["refresh", "answer", "changeScreen"], {
        broker, blocked:"", keyboard:false, prompt:null, expiry:{}, revision:0,
        Screens:{ focusedName:"R", place:n => n || "L" }
    });
    s.refresh();
    expect(s.prompt.screen).toBe("R");
    const press = s.revision;
    s.Screens.focusedName = "L";
    s.changeScreen();
    expect(s.prompt.screen).toBe("R");
    s.answer(id, true, press);
    expect(broker.active().id).toBe(id);
    s.Screens.place = () => "L";
    s.changeScreen();
    expect(s.prompt.screen).toBe("L");
    s.answer(id, true, s.revision);
    expect(broker.active()).toBeFalsy();
});

test("a pending review gets a new layer when its original output disappears", async () => {
    const shell = await Bun.file(new URL("../../shell/shell.qml", import.meta.url)).text();
    const layer = shell.slice(shell.indexOf("    Variants {", shell.indexOf("    IslandBar {}")), shell.indexOf("    Lock {"));
    expect(layer).toContain("Quickshell.screens.filter(s => s.name === ActConfirm.prompt.screen)");
    expect(layer).toContain("screen: modelData");
    expect(layer).toContain("if (ActConfirm.surface === confirmationWindow) ActConfirm.surface = null");
});
