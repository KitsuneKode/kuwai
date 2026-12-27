pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import qs.config
import "actConfirm.mjs" as Confirm

Singleton {
    id: root
    readonly property var broker: Confirm.createBroker()
    readonly property string blocked: Saver.locked ? "locked" : Saver.sessionAway || Island.authShowing ? "away" : Notifs.sharing ? "privacy_sharing" : ""
    property var prompt: null
    property var surface: null
    property bool keyboard: false
    property int revision: 0
    function changeScreen() {
        if (!prompt) return;
        revision++;
        keyboard = false;
        const screen = Screens.place(prompt.screen);
        if (screen !== prompt.screen) prompt = Object.assign({}, prompt, { screen });
    }
    Connections {
        target: Screens
        function onFocusedNameChanged() { root.changeScreen(); }
        function onUsableChanged() { root.changeScreen(); }
    }

    function refresh() {
        if (blocked) broker.denyAll(blocked);
        broker.expire();
        const next = broker.active();
        if (!next || !prompt || next.id !== prompt.id) {
            keyboard = false;
            revision++;
            prompt = next ? { screen: Screens.focusedName, id: next.id, principal: next.principal, targets: next.targets } : null;
        }
        expiry.running = broker.size() > 0;
    }

    onBlockedChanged: if (blocked && broker) { broker.denyAll(blocked); keyboard = false; prompt = null; }
    Component.onDestruction: broker.denyAll("shutdown")
    Timer { id: expiry; interval: Theme.stepMs; repeat: true; onTriggered: root.refresh() }

    function answer(id, allow, press) {
        if (!blocked && prompt && prompt.screen && prompt.id === id && press === revision) {
            if (allow) broker.approve(id);
            else broker.deny(id);
        }
        refresh();
    }

    function submit(raw) {
        if (blocked) return { ok: false, error: blocked };
        if (raw.length > 32768) return { ok: false, error: "bad_args" };
        let req;
        try { req = JSON.parse(raw); } catch (e) { return { ok: false, error: "bad_args" }; }
        if (!req || typeof req.principal !== "string" || !/^agent:[a-z0-9][a-z0-9_.-]{0,31}$/.test(req.principal))
            return { ok: false, error: "bad_principal" };
        if (req.action === "app.press") {
            const press = Confirm.pressTarget(req);
            if (!press) return { ok: false, error: "bad_args" };
            const asked = broker.submit({ principal: req.principal, action: req.action, steps: req.steps,
                targets: [press], target: press.target, summary: press.summary, confirmText: press.confirmText });
            refresh();
            return asked;
        }
        if (req.action === "desktop.change") {
            const targets = Confirm.changeTargets(req);
            if (!targets || typeof req.binding !== "string" || !/^[0-9a-f]{16}$/.test(req.binding))
                return { ok: false, error: "bad_args" };
            const result = broker.submit({ principal: req.principal, action: req.action, steps: [], targets: targets,
                binding: req.binding, target: targets[0].target, summary: targets[0].summary, confirmText: targets[0].confirmText });
            refresh();
            return result;
        }
        if (["ui.set", "ui.press", "ui.act"].indexOf(req.action) < 0)
            return { ok: false, error: "bad_args" };
        const plan = Controls.prepare(req.steps);
        if (!plan.ok) return plan;
        const first = plan.targets[0];
        const result = broker.submit({ principal: req.principal, action: req.action, steps: req.steps,
            targets: plan.targets, target: first.target, summary: first.summary, confirmText: first.confirmText });
        refresh();
        return result;
    }

    function execute(id) {
        refresh();
        if (blocked) return { ok: false, error: blocked };
        const req = broker.consumeApproved(id);
        if (!req) return { ok: false, error: "denied" };
        if (req.action === "app.press") return { ok: true };
        if (req.action === "desktop.change") return { ok: true, binding: req.binding };
        return Controls.act(req.steps, "agent", { approved: true, targets: req.targets });
    }

    IpcHandler {
        target: "actConfirm"
        function submit(raw: string): string { return JSON.stringify(root.submit(raw)); }
        function withdraw(id: string): bool {
            const removed = root.broker.withdraw(id);
            root.refresh();
            return removed;
        }
        function poll(id: string): string { return JSON.stringify(root.broker.poll(id)); }
        function execute(id: string): string { return JSON.stringify(root.execute(id)); }
    }
}
