// @ts-check

/** @typedef {"run" | "edit" | "read" | "net" | "open" | "ask"} AskKind */
/** @typedef {"asking" | "busy" | "approved" | "denied" | "expired" | "failed"} AskState */
/** @typedef {{kind: AskKind, icon: string, verb: string, target: string, risky: boolean}} Ask */
/** @typedef {{busy?: boolean, done?: string, why?: string}} Answer */

const RUN_TOOLS = /^(bash|shell|shell_command|exec_command|local_shell|command|run)$/i;
const EDIT_TOOLS = /^(edit|write|multiedit|notebookedit|apply_patch|write_file|edit_file)$/i;

const ICONS = { run: "terminal-window", edit: "pencil-simple", read: "file-text", net: "globe", open: "app-window", ask: "question" };
const VERBS = { run: "Run", edit: "Edit", read: "Read", net: "Fetch", open: "Open", ask: "Answer" };

const START = /(^|[;&|(⏎]\s*|\x60\s*)/;
const LEAD = /(?:[A-Za-z_]\w*=\S*\s+|(?:env|command|nohup|time|nice|ionice|setsid|exec|builtin|then|do|else)(?:\s+-\S+(?:\s+\d+)?)*\s+)*/;
const NAMED = new RegExp(START.source + LEAD.source + /["'\\]?(?:[\w.~\x2f-]*\x2f)?([\w.+-]+)["']?(?=$|[\s;&|)⏎])/.source, "g");
const GIT_OPTIONS = /\bgit(?:\s+(?:-C|-c|--git-dir|--work-tree)(?:=|\s+)\S+)+/g;
const AT = /(?:^|[;&|(⏎]\s*|\x60\s*|\b(?:sudo|doas|xargs)\s+)/;
const SHELLS = /(?:ba|z|da|fi|k)?sh/;
const RUNTIMES = /(?:python[\d.]*|node|bun|deno|perl|ruby|php)/;
/** @param {RegExp[]} body */
function cmd(...body) { return new RegExp(AT.source + body.map(b => b.source).join("")); }
const RISKY_COMMANDS = [
    cmd(/rm\s([^;&|⏎]*\s)?(-[a-zA-Z]*[rRf][a-zA-Z]*|--(recursive|force))(?![\w-])/),
    cmd(/(sudo|doas|pkexec|su)\b/),
    cmd(/(eval|crontab|chattr|passwd|visudo)\b/),
    cmd(SHELLS, /\s+(-\S+\s+)*-[a-z]*c\b/),
    cmd(RUNTIMES, /\s+(-\S+\s+)*(-[a-zA-Z]*[ceE]|--eval|--print|-p)\b/),
    new RegExp("\\|\\s*(" + SHELLS.source + "|" + RUNTIMES.source + ")(\\s+-s?)?\\s*($|[;&|)⏎])"),
    /\bgit\s+push\b[^;&|⏎]*\s(-[a-zA-Z]*[fd][a-zA-Z]*(?![\w-])|--force|--mirror|--delete|\+\S|:\S)/,
    /\bgit\s+reset\s+--hard\b/,
    /\bgit\s+clean\s+-[a-z]*f/,
    /\bgit\s+branch\s+-D\b/,
    /\bgit\s+stash\s+(drop|clear)\b/,
    /\bgit\s+checkout\s+--\s/,
    /\bgit\s+config\s+--(global|system)\b/,
    cmd(/dd\s+[^;&|]*\bof=/),
    cmd(/mkfs(\.\w+)?\b/),
    cmd(/(shred|wipefs|fdisk|parted)\b/),
    /\bch(mod|own)\s+-[a-z]*R/,
    />\s*\/dev\/(sd|nvme|hd|mmcblk)/,
    /\b(curl|wget)\b[^|]*\|\s*(sudo\s+)?(ba|z|da|fi)?sh\b/,
    /<\(\s*(curl|wget)\b/,
    /\b(drop|truncate)\s+(table|database|schema)\b/i,
    /\bdelete\s+from\s+\w+\s*;?\s*$/i,
    cmd(/(shutdown|reboot|poweroff|halt)\b/),
    /\bsystemctl\s+(--\S+\s+)*(stop|disable|mask|kill|enable|link|edit)\b/,
    cmd(/(kill|pkill|killall)\b/),
    /\bfind\b[^;&|]*\s-(delete|exec(dir)?\s+(\S*\/)?rm)\b/,
    /\b(npm|pnpm|yarn|bun|cargo)\s+publish\b/,
    /\bpacman\s+-R/,
    /\bdocker\s+(system|volume|image|container)\s+(prune|rm)\b/,
    /\brsync\b[^;&|]*\s--delete/,
    /:\(\)\s*\{/,
];
const RISKY_PATHS = [
    /(^|\/)\.(ssh|gnupg|aws|kube|docker|password-store|netrc|npmrc|pypirc|gitconfig|inputrc|mcp\.json|claude\.json)(\/|$)/,
    /(^|\/)\.(bashrc|bash_profile|bash_login|bash_logout|zshrc|zshenv|zprofile|zlogin|zlogout|profile|xprofile|pam_environment)(\/|$)/,
    /(^|\/)\.config\/(kuwai|systemd|autostart|environment\.d|fish|hypr|git|gh)(\/|$)/,
    /(^|\/)\.local\/(bin|share\/(applications|systemd|kuwai))(\/|$)/,
    /(^|\/)\.git\/(hooks|config)(\/|$)/,
    /(^|\/)\.claude\/(settings[^/]*\.json|hooks)(\/|$)/,
    /(^|\/)\.codex\/(config\.toml|hooks[^/]*)(\/|$)/,
    /(^|\/)\.(qwen|kiro|gemini|cursor|copilot|factory|kimi)\/(settings|hooks|mcp|config)[^/]*(\/|$)/,
    /(^|\/)\.config\/(devin|opencode)(\/|$)/,
    /(^|\/)\.local\/state\/kuwai(\/|$)/,
    /^\/(etc|usr|boot|bin|sbin|lib|lib64|var|opt|root)\//,
];
const WRITES_TO = />{1,2}\|?\s*["']?[^\s"';&|)]+|\btee\s+(?:-\S+\s+)*["']?[^\s"';&|)]+/g;
const HIDDEN = /[\u0000-\u0008\u000b\u000c\u000e-\u001f\u007f-\u009f\u00ad\u061c\u115f\u1160\u180e\u200b-\u200f\u202a-\u202e\u2060-\u2069\u2800\u3164\ufeff\uffa0\ufff9-\ufffb]|\udb40[\udc00-\udfff]/g;

/** @param {string} path */
function sensitive(path) {
    const out = [];
    for (const part of path.split("/")) {
        if (part === ".." && out.length > 1) out.pop();
        else if (part !== "." && (part !== "" || out.length === 0)) out.push(part);
    }
    const clean = out.join("/");
    return RISKY_PATHS.some(rx => rx.test(clean));
}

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
    if (kind === "run") {
        const named = t.replace(/\s*\n\s*/g, " ⏎ ").replace(NAMED, "$1$2").replace(GIT_OPTIONS, "git");
        return RISKY_COMMANDS.some(rx => rx.test(named)) || (t.match(WRITES_TO) || []).some(w => sensitive(w.replace(/^(>{1,2}\|?\s*|tee\s+(-\S+\s+)*)["']?/, "")));
    }
    if (kind === "edit") return sensitive(t);
    return false;
}

const EXACT = /** @type {Record<string, AskKind>} */ ({ command: "run", write: "edit", read: "read", network: "net" });

/**
 * `exact`: the words and the kind come from the agent's own request, so nothing in the words is taken for a label.
 * @param {{what?: unknown, tool?: unknown, kind?: unknown, prompt?: unknown, exact?: boolean}} src
 * @returns {Ask}
 */
export function parse(src) {
    const s = src || {};
    const raw = str(s.what || s.prompt).trim();
    const shown = raw.replace(HIDDEN, "\ufffd");
    const line = shown.replace(/\s*[\r\n\u2028\u2029]\s*/g, " ⏎ ").replace(/\s+/g, " ");
    if (s.exact) {
        const kind = EXACT[str(s.kind)] || "ask";
        const files = kind === "edit" ? raw.split("\n").map(f => f.replace(/^(new|delete|move to) (?=[~/])/, "")) : [raw];
        return { kind, icon: ICONS[kind], verb: VERBS[kind], target: line, risky: shown !== raw || kind === "ask" || files.some(f => risky(f, kind)) };
    }
    const what = line.replace(/^allow\s+(?=[A-Za-z_]+:\s)/i, "").replace(/^([A-Za-z_]+:\s.*)\?$/, "$1");
    const tool = str(s.tool).trim();
    const reqKind = str(s.kind).toLowerCase();
    let kind = /** @type {AskKind} */ ("ask");
    let target = what;
    const m = /^([A-Za-z_]+):\s+(.*)$/.exec(what);
    const runs = RUN_TOOLS.test(tool) || reqKind === "command";
    if (m && (!runs || RUN_TOOLS.test(m[1])) && (RUN_TOOLS.test(m[1]) || EDIT_TOOLS.test(m[1]) || /^(read|open|fetch)$/i.test(m[1]))) {
        target = m[2];
        kind = RUN_TOOLS.test(m[1]) ? "run" : EDIT_TOOLS.test(m[1]) ? "edit" : /^read$/i.test(m[1]) ? "read" : /^fetch$/i.test(m[1]) ? "net" : "open";
    } else if (runs) kind = "run";
    else if (EDIT_TOOLS.test(tool) || reqKind === "write" || reqKind === "file-change" || reqKind === "edit") kind = "edit";
    else if (reqKind === "read") kind = "read";
    else if (reqKind === "network") kind = "net";
    else if (reqKind === "launch") kind = "open";
    if (kind === "ask") target = target.replace(/ ⏎ /g, " ");
    return { kind, icon: ICONS[kind], verb: VERBS[kind], target, risky: shown !== raw || risky(target, kind) };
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
    const t = str(text).trim().toLowerCase();
    if (/^(allow|approve|accept|yes|confirm|ok|join|answer|install|update|restart now)\b/.test(t)) return "go";
    if (critical && index === 0) return "stop";
    return "plain";
}

/** The one action that carries the fill: the first yes, or none. @param {{text?: string}[]} actions @returns {number} */
export function yesAt(actions) { return Array.from(actions || []).findIndex(a => actionTone(str(a && a.text), 1, false) === "go"); }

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
