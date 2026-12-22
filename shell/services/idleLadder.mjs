import { fileUrl } from "./screenWalls.mjs";

export const fadeLead = 15;
export const caffeineModes = ["off", "normal", "stay", "presentation"];
export const awakeLockDefault = 3600;

const secs = (v = 0) => Math.max(0, Math.round(Number(v) || 0));
/** @param {number} t */
const warnAt = t => (t > 2 * fadeLead ? t - fadeLead : 0);

/**
 * The idle ladder (docs/IDLE.md): dim → fade → lock, then on the lock
 * screen the screensaver over it and the screens off. Unlocked steps are
 * seconds of no input; `lockSaver` and `lockedOff` are seconds untouched on
 * the lock screen, however it came. 0 is not a step now.
 *
 * `fade` is when the screens start to darken; the lock follows `fadeLead`
 * later unless something is touched. `off` is a step before any lock only
 * when Lock is Never.
 *
 * Stay awake and a presentation (`holdsUnlocked`) hold every unlocked step.
 * `awake` (a fullscreen window, an app's hold, dictation) holds them too,
 * but the lock still comes at `lockAnyway`, after a fade of its own, unless
 * someone is `watching` (a call, a share, a film playing).
 *
 * @param {object} o
 * @param {boolean} o.battery
 * @param {number} o.dim
 * @param {number} o.off
 * @param {number} o.lock
 * @param {number} o.sleep
 * @param {number} o.saverMins  Settings.screensaverMins
 * @param {string} o.saverWhen  "always" | "caffeine" | "off"
 * @param {string} o.saverBattery  "still" | "same" | "off"
 * @param {number} o.lockSaverMins  Settings.lockSaverMins; 0 never
 * @param {boolean} o.caffeine
 * @param {boolean} [o.presentation]
 * @param {boolean} [o.holdsUnlocked]
 * @param {boolean} [o.displays]
 * @param {boolean} [o.working]
 * @param {boolean} o.awake
 * @param {boolean} o.watching
 * @param {number} o.awakeLock  seconds
 * @returns {{saver: number, dim: number, fade: number, lock: number, anywayFade: number, lockAnyway: number, off: number, sleep: number, lockSaver: number, lockedOff: number, look: "still"|"same"}}
 */
export function ladder(o) {
    const dim = o.displays ? 0 : secs(o.dim), off = o.displays ? 0 : secs(o.off);
    const holds = !!(o.holdsUnlocked || o.presentation);
    const lock = secs(o.lock), sleep = o.caffeine || o.working ? 0 : secs(o.sleep);
    const awakeLock = secs(o.awakeLock) || awakeLockDefault;
    const when = o.saverWhen || "caffeine";
    const onBattery = !!o.battery;
    const batteryLook = o.saverBattery || "still";
    const own = Math.max(1, secs(o.saverMins) || 2) * 60;
    /** @type {"still" | "same"} */
    const look = onBattery && batteryLook === "still" ? "still" : "same";
    const saverOff = when === "off" || (onBattery && batteryLook === "off");
    const caffeine = !!o.caffeine;
    const held = holds || o.awake;

    const lockedOff = secs(o.off);
    const restAt = saverOff ? 0 : secs(o.lockSaverMins) * 60;
    const lockSaver = restAt > 0 && (lockedOff === 0 || restAt < lockedOff) ? restAt : 0;
    const lockAnyway = !holds && !o.watching && lock > 0 ? Math.max(lock, awakeLock) : 0;
    const anywayFade = warnAt(lockAnyway);
    const onLock = { lockSaver, lockedOff, lockAnyway, anywayFade, look };

    if (held) {
        return Object.assign({ saver: 0, dim: 0, fade: 0, lock: 0, off: 0, sleep: 0 }, onLock);
    }

    const fade = warnAt(lock);
    const offNow = lock > 0 ? 0 : off;
    let saver = 0;
    if (!saverOff && (when === "always" || (when === "caffeine" && caffeine))) {
        const caps = [own];
        if (dim > 0) caps.push(dim);
        const end = lock || offNow;
        if (end > 0) caps.push((fade || end) - fadeLead);
        saver = Math.max(1, Math.min(...caps));
    }
    return Object.assign({ saver, dim, fade, lock, off: offNow, sleep }, onLock);
}

