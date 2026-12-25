// @ts-check

let sequence = 0;

/** @param {{principal:string, action:string, target:string, summary:string, confirmText:string, steps:any[], timeoutMs?:number}} input @param {number} [now] */
export function createRequest(input, now = Date.now()) {
    const timeout = Math.min(60000, Math.max(0, Number(input.timeoutMs === undefined ? 30000 : input.timeoutMs) || 0));
    const id = now.toString(36) + "-" + (++sequence).toString(36) + "-" + Math.random().toString(36).slice(2);
    return Object.assign({}, input, { id, expiresAt: now + timeout, status: "pending" });
}

/** The card for one button in another app. Only Kuu's own session may ask, and only with plain, short words.
 * @param {any} req */
export function pressTarget(req) {
    const step = req && req.principal === "agent:kuu-session" && Array.isArray(req.steps) && req.steps.length === 1 ? req.steps[0] : null;
    const plain = (/** @type {any} */ s, /** @type {number} */ max) => typeof s === "string" && s.trim() !== "" && s.length <= max && !/[\u0000-\u001f\u007f-\u009f\u00ad\u061c\u180e\u200b-\u200f\u2028-\u202e\u2060-\u206f\ue000-\uf8ff\ufeff\ufff9-\uffff]|\udb40[\udc00-\udfff]/.test(s);
    if (!step || !plain(step.label, 80) || !plain(step.app, 40)) return null;
    return { target: "Kuu", summary: `Press “${step.label}” in ${step.app}`, ref: "What the app does next can't be undone from here.", confirmText: "Is this the button you meant?" };
}

/** What a change on a private desktop puts on its card: every step, or nothing at all when one can't be shown.
 * @param {any} req */
export function changeTargets(req) {
    const targets = Array.isArray(req.targets) ? req.targets : [req.target];
    const shown = (/** @type {any} */ t) => !!t && ["target", "summary", "ref", "confirmText"].every(k => typeof t[k] === "string" && t[k].length <= 4096);
    return targets.length >= 1 && targets.length <= 12 && targets.every(shown) ? targets : null;
}

/** @param {() => number} [clock] */
export function createBroker(clock = Date.now) {
    /** @type {ReturnType<typeof createRequest>[]} */
    const requests = [];
    const reasons = new Map();
    let lastCheck = clock();

    function active() {
        return requests.find(r => r.status === "pending") || null;
    }

    /** @param {string} id @param {string} reason */
    function remove(id, reason) {
        const index = requests.findIndex(r => r.id === id);
        if (index < 0) return false;
        requests.splice(index, 1);
        if (reason) {
            if (reasons.size >= 16) reasons.delete(reasons.keys().next().value);
            reasons.set(id, reason);
        }
        return true;
    }

    function expire(now = clock()) {
        if (now < lastCheck) denyAll("timeout");
        lastCheck = now;
        for (const r of requests.slice()) if (now >= r.expiresAt) remove(r.id, "timeout");
    }

    /** @param {Parameters<typeof createRequest>[0]} input */
    function submit(input) {
        expire();
        if (requests.length >= 8) return { ok: false, error: "confirmation_queue_full" };
        const request = createRequest(input, clock());
        requests.push(request);
        return { ok: true, id: request.id };
    }

    /** @param {string} id */
    function approve(id) {
        expire();
        const r = active();
        if (!r || r.id !== id) return false;
        r.status = "approved";
        r.expiresAt = Math.max(r.expiresAt, clock() + 5000);
        return true;
    }

    /** @param {string} id @param {string} [reason] */
    function deny(id, reason = "denied") {
        expire();
        const r = active();
        return !!r && r.id === id && remove(id, reason);
    }

    /** @param {string} reason */
    function denyAll(reason) {
        for (const r of requests.slice()) remove(r.id, reason);
    }

    /** @param {string} id */
    function poll(id) {
        expire();
        const r = requests.find(r => r.id === id);
        return r ? { status: r.status } : { status: "denied", error: reasons.get(id) || "denied" };
    }

    /** @param {string} id */
    function consumeApproved(id) {
        expire();
        const r = requests.find(r => r.id === id && r.status === "approved");
        if (!r) return null;
        remove(id, "");
        return r;
    }

    /** @param {string} id */
    function withdraw(id) {
        return requests.some(r => r.id === id && r.principal === "agent:kuu-session") && remove(id, "changed");
    }

    return { submit, active, approve, deny, denyAll, expire, poll, consumeApproved, withdraw, size: () => requests.length };
}
