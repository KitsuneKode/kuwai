// @ts-check

/** @typedef {"run" | "edit" | "read" | "net" | "open" | "ask"} AskKind */
/** @typedef {"asking" | "busy" | "approved" | "denied" | "expired" | "failed"} AskState */
/** @typedef {{kind: AskKind, icon: string, verb: string, target: string, risky: boolean}} Ask */
/** @typedef {{busy?: boolean, done?: string, why?: string}} Answer */

const RUN_TOOLS = /^(bash|shell|shell_command|exec_command|local_shell|command|run)$/i;
const EDIT_TOOLS = /^(edit|write|multiedit|notebookedit|apply_patch|write_file|edit_file)$/i;

const ICONS = { run: "terminal-window", edit: "pencil-simple", read: "file-text", net: "globe", open: "app-window", ask: "question" };
const VERBS = { run: "Run", edit: "Edit", read: "Read", net: "Fetch", open: "Open", ask: "Answer" };

const AT = String.raw`(?:^|[;&|(]\s*|\b(?:sudo|doas|xargs|exec|then|do)\s+)`;
/** @param {string} body */
function cmd(body) { return new RegExp(AT + body); }
const RISKY_COMMANDS = [
    cmd(String.raw`rm\s+(-[a-zA-Z]*[rRf][a-zA-Z]*\b|--(recursive|force)\b)`),
    cmd(String.raw`sudo\b`),
    cmd(String.raw`doas\b`),
    /\bgit\s+push\b[^;&|]*(\s-f\b|--force)/,
    /\bgit\s+reset\s+--hard\b/,
    /\bgit\s+clean\s+-[a-z]*f/,
    /\bgit\s+branch\s+-D\b/,
    /\bgit\s+checkout\s+--\s/,
    cmd(String.raw`dd\s+[^;&|]*\bof=`),
    cmd(String.raw`mkfs(\.\w+)?\b`),
    cmd(String.raw`(shred|wipefs|fdisk|parted)\b`),
    /\bch(mod|own)\s+-[a-z]*R/,
    />\s*\/dev\/(sd|nvme|hd|mmcblk)/,
    /\b(curl|wget)\b[^|]*\|\s*(sudo\s+)?(ba|z|da|fi)?sh\b/,
    /\b(drop|truncate)\s+(table|database|schema)\b/i,
    /\bdelete\s+from\s+\w+\s*;?\s*$/i,
    cmd(String.raw`(shutdown|reboot|poweroff|halt)\b`),
    /\bsystemctl\s+(stop|disable|mask|kill)\b/,
    cmd(String.raw`(kill|pkill|killall)\b`),
    /\bfind\b[^;&|]*\s-delete\b/,
    /\b(npm|pnpm|yarn|bun|cargo)\s+publish\b/,
    /\bpacman\s+-R/,
    /\brsync\b[^;&|]*\s--delete/,
    /:\(\)\s*\{/,
];
const RISKY_PATHS = /(^|\/)(\.ssh|\.gnupg|\.aws|\.config\/kuwai|\.bashrc|\.zshrc|\.profile)(\/|$)|^\/(etc|usr|boot|bin|sbin|lib|var)\//;

/** @param {unknown} v */
function str(v) { return typeof v === "string" ? v : v == null ? "" : String(v); }

/**
 * @param {string} text
 * @param {AskKind} kind
 * @returns {boolean}
 */
export function risky(text, kind) {
    const t = str(text).trim();
    if (!t) return false;
    if (kind === "run") return RISKY_COMMANDS.some(rx => rx.test(t));
    if (kind === "edit") return RISKY_PATHS.test(t.replace(/^~\//, "/home/~/"));
    return false;
}

/**
 * @param {{what?: unknown, tool?: unknown, kind?: unknown, prompt?: unknown}} src
 * @returns {Ask}
 */
export function parse(src) {
    const s = src || {};
    const what = str(s.what || s.prompt).replace(/\s+/g, " ").trim().replace(/^allow\s+(?=[A-Za-z_]+:\s)/i, "").replace(/^([A-Za-z_]+:\s.*)\?$/, "$1");
    const tool = str(s.tool).trim();
    const reqKind = str(s.kind).toLowerCase();
    let kind = /** @type {AskKind} */ ("ask");
    let target = what;
    const m = /^([A-Za-z_]+):\s+(.*)$/.exec(what);
    if (m && (RUN_TOOLS.test(m[1]) || EDIT_TOOLS.test(m[1]) || /^(read|open|fetch)$/i.test(m[1]))) {
        target = m[2];
        kind = RUN_TOOLS.test(m[1]) ? "run" : EDIT_TOOLS.test(m[1]) ? "edit" : /^read$/i.test(m[1]) ? "read" : /^fetch$/i.test(m[1]) ? "net" : "open";
    } else if (RUN_TOOLS.test(tool) || reqKind === "command") kind = "run";
    else if (EDIT_TOOLS.test(tool) || reqKind === "write" || reqKind === "file-change" || reqKind === "edit") kind = "edit";
    else if (reqKind === "read") kind = "read";
    else if (reqKind === "network") kind = "net";
    else if (reqKind === "launch") kind = "open";
    return { kind, icon: ICONS[kind], verb: VERBS[kind], target, risky: risky(target, kind) };
}

/**
 * @param {string} done
 * @returns {"" | "allow" | "deny"}
 */
export function decision(done) {
    const d = str(done);
    if (d === "allow" || d === "accept" || d === "acceptForSession") return "allow";
    if (d === "deny" || d === "decline") return "deny";
    return "";
}

/**
 * @param {{answer?: Answer | null, until?: number, now?: number}} p
 * @returns {AskState}
 */
export function stateOf(p) {
    const a = p.answer || null;
    if (a && a.busy) return "busy";
    const d = a ? decision(str(a.done)) : "";
    if (d === "allow") return "approved";
    if (d === "deny") return "denied";
    if (a && str(a.why)) return "failed";
    const until = Number(p.until) || 0;
    if (until > 0 && (Number(p.now) || 0) >= until) return "expired";
    return "asking";
}

/**
 * @param {AskState} state
 * @returns {"needs" | "done" | "denied" | "dim"}
 */
export function toneOf(state) {
    if (state === "approved") return "done";
    if (state === "denied") return "denied";
    if (state === "expired") return "dim";
    return "needs";
}

/**
 * @param {AskState} state
 * @returns {string}
 */
export function outcome(state) {
    return ({ approved: "Allowed", denied: "Denied", expired: "Expired", failed: "Not sent", busy: "", asking: "" })[state] || "";
}

/**
 * @param {AskState} state
 * @returns {string}
 */
export function outcomeIcon(state) {
    return ({ approved: "check", denied: "prohibit", expired: "clock", failed: "warning", busy: "", asking: "" })[state] || "";
}

/**
 * @param {string} reason
 * @returns {string}
 */
export function failure(reason) {
    return ({
        gone: "Already answered",
        changed: "It changed",
        closed: "The window closed",
        hook: "Couldn't reach it",
        scope: "Answer it in T3 Code",
        offline: "T3 Code isn't answering",
    })[str(reason)] || "Couldn't send";
}

/**
 * @param {number} until
 * @param {number} now
 * @returns {number}
 */
export function msLeft(until, now) {
    const u = Number(until) || 0;
    return u > 0 ? Math.max(0, u - (Number(now) || 0)) : -1;
}

/**
 * @param {{key: string, kind?: string, shift?: boolean, ctrl?: boolean, repeat?: boolean}} e
 * @param {boolean} isRisky
 * @returns {"allow" | "deny" | "hold" | "release" | ""}
 */
export function keyIntent(e, isRisky) {
    if (e.repeat) return "";
    const enter = e.key === "Enter" || e.key === "Return";
    if (enter && e.ctrl) {
        if (e.kind === "release") return isRisky ? "release" : "";
        return isRisky ? "hold" : "allow";
    }
    if (e.kind === "release") return "";
    if ((e.key === "Backspace" || e.key === "Delete") && e.ctrl) return "deny";
    return "";
}

/**
 * @param {string} text
 * @param {number} index
 * @param {boolean} critical
 * @returns {"go" | "stop" | "plain"}
 */
export function actionTone(text, index, critical) {
    if (critical && index === 0) return "stop";
    const t = str(text).trim().toLowerCase();
    if (/^(allow|approve|accept|yes|confirm|ok|join|answer|install|update|restart now)\b/.test(t)) return "go";
    return "plain";
}

const PIN_FP = /^[0-9a-f]{16}$/;

/** @param {{key?: string} | null | undefined} row @param {Array<{status?: string, kind?: string, source?: string, pid?: unknown, w?: unknown, prompt_fp?: unknown, prompt_cols?: unknown, prompt_changed?: unknown, prompt_jump?: unknown}> | null | undefined} events @returns {string} */
export function promptPin(row, events) {
    const key = str(row && row.key);
    if (!key || !Array.isArray(events)) return "";
    for (const e of events) {
        if (!e || e.status !== "unread" || e.kind !== "permission" || e.source === "tool") continue;
        if (e.prompt_changed || e.prompt_jump) continue;
        const pid = Number(e.pid);
        const wid = Number(e.w);
        if (!Number.isInteger(pid) || pid <= 0 || !Number.isInteger(wid) || wid <= 0) continue;
        if ("w" + pid + "." + wid !== key) continue;
        const fp = str(e.prompt_fp);
        const cols = Number(e.prompt_cols);
        if (PIN_FP.test(fp) && Number.isInteger(cols) && cols >= 1 && cols <= 9999) return fp + ":" + cols;
    }
    return "";
}