/**
 * What the screensaver over the lock shows: always a still picture (the lock
 * covers every other surface, and a still costs nothing to draw). A koi pond
 * film has its own still; anything else shows the wallpaper.
 * @param {string} style  Settings.screensaverStyle
 * @param {string} film  the film's file name, "" for none
 * @param {string} clipDir
 * @param {string} wallpaper  a path, "" for none
 * @returns {string}  a file:// URL, or "" for black
 */
export function lockStill(style, film, clipDir, wallpaper) {
    const name = String(film || "").split("/").pop() || "";
    if ((style === "night" || style === "live") && /^[0-9]+-koipond-(natural|garden|lagoon|ink)-[0-9]+\.mp4$/.test(name))
        return fileUrl(clipDir + "/" + name.replace(/\.mp4$/, ".jpg"));
    return fileUrl(wallpaper);
}

/**
 * "3 min", "4 min 30 s", "45 s", "1 h", "1 h 30 min".
 * @param {number} seconds
 * @returns {string}
 */
export function afterText(seconds) {
    const s = secs(seconds);
    if (s < 60) return s + " s";
    if (s >= 3600 && s % 60 === 0) {
        const h = Math.floor(s / 3600), m = Math.floor((s % 3600) / 60);
        return h + " h" + (m ? " " + m + " min" : "");
    }
    return Math.floor(s / 60) + " min" + (s % 60 ? " " + (s % 60) + " s" : "");
}

/**
 * What the saver does once it has been up a long time. The clock on black
 * saves the panel and the power when nothing else will: if the ladder's own
 * steps end the saver first (the lock, which ends it, or the screens turning
 * off) it has no step of its own; if the screens turn off before the hour is
 * out, those are the long step and the saver leaves them be.
 * @param {number} mins  Settings.screensaverLongMins; 0 never
 * @param {number} saverAfter  seconds of idleness when the saver comes up
 * @param {number} lockAfter  seconds; 0 never locks
 * @param {number} offAfter  seconds; 0 never turns the screens off
 * @returns {{at: number, action: "none"|"clock"|"screens"}}  at: seconds on the saver
 */
export function longIdle(mins, saverAfter, lockAfter, offAfter) {
    const at = secs(mins) * 60;
    if (!(at > 0)) return { at: 0, action: "none" };
    const up = Math.max(0, Number(saverAfter) || 0);
    const lockIn = lockAfter > 0 ? lockAfter - up : Infinity;
    const offIn = offAfter > 0 ? offAfter - up : Infinity;
    if (offIn <= at && offIn <= lockIn) return { at: Math.max(0, offIn), action: "screens" };
    if (lockIn <= at) return { at: Math.max(0, lockIn), action: "none" };
    return { at, action: "clock" };
}

/**
 * When a Caffeine turned on now ends: epoch ms, 0 never, -1 while charging.
 * @param {string} span  "hour" | "until" | "charging"
 * @param {number} now  epoch ms
 * @returns {number}
 */
export function caffeineUntil(span, now) {
    if (span === "charging") return -1;
    return span === "until" ? 0 : now + 3600 * 1000;
}

/**
 * Caffeine's state as it was saved ("on", "off", or JSON), read back after a
 * restart: whether it is still on, and until when.
 * @param {string} text
 * @param {number} now  epoch ms
 * @param {boolean} battery
 * @param {string} [preference]
 * @param {boolean} [normalOnly]
 * @returns {{on: boolean, until: number, mode: string}}
 */
export function caffeineRead(text, now, battery, preference = "until", normalOnly = false) {
    const none = { on: false, until: 0, mode: "off" };
    const t = String(text || "").trim();
    if (t === "on") return preference === "until" ? { on: true, until: 0, mode: "normal" } : none;
    let v = null;
    try { v = JSON.parse(t); } catch (e) { return none; }
    if (!v || v.on !== true) return none;
    const until = v.until;
    if (!Number.isSafeInteger(until) || until < -1 || caffeineOver(until, now, battery)
        || (until === 0 && (v.span || preference) !== "until")) return none;
    const mode = caffeineModes.includes(v.mode) && v.mode !== "off" ? v.mode : "normal";
    if (normalOnly && mode !== "normal") return none;
    return { on: true, until, mode };
}

