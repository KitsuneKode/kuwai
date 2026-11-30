// @ts-check

/** @param {number} index @param {number} length */
export function clampIndex(index, length) {
    if (!length || length <= 0) return 0;
    const n = Math.trunc(index || 0);
    return ((n % length) + length) % length;
}

/** @param {number} index @param {number} delta @param {number} length */
export function stepIndex(index, delta, length) {
    if (!length || length <= 1) return 0;
    const cur = clampIndex(index, length);
    return (((cur + Math.trunc(delta || 0)) % length) + length) % length;
}

/** @param {string | undefined} agent @param {string | undefined} fallback */
export function shortAgent(agent, fallback) {
    const raw = String(agent || "").trim().toLowerCase();
    const map = /** @type {Record<string, string>} */ ({
        claude: "Claude",
        codex: "Codex",
        cursor: "Cursor",
        antigravity: "Agy",
        agy: "Agy",
        devin: "Devin",
        kiro: "Kiro",
        gemini: "Gemini",
        grok: "Grok",
        opencode: "OpenCode",
        kimi: "Kimi",
        qwen: "Qwen",
        t3: "T3"
    });
    if (map[raw]) return map[raw];
    if (raw) return raw.charAt(0).toUpperCase() + raw.slice(1, 10);
    return String(fallback || "Agent");
}

/** @param {number} sinceMs @param {number} nowMs */
export function formatWait(sinceMs, nowMs) {
    if (!sinceMs || !nowMs || sinceMs <= 0) return "";
    const diff = Math.max(0, nowMs - sinceMs);
    if (diff < 60000) return "just now";
    const mins = Math.floor(diff / 60000);
    if (mins < 60) return mins + "m";
    const h = Math.floor(mins / 60);
    const m = mins % 60;
    return m ? h + "h " + m + "m" : h + "h";
}

/** @param {string | undefined} s @param {number} max */
function trimText(s, max) {
    const clean = String(s || "").replace(/\s+/g, " ").trim();
    if (!clean) return "";
    return clean.length > max ? clean.slice(0, max - 1).trim() + "…" : clean;
}

/**
 * @param {{ agent?: string, word?: string, title?: string } | null | undefined} item
 */
export function agentPillText(item) {
    if (!item) return "Needs you";
    const name = shortAgent(item.agent, "");
    if (name) return name;
    return trimText(item.word || "Needs you", 12);
}

/**
 * @param {{ agent?: string, title?: string, word?: string, src?: string, t?: number } | null | undefined} item
 * @param {number} index
 * @param {number} total
 * @param {number} nowMs
 */
export function agentHoverDetail(item, index, total, nowMs) {
    if (!item) return "";
    const who = shortAgent(item.agent, "Agent");
    const task = trimText(item.title, 44);
    const waited = formatWait(Number(item.t || 0), nowMs);
    const head = [who, task && task.toLowerCase() !== who.toLowerCase() ? task : "", waited ? "waiting " + waited : ""].filter(Boolean).join(" · ");
    const pos = total > 1 ? (clampIndex(index, total) + 1) + "/" + total + " · " : "";
    const hint = total > 1
        ? pos + "swipe right: next · right-click: open"
        : "Click: open · right-click: agents";
    return head + "\n" + hint;
}

/**
 * @param {{ name?: string, account?: string, windowLabel?: string, tone?: string, label?: string, usedPct?: number, resetsAt?: number } | null | undefined} item
 * @param {number} index
 * @param {number} total
 * @param {number} nowMs
 */
export function usageHoverDetail(item, index, total, nowMs) {
    if (!item) return "";
    const who = String(item.name || "Usage") + (item.account && item.account.toLowerCase() !== String(item.name || "").toLowerCase() ? " (" + item.account + ")" : "");
    const win = String(item.windowLabel || "");
    const remain = item.resetsAt && item.resetsAt > nowMs ? "resets in " + String(item.label || "") : "";
    const state = item.tone === "near"
        ? [item.usedPct ? item.usedPct + "% used" : "approaching limit", remain].filter(Boolean).join(" · ")
        : (remain || "limit reached");
    const head = [who, win, state].filter(Boolean).join(" · ");
    const pos = total > 1 ? (clampIndex(index, total) + 1) + "/" + total + " · " : "";
    const hint = total > 1
        ? pos + "swipe right: next · right-click: Usage"
        : "Click: Usage · swipe up: hide";
    return head + "\n" + hint;
}

