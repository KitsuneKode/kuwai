// @ts-check

let sequence = 0;

/** @param {{principal:string, action:string, target:string, summary:string, confirmText:string, steps:any[], timeoutMs?:number}} input @param {number} [now] */
export function createRequest(input, now = Date.now()) {
    const timeout = Math.min(60000, Math.max(0, Number(input.timeoutMs === undefined ? 30000 : input.timeoutMs) || 0));
    const id = now.toString(36) + "-" + (++sequence).toString(36) + "-" + Math.random().toString(36).slice(2);
    return Object.assign({}, input, { id, expiresAt: now + timeout, status: "pending" });
}

/** @param {() => number} [clock] */
export function createBroker(clock = Date.now) {
    /** @type {ReturnType<typeof createRequest>[]} */
    const requests = [];
    const reasons = new Map();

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

    function withdraw(id) {
        return requests.some(r => r.id === id && r.principal === "agent:kuu-session") && remove(id, "changed");
    }

    return { submit, active, approve, deny, denyAll, expire, poll, consumeApproved, withdraw, size: () => requests.length };
}
