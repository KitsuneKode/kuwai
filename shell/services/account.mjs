// @ts-check

export const NAME_MAX = 128;
export const MIN_LENGTH = 8;

/** @param {any} info */
export function displayName(info) {
    const i = info || {};
    return String(i.realName || "").trim() || String(i.user || "");
}

/** @param {string} name @param {string} user */
export function initials(name, user) {
    const words = String(name || "").trim().split(/\s+/).filter(w => w.replace(/[.,;:!?'"()\[\]{}\-_\/\\]/g, "") !== "");
    if (words.length >= 2) return (Array.from(words[0])[0] + Array.from(words[words.length - 1])[0]).toUpperCase();
    const one = words[0] || String(user || "");
    return (Array.from(one)[0] || "?").toUpperCase();
}

/** @param {string} name */
export function nameProblem(name) {
    const n = String(name || "");
    if (Array.from(n.trim()).length > NAME_MAX) return "Use " + NAME_MAX + " characters or fewer";
    if (/[:,]/.test(n)) return "A name can't have a colon or a comma";
    if (/[\u0000-\u001f\u007f]/.test(n)) return "A name can't have control characters";
    return "";
}

const COMMON = ["password", "passw0rd", "123456", "12345678", "123456789", "1234567890", "qwerty", "qwertyuiop", "letmein",
    "welcome", "iloveyou", "admin", "monkey", "dragon", "football", "baseball", "sunshine", "princess", "trustno1",
    "abc123", "000000", "111111", "superman", "shadow", "master", "linux", "archlinux", "hyprland", "kuwai", "changeme"];
const ROWS = ["abcdefghijklmnopqrstuvwxyz", "qwertyuiopasdfghjklzxcvbnm", "01234567890", "1qaz2wsx3edc4rfv"];

/** @param {string} s */
function unleet(s) {
    return s.toLowerCase().replace(/[@4]/g, "a").replace(/3/g, "e").replace(/[1!|]/g, "i").replace(/0/g, "o")
        .replace(/[$5]/g, "s").replace(/7/g, "t");
}

/** @param {string} s */
function predictable(s) {
    const l = s.toLowerCase();
    if (/^(.)\1+$/.test(l)) return true;
    if (/^(.{1,3})\1+$/.test(l)) return true;
    return ROWS.some(r => r.includes(l) || r.split("").reverse().join("").includes(l));
}

/** @param {string} s */
function pool(s) {
    let n = 0;
    if (/[a-z]/.test(s)) n += 26;
    if (/[A-Z]/.test(s)) n += 26;
    if (/[0-9]/.test(s)) n += 10;
    if (/[^A-Za-z0-9\s]/.test(s)) n += 33;
    if (/\s/.test(s)) n += 1;
    if (/[^\x00-\x7f]/.test(s)) n += 60;
    return Math.max(n, 1);
}

/**
 * How hard the new password is to guess, said plainly. `score` 0 is refused
 * here (PAM may refuse more); 1 weak, 2 fair, 3 good, 4 strong.
 * @param {string} pw
 * @param {{ user?: string, name?: string, current?: string }} [ctx]
 */
export function strength(pw, ctx) {
    const c = ctx || {};
    const p = String(pw || "");
    const chars = Array.from(p);
    if (!chars.length) return { score: -1, label: "", hint: "", ok: false };
    if (c.current && p === c.current) return { score: 0, label: "Same", hint: "That's your current password", ok: false };
    if (chars.length < MIN_LENGTH) return { score: 0, label: "Too short", hint: "Use at least " + MIN_LENGTH + " characters", ok: false };
    const low = p.toLowerCase();
    const flat = unleet(p).replace(/[^a-z0-9]/g, "");
    const mine = [c.user || ""].concat(String(c.name || "").split(/\s+/)).map(w => unleet(w).replace(/[^a-z0-9]/g, "")).filter(w => w.length >= 3);
    if (mine.some(w => flat.includes(w))) return { score: 0, label: "Too personal", hint: "Leave out your name", ok: false };
    const stem = unleet(low.replace(/[\d\W_]+$/, "").replace(/^[\d\W_]+/, "")).replace(/[^a-z0-9]/g, "");
    if (COMMON.some(w => flat === w || stem === w || low === w)) return { score: 0, label: "Too common", hint: "Everyone tries this one first", ok: false };
    if (predictable(p)) return { score: 0, label: "Too predictable", hint: "Avoid runs and repeats like abcd or 1111", ok: false };
    const unique = new Set(chars).size;
    const bits = chars.length * Math.log2(pool(p)) * Math.min(1, 0.5 + unique / chars.length / 2);
    const words = p.trim().split(/[\s\-_.]+/).filter(w => w.length >= 3).length;
    const boost = words >= 4 ? 18 : words === 3 ? 8 : 0;
    const b = bits + boost;
    if (b < 40) return { score: 1, label: "Weak", hint: "Longer is stronger: try three or four unrelated words", ok: true };
    if (b < 55) return { score: 2, label: "Fair", hint: "A few more characters would make it much harder to guess", ok: true };
    if (b < 75) return { score: 3, label: "Good", hint: "", ok: true };
    return { score: 4, label: "Strong", hint: "", ok: true };
}

/**
 * What the form says before it can be sent, and whether it can.
 * @param {{ current: string, next: string, confirm: string, user?: string, name?: string }} f
 */
export function form(f) {
    const s = strength(f.next, { user: f.user, name: f.name, current: f.current });
    const mismatch = f.confirm !== "" && f.next !== f.confirm;
    return {
        strength: s,
        mismatch: mismatch,
        confirmHint: mismatch ? "The passwords don't match" : "",
        canSend: f.current !== "" && s.ok && f.confirm !== "" && !mismatch,
    };
}

/** @param {string} text */
export function pamReason(text) {
    const t = String(text || "");
    if (!t) return "This computer didn't accept that password";
    if (/shorter than|too short|longer password|minimum length/i.test(t)) return "Too short for this computer's rules";
    if (/too similar|same as the old|not been changed|unchanged|palindrome|case changes only|rotated/i.test(t)) return "Too close to your current password";
    if (/dictionary|simplistic|too simple|systematic|too easy|based on/i.test(t)) return "Too easy to guess for this computer's rules";
    if (/character classes|fewer than \d+ (digits|uppercase|lowercase|non-alphanumeric)|monotonic|same character/i.test(t)) return "Use more kinds of characters";
    if (/recently used|history|already (been )?used|been already used/i.test(t)) return "You've used this password before";
    if (/wait longer|too soon/i.test(t)) return "It was changed too recently to change again yet";
    if (/user name|username|gecos/i.test(t)) return "Leave out your name";
    return "This computer didn't accept that password";
}

/** @param {string} k */
export function keyringLine(k) {
    switch (k) {
    case "changed": return { text: "Your login keyring opens with the new password too.", tone: "ok" };
    case "pam": return { text: "Your login keyring followed the new password.", tone: "ok" };
    case "kept": return { text: "Your login keyring still opens with the old password: apps that keep saved passwords will ask for it once. Change it in Passwords and Keys.", tone: "warn" };
    case "unavailable": return { text: "Your login keyring wasn't open, so it keeps the old password: it will ask for it once.", tone: "warn" };
    default: return { text: "", tone: "" };
    }
}

/**
 * The helper's answer as the form shows it.
 * @param {any} r
 */
export function outcome(r) {
    const res = r && r.result;
    if (res === "ok") return { state: "done", title: "Password changed", detail: "Use it the next time you log in or unlock.", keyring: keyringLine(r.keyring || "") };
    if (res === "wrong") return { state: "wrong", title: "That's not your current password", detail: "", keyring: keyringLine("") };
    if (res === "same") return { state: "weak", title: "That's your current password", detail: "", keyring: keyringLine("") };
    if (res === "rejected") return { state: "weak", title: pamReason(r.reason || ""), detail: "", keyring: keyringLine("") };
    if (res === "locked") return { state: "error", title: "Too many tries", detail: "Wait a few minutes, then try again.", keyring: keyringLine("") };
    if (res === "unavailable") return { state: "error", title: "Passwords can't be changed here", detail: "This computer has no way to change a password from the desktop.", keyring: keyringLine("") };
    return { state: "error", title: "Couldn't change the password", detail: "Nothing was changed. Try again in a moment.", keyring: keyringLine("") };
}

const GROUPS = /** @type {Record<string, { level: string, note: string }>} */ ({
    wheel: { level: "admin", note: "Can do anything as the system with your password (sudo)" },
    sudo: { level: "admin", note: "Can do anything as the system with your password (sudo)" },
    admin: { level: "admin", note: "Can do anything as the system with your password" },
    docker: { level: "root", note: "Any app you run can start a container as the system, with no password" },
    lxd: { level: "root", note: "Any app you run can start a container as the system, with no password" },
    incus: { level: "root", note: "Any app you run can start a container as the system, with no password" },
    libvirt: { level: "root", note: "Any app you run can start a virtual machine that reaches the whole disk" },
    disk: { level: "root", note: "Any app you run can read and write whole disks, past every permission" },
    shadow: { level: "root", note: "Any app you run can read every account's password hash" },
    root: { level: "root", note: "Shares the system's own group" },
    input: { level: "watch", note: "Any app you run can read every key you press, in every window" },
    tty: { level: "watch", note: "Any app you run can write into other terminals" },
    adm: { level: "watch", note: "Any app you run can read the system's logs" },
    "systemd-journal": { level: "watch", note: "Any app you run can read the system's logs" },
    wireshark: { level: "watch", note: "Any app you run can capture network traffic" },
});
const LEVEL_ORDER = /** @type {Record<string, number>} */ ({ root: 0, admin: 1, watch: 2 });

/** @param {string[]} groups @param {string} user */
export function groupNotes(groups, user) {
    const all = (groups || []).filter(g => g !== user);
    const risky = all.filter(g => GROUPS[g]).map(g => ({ name: g, level: GROUPS[g].level, note: GROUPS[g].note }))
        .sort((a, b) => LEVEL_ORDER[a.level] - LEVEL_ORDER[b.level] || a.name.localeCompare(b.name));
    return { risky: risky, other: all.filter(g => !GROUPS[g]).sort() };
}

const FINGER_NAMES = /** @type {Record<string, string>} */ ({
    "right-index-finger": "Right index finger", "left-index-finger": "Left index finger",
    "right-thumb": "Right thumb", "left-thumb": "Left thumb",
    "right-middle-finger": "Right middle finger", "left-middle-finger": "Left middle finger",
    "right-ring-finger": "Right ring finger", "left-ring-finger": "Left ring finger",
    "right-little-finger": "Right little finger", "left-little-finger": "Left little finger",
});
export const FINGERS = Object.keys(FINGER_NAMES);

/** @param {string} id */
export function fingerName(id) { return FINGER_NAMES[id] || "A finger"; }

/** @param {string[]} enrolled */
export function nextFinger(enrolled) { return FINGERS.find(f => !(enrolled || []).includes(f)) || ""; }

/** @param {string} why @param {string} scan */
export function retryWord(why, scan) {
    const touch = scan === "swipe" ? "Swipe" : "Touch";
    switch (why) {
    case "enroll-swipe-too-short": return "Too quick: swipe the whole finger";
    case "enroll-finger-not-centered": return "Move your finger to the middle of the sensor";
    case "enroll-remove-and-retry": return "Lift your finger, then " + touch.toLowerCase() + " again";
    default: return "Didn't read that: " + touch.toLowerCase() + " again";
    }
}

/** @param {string} result */
export function enrollEnd(result) {
    switch (result) {
    case "done": return { ok: true, text: "Fingerprint added" };
    case "cancelled": return { ok: false, text: "" };
    case "duplicate": return { ok: false, text: "That finger is already added" };
    case "full": return { ok: false, text: "The reader has no room for another fingerprint" };
    case "disconnected": return { ok: false, text: "The reader went away" };
    case "busy": return { ok: false, text: "Another app is using the reader" };
    case "denied": return { ok: false, text: "Not allowed: the password prompt was refused" };
    default: return { ok: false, text: "Couldn't add the fingerprint. Try again." };
    }
}

/** @param {any} a */
export function autologinLine(a) {
    if (a && a.on) return { on: true, text: "On: anyone who turns on this computer is logged in as you, with no password" };
    if (a && a.where === "locked") return { on: false, text: "Off: this computer starts on your lock screen, which asks for your password" };
    return { on: false, text: "Off: the login screen always asks for your password" };
}

/** @param {any} d */
export function diskUse(d) {
    const total = Number(d && d.total) || 0;
    const used = Number(d && d.used) || 0;
    if (total <= 0) return { value: 0, used: 0, total: 0, free: 0 };
    return { value: Math.max(0, Math.min(1, used / total)), used: used, total: total, free: Number(d.free) || 0 };
}

/** @param {string} path @param {string} home */
export function tilde(path, home) {
    const p = String(path || "");
    const h = String(home || "").replace(/\/+$/, "");
    return h && (p === h || p.startsWith(h + "/")) ? "~" + p.slice(h.length) : p;
}

/**
 * The scale at which a w × h picture just covers a round view of side `view`.
 * @param {number} w @param {number} h @param {number} view
 */
export function cover(w, h, view) {
    return w > 0 && h > 0 ? view / Math.min(w, h) : 1;
}

/**
 * Keeps the picture's offset (its top-left in the view) so the view stays covered.
 * @param {number} ox @param {number} oy @param {number} dw @param {number} dh @param {number} view
 */
export function clampPan(ox, oy, dw, dh, view) {
    return { x: Math.min(0, Math.max(view - dw, ox)), y: Math.min(0, Math.max(view - dh, oy)) };
}

/**
 * The view's square as fractions of the upright picture: x and y of its corner
 * over the width and the height, its side over the width.
 * @param {number} ox @param {number} oy @param {number} dw @param {number} dh @param {number} view
 */
export function cropRect(ox, oy, dw, dh, view) {
    const c = clampPan(ox, oy, dw, dh, view);
    const r = (/** @type {number} */ v) => Math.round(v * 1e5) / 1e5;
    return { x: r(Math.max(0, -c.x / dw)), y: r(Math.max(0, -c.y / dh)), side: r(Math.min(1, view / dw)) };
}