/**
 * Whether a Caffeine mode holds every unlocked step (the lock included).
 * @param {string} mode
 * @returns {boolean}
 */
export function caffeineHoldsUnlocked(mode) {
    return mode === "stay" || mode === "presentation";
}

/**
 * The mode a lock leaves: stay awake and a presentation end with it.
 * @param {string} mode
 * @returns {string}
 */
export function caffeineAfterLock(mode) {
    return caffeineHoldsUnlocked(mode) ? "off" : mode;
}

/**
 * What a saved Caffeine looks like: the runtime file keeps every mode, the
 * durable one only the normal cup, so a new login never starts unlocked.
 * @param {string} mode
 * @param {number} until
 * @param {boolean} [durable]
 * @returns {string}
 */
export function caffeineWrite(mode, until, durable = false) {
    const m = durable && mode !== "normal" ? "off" : mode;
    const on = m !== "off";
    return JSON.stringify({ on, mode: m, until: on ? until : 0, span: until === 0 ? "until" : until < 0 ? "charging" : "hour" }) + "\n";
}

/**
 * A span word from the command line or a binding, or the fallback.
 * @param {string} word
 * @param {string} fallback
 * @returns {string}
 */
export function caffeineSpan(word, fallback) {
    const w = String(word || "");
    if (w === "1h" || w === "hour") return "hour";
    if (w === "until" || w === "charging") return w;
    return fallback;
}

/**
 * What `kuwai caffeine stay ARG` does in a mode.
 * @param {string} arg  "", "toggle", "on", "off", or a span
 * @param {string} mode
 * @returns {{op: "start"|"stop"|"none", span: string}}
 */
export function stayStep(arg, mode) {
    const a = String(arg || "");
    if (a === "" || a === "toggle") return mode === "stay" ? { op: "stop", span: "" } : { op: "start", span: "until" };
    if (a === "on") return { op: "start", span: "until" };
    if (a === "off") return mode === "stay" ? { op: "stop", span: "" } : { op: "none", span: "" };
    const span = caffeineSpan(a, "");
    return span ? { op: "start", span } : { op: "none", span: "" };
}

/**
 * Whether a Caffeine with this end has run out.
 * @param {number} until  epoch ms, 0 never, -1 while charging
 * @param {number} now
 * @param {boolean} battery
 * @returns {boolean}
 */
export function caffeineOver(until, now, battery) {
    if (until === -1) return battery;
    return until > 0 && now >= until;
}

/**
 * @param {boolean} wanted
 * @param {boolean} done
 * @returns {"off"|"on"|""}
 */
export function screensStep(wanted, done) {
    if (wanted) return "off";
    return done ? "on" : "";
}

export function lockDimAt(lockSaver = 0, lockedOff = 0, longMins = 0) {
    const saver = secs(lockSaver);
    const off = secs(lockedOff);
    if (saver <= 0) return 0;
    if (off > saver) {
        const lead = Math.min(30, Math.max(5, Math.floor((off - saver) / 3)));
        return Math.max(saver + 5, off - lead);
    }
    const longSec = secs(longMins) * 60;
    return longSec > 0 ? saver + longSec : 0;
}

/**
 * Why the computer stays up behind the lock when idleJobHold is "awake".
 * @param {string[]} work  what runs now (Caffeine.workNow; empty on battery)
 * @param {number} desktops  agents' own desktops that are open
 * @param {boolean} job  a tracked test, release or command runs
 * @returns {string[]}
 */
export function awakeReasons(work, desktops, job) {
    const r = work.slice();
    if (desktops > 0) r.push(desktops === 1 ? "an agent's desktop is open" : desktops + " agent desktops are open");
    if (job) r.push("a task is running");
    return r;
}