/** @param {number} lastAt @param {number} nowMs @param {number} intervalMs */
export function reminderDue(lastAt, nowMs, intervalMs) {
    if (!intervalMs || intervalMs <= 0) return false;
    return nowMs - (lastAt || 0) >= intervalMs;
}

const STATE_RANK = /** @type {Record<string, number>} */ ({
    needs: 0,
    error: 1,
    working: 2,
    done: 3
});

/**
 * @param {any} s
 * @returns {"needs" | "error" | "working" | "done" | ""}
 */
function sessionState(s) {
    if (!s) return "";
    const st = String(s.state || "");
    if (st === "needs" || s.needs) return "needs";
    if (st === "error" || s.failed) return "error";
    if (st === "working") return "working";
    if (st === "done") return "done";
    return "";
}

/**
 * @param {any[]} sessions
 * @param {number} [doneCount]
 */
export function agentStackSummary(sessions, doneCount) {
    const raw = Array.isArray(sessions) ? sessions : [];
    const items = [];
    for (const s of raw) {
        const st = sessionState(s);
        if (!st) continue;
        items.push({
            key: String(s.key || ""),
            agent: String(s.agent || "agent"),
            state: st,
            title: String(s.title || ""),
            word: String(s.word || ""),
            t: Number(s.t || 0),
            raw: s
        });
    }
    items.sort((a, b) => (STATE_RANK[a.state] - STATE_RANK[b.state]) || ((a.t || Infinity) - (b.t || Infinity)));
    const needs = items.filter(x => x.state === "needs").length;
    const error = items.filter(x => x.state === "error").length;
    const working = items.filter(x => x.state === "working").length;
    const doneItems = items.filter(x => x.state === "done").length;
    const extraDone = Math.max(0, Math.trunc(doneCount || 0) - doneItems);
    const done = doneItems + extraDone;
    const total = items.length + extraDone;
    const status = needs > 0 ? "needs" : error > 0 ? "error" : working > 0 ? "working" : done > 0 ? "done" : "";

    /** @type {{ agent: string, state: string, key: string }[]} */
    const avatars = [];
    /** @type {Record<string, boolean>} */
    const seen = {};
    for (const it of items) {
        const k = it.agent.toLowerCase();
        if (seen[k]) continue;
        seen[k] = true;
        avatars.push({ agent: it.agent, state: it.state, key: it.key });
        if (avatars.length >= 3) break;
    }
    if (avatars.length < 3) {
        for (const it of items) {
            if (avatars.some(a => a.key === it.key && it.key !== "")) continue;
            avatars.push({ agent: it.agent, state: it.state, key: it.key });
            if (avatars.length >= 3) break;
        }
    }
    if (avatars.length === 0 && extraDone > 0) {
        avatars.push({ agent: "agent", state: "done", key: "done:0" });
    }
    return { avatars, total, status, needs, error, working, done, items };
}

/**
 * @param {any[]} sessions
 * @param {number} nowMs
 * @param {number} [maxRows]
 */
export function agentFanRows(sessions, nowMs, maxRows) {
    const cap = Math.max(1, maxRows || 6);
    const sum = agentStackSummary(sessions, 0);
    const rows = sum.items.slice(0, cap).map(it => {
        const who = shortAgent(it.agent, "Agent");
        const rawTask = trimText(it.title, 26);
        const task = rawTask && rawTask.toLowerCase() !== who.toLowerCase() ? rawTask : "";
        const waited = it.state === "needs" ? formatWait(it.t, nowMs) : "";
        const stateLabel = it.state === "needs" ? (waited ? "Needs you · " + waited : "Needs you")
            : it.state === "error" ? "Failed"
            : it.state === "working" ? "Working"
            : "Done";
        return {
            key: it.key,
            agent: it.agent,
            who,
            task,
            state: it.state,
            stateLabel,
            raw: it.raw
        };
    });
    return { rows, more: Math.max(0, sum.items.length - cap) };
}
