// @ts-check
import { phosphorForNerd, glyph as fontGlyph } from "../config/icons.mjs";

/** @typedef {"blue" | "cyan" | "teal" | "green" | "amber" | "orange" | "red" | "pink" | "purple" | "indigo" | "graphite" | "ink"} Tone */
/** @typedef {{ icon: string, tone: Tone, letter: string, brand: string, plain: boolean }} Mark */

/** @type {ReadonlyArray<Tone>} */
export const TONES = Object.freeze(["blue", "cyan", "teal", "green", "amber", "orange", "red", "pink", "purple", "indigo", "graphite", "ink"]);

/** @type {Readonly<Record<Tone, string>>} */
const BY_TONE = Object.freeze({
    blue: "rocket-launch globe globe-simple wifi-high bluetooth folder folder-open folder-simple files magnifying-glass arrow-square-out link file-doc google-chrome-logo key password hand-tap mouse cloud",
    cyan: "monitor monitor-play sun moon image images palette file-image picture-in-picture paint-brush lightning-slash",
    teal: "camera eyedropper text-t clipboard clipboard-text crop scan scroll copy",
    green: "package arrow-circle-up download-simple check-circle battery-high battery-full leaf phone table",
    amber: "note-pencil notepad note smiley sticker file-zip list-checks pencil-simple plus-circle",
    orange: "calendar calendar-dots clock alarm timer bell-ringing hourglass coffee presentation broom",
    red: "sign-out power x x-circle skull record bell file-pdf video-camera trash arrow-clockwise",
    pink: "speaker-high speaker-slash speaker-low music-note music-notes play play-circle pause skip-forward skip-back waveform microphone microphone-stage film-strip file-video file-audio headphones",
    purple: "robot chat-circle chat-circle-dots sparkle brain gauge",
    indigo: "app-window stack columns squares-four arrows-out arrows-out-simple arrows-out-cardinal crosshair tray swap moon-stars pill frame-corners game-controller file-code",
    graphite: "gear gear-six cpu keyboard command lock lock-simple info user-circle person-arms-spread wrench sliders-horizontal toggle-right activity magnifying-glass-plus magnifying-glass-minus file file-text house list-magnifying-glass star",
    ink: "terminal-window terminal code calculator prohibit"
});

/** @type {Record<string, Tone>} */
const TONE_OF = {};
for (const tone of TONES) for (const name of BY_TONE[tone].split(" ")) TONE_OF[name] = tone;

const LINE = new Set(("sign-out x equals terminal text-t swap bluetooth power arrow-clockwise arrows-out arrows-out-simple arrows-out-cardinal waveform command check plus minus "
    + "magnifying-glass magnifying-glass-plus magnifying-glass-minus list-magnifying-glass crosshair activity wifi-high arrow-square-out list-checks hash code caret-double-right infinity link").split(" "));

/** @param {string} icon @returns {boolean} */
export function isLine(icon) { return LINE.has(icon); }

/** @param {string} icon @param {Tone} [fallback] @returns {Tone} */
export function toneOf(icon, fallback) { return TONE_OF[icon] || fallback || "graphite"; }

/** @type {Readonly<Record<string, { icon: string, tone?: Tone, brand?: string, aid?: string }>>} */
const ACTIONS = Object.freeze({
    "Lock Screen": { icon: "lock", aid: "SUPER+L" },
    "Restart": { icon: "arrow-clockwise" },
    "Power": { icon: "power", aid: "SUPER+BACKSPACE" },
    "Settings": { icon: "gear", brand: "kuwai-settings", aid: "SUPER+CTRL+I" },
    "Themes": { icon: "palette", aid: "SUPER+SHIFT+T" },
    "System": { icon: "cpu", aid: "CTRL+SHIFT+ESCAPE" },
    "Screen Time": { icon: "hourglass", tone: "indigo" },
    "Activity": { icon: "activity", tone: "green" },
    "Why is my computer slow?": { icon: "gauge", tone: "orange" },
    "Keyboard Shortcuts": { icon: "keyboard", aid: "SUPER+SLASH" },
    "Screen reader": { icon: "speaker-high", tone: "indigo", aid: "SUPER+F5" },
    "Magnifier": { icon: "magnifying-glass", tone: "indigo", aid: "SUPER+ALT+equal" },
    "Calendar": { icon: "calendar-dots", tone: "red", aid: "SUPER+ALT+C" },
    "Timers": { icon: "timer" },
    "Alarms": { icon: "alarm" },
    "To-dos": { icon: "list-checks" },
    "Reminders": { icon: "bell-ringing" },
    "Pomodoro": { icon: "hourglass", tone: "red", aid: "SUPER+CTRL+G" },
    "Notes": { icon: "note-pencil", aid: "SUPER+CTRL+N" },
    "Mission Control": { icon: "squares-four", aid: "SUPER+TAB" },
    "Meeting": { icon: "video-camera", tone: "green", aid: "SUPER+ALT+M" },
    "Voice commands": { icon: "microphone" },
    "Assistant": { icon: "sparkle", aid: "SUPER+CTRL+SHIFT+A" },
    "Welcome": { icon: "hand-waving", tone: "blue" },
    "What’s new": { icon: "gift", tone: "blue" },
    "Clipboard": { icon: "clipboard-text", aid: "SUPER+V" },
    "Screen Recording": { icon: "record", aid: "SUPER+ALT+SHIFT+R" },
    "Screenshot": { icon: "camera", aid: "SUPER+P" },
    "Screenshot OCR": { icon: "text-t", aid: "SUPER+ALT+SHIFT+P" },
    "Screenshot window": { icon: "app-window", tone: "teal", aid: "SUPER+CTRL+ALT+P" },
    "Cancel phone transfer": { icon: "x-circle" },
    "Buckets": { icon: "bookmark", tone: "amber" },
    "Save to bucket": { icon: "tray-arrow-down", tone: "teal" },
    "Phone controls": { icon: "sliders-horizontal", tone: "green" },
    "Send clipboard to phone": { icon: "clipboard-text" },
    "Receive by QR": { icon: "qr-code", tone: "teal" },
    "Send to phone": { icon: "device-mobile", tone: "green" },
    "Send newest screenshot": { icon: "image", tone: "teal" },
    "Receive from phone": { icon: "download-simple" },
    "Screenshot delay": { icon: "timer", tone: "teal", aid: "SHIFT+PRINT" },
    "Notifications": { icon: "bell", aid: "SUPER+N" },
    "Choose agent model": { icon: "brain", brand: "devin" },
    "Claude here": { icon: "robot", brand: "claude", aid: "SUPER+ALT+RETURN" },
    "Codex here": { icon: "robot", brand: "codex", aid: "SUPER+ALT+SHIFT+RETURN" },
    "Devin here": { icon: "robot", brand: "devin" },
    "Gemini here": { icon: "robot", brand: "gemini" },
    "OpenCode here": { icon: "robot", brand: "opencode" },
    "Aider here": { icon: "robot" },
    "Agents": { icon: "robot", aid: "SUPER+SHIFT+N" },
    "Agent desktops": { icon: "monitor-play", tone: "purple" },
    "Agent Usage": { icon: "gauge" },
    "Files (Shiori)": { icon: "folder-open", aid: "SUPER+SHIFT+E" },
    "Idle Projects": { icon: "broom", tone: "amber", brand: "kuwai-sweep" },
    "Now Playing": { icon: "music-notes" },
    "Git worktrees": { icon: "git-branch", tone: "green" },
    "T3 Code": { icon: "code", aid: "SUPER+SHIFT+I" },
    "Bluetooth": { icon: "bluetooth", aid: "SUPER+ALT+B" },
    "Cleanup": { icon: "broom" },
    "Install software": { icon: "package" },
    "Software Update": { icon: "arrow-circle-up", brand: "kuwai-update", aid: "SUPER+CTRL+SHIFT+U" },
    "Update in a terminal": { icon: "terminal-window" },
    "Do Not Disturb": { icon: "moon", tone: "indigo", aid: "SUPER+ALT+N" },
    "Sound": { icon: "speaker-high" },
    "Focus mode": { icon: "crosshair" },
    "Default mode": { icon: "app-window" },
    "Glass mode": { icon: "drop", tone: "cyan" },
    "Gaming mode": { icon: "game-controller" },
    "Battery mode": { icon: "battery-high" },
    "Controls": { icon: "sliders-horizontal", aid: "SUPER+CTRL+SPACE" },
    "Wi-Fi": { icon: "wifi-high", aid: "SUPER+CTRL+ALT+W" },
    "Dim screen": { icon: "moon" },
    "Display": { icon: "sun" },
    "Appearance": { icon: "circle-half", tone: "cyan" },
    "Appearance by time of day": { icon: "circle-half", tone: "cyan" },
    "Kill Process": { icon: "skull" },
    "Kill Port": { icon: "plugs", tone: "red" },
    "Calculator": { icon: "calculator" },
    "Emoji & symbols": { icon: "smiley", aid: "SUPER+COMMA" },
    "Nerd Font glyphs": { icon: "shapes", tone: "pink", aid: "SUPER+PERIOD" },
    "Shazam": { icon: "music-note", brand: "shazam", aid: "SUPER+SHIFT+M" },
    "Shazam history": { icon: "clock-counter-clockwise", tone: "blue", brand: "shazam", aid: "SUPER+CTRL+ALT+S" }
});

/** @type {Readonly<Record<string, { icon: string, tone?: Tone }>>} */
const MODES = Object.freeze({
    ">": { icon: "command" }, "=": { icon: "calculator" }, ":": { icon: "smiley" }, ";": { icon: "shapes", tone: "pink" },
    "!": { icon: "skull" }, "+": { icon: "package" }, "$": { icon: "terminal-window" }, "skill": { icon: "sparkle" }, "pw": { icon: "key" }
});

/** @type {Readonly<Record<string, Tone>>} */
const PAGES = Object.freeze({
    account: "blue", bar: "indigo", clock: "orange", notifs: "red", assistant: "purple", appearance: "cyan", motion: "blue", keyboard: "graphite",
    shortcuts: "graphite", pointer: "graphite", displays: "cyan", island: "indigo", dictation: "pink", sound: "pink", workspaces: "indigo", power: "green",
    saver: "cyan", time: "orange", clipboard: "teal", updates: "green", about: "graphite"
});

/** @type {Readonly<Record<string, { icon: string, tone?: Tone }>>} */
const KINDS = Object.freeze({
    timer: { icon: "timer" }, remind: { icon: "bell-ringing" }, alarm: { icon: "alarm" }, note: { icon: "note-pencil" }, pomo: { icon: "hourglass", tone: "red" },
    web: { icon: "magnifying-glass" }, findpkg: { icon: "package" }, shell: { icon: "terminal-window" }, task: { icon: "robot" }, window: { icon: "app-window" },
    vault: { icon: "key" }, vaultUnlock: { icon: "lock-simple" }, vaultRetry: { icon: "arrow-clockwise", tone: "graphite" }, kuraAll: { icon: "folder-open" },
    todoAdd: { icon: "plus-circle" }, todoRetry: { icon: "arrow-clockwise", tone: "amber" }, todoDone: { icon: "circle", tone: "amber" },
    todoReopen: { icon: "check-circle" }, todoSwitch: { icon: "list-checks" }, proc: { icon: "cpu" }
});

/** @type {Readonly<Record<string, Tone>>} */
const GROUPS = Object.freeze({
    Launch: "blue", Apps: "blue", Shell: "graphite", Capture: "teal", Windows: "indigo", Workspaces: "indigo", Columns: "indigo", Screens: "cyan",
    Media: "pink", Dictation: "pink", Hardware: "graphite", Theming: "cyan", Zoom: "graphite"
});

/** @type {ReadonlyArray<[string, string, Tone]>} */
const FILES = Object.freeze(/** @type {[string, string, Tone][]} */ ([
    ["pdf", "file-pdf", "red"],
    ["png jpg jpeg webp gif avif heic bmp tif tiff svg ico raw", "image", "cyan"],
    ["mp4 mkv webm mov avi m4v", "film-strip", "purple"],
    ["mp3 flac wav ogg opus m4a aac", "music-notes", "pink"],
    ["zip tar gz xz zst bz2 7z rar tgz", "file-zip", "amber"],
    ["csv tsv xls xlsx ods", "table", "green"],
    ["ppt pptx odp key", "presentation", "orange"],
    ["doc docx odt rtf", "file-doc", "blue"],
    ["js mjs cjs ts tsx jsx py rs go c h cpp hpp java kt swift rb php lua sh zsh fish qml css html json toml yaml yml sql zig nix vue svelte", "file-code", "indigo"]
]));

/** @type {Record<string, { icon: string, tone: Tone }>} */
const BY_EXT = {};
for (const [exts, icon, tone] of FILES) for (const ext of exts.split(" ")) BY_EXT[ext] = { icon, tone };

/** @param {string} name @param {boolean} [dir] @returns {{ icon: string, tone: Tone }} */
export function fileMark(name, dir) {
    if (dir) return { icon: "folder", tone: "blue" };
    const at = String(name || "").lastIndexOf(".");
    const ext = at > 0 ? String(name).slice(at + 1).toLowerCase() : "";
    return Object.prototype.hasOwnProperty.call(BY_EXT, ext) ? BY_EXT[ext] : { icon: "file-text", tone: "graphite" };
}

const LETTER_TONES = Object.freeze(/** @type {Tone[]} */ (["blue", "teal", "green", "orange", "pink", "purple", "indigo", "cyan"]));

/** @param {string} name @returns {{ letter: string, tone: Tone }} */
export function letterMark(name) {
    const text = String(name || "").trim();
    let sum = 0;
    for (let i = 0; i < text.length; i++) sum = (sum * 31 + text.charCodeAt(i)) % 9973;
    const first = Array.from(text.replace(/^[^A-Za-z0-9\u00c0-\uffff]+/, ""))[0] || "?";
    return { letter: first.toUpperCase(), tone: LETTER_TONES[sum % LETTER_TONES.length] };
}

/** @type {Readonly<Record<string, string>>} */
const SENDERS = Object.freeze({ kuwai: "Settings", alarm: "Alarms", timer: "Timers", reminder: "Reminders", "replay buffer": "Screen Recording",
    dictation: "Voice commands", usage: "Agent Usage", agent: "Agents", battery: "Battery mode", updates: "Software Update" });

/** @param {unknown} app @returns {Mark} */
export function senderMark(app) {
    const said = String(app || "").trim().toLowerCase();
    const name = SENDERS[said] || Object.keys(ACTIONS).find(k => k.toLowerCase() === said) || "";
    const known = ACTIONS[name];
    if (known) return mark(known.icon, known.tone);
    const l = letterMark(String(app || ""));
    return { icon: "", tone: l.tone, letter: l.letter, brand: "", plain: false };
}

/** @param {any} action @returns {string} */
export function actionAid(action) {
    const known = action && ACTIONS[action.was || action.name];
    return known && known.aid || "";
}

/** @returns {string[]} */
export function iconNames() {
    const tables = [ACTIONS, MODES, KINDS];
    return [...new Set(/** @type {string[]} */ ([]).concat(...tables.map(t => Object.values(t).map(m => m.icon)), Object.keys(TONE_OF), [...LINE], FILES.map(f => f[1]), ["folder", "file-text"]))];
}

/** @returns {string[]} */
export function actionNames() { return Object.keys(ACTIONS); }

/** @param {string} icon @param {Tone} [tone] @param {string} [brand] @returns {Mark} */
function mark(icon, tone, brand) {
    return { icon, tone: tone || toneOf(icon), letter: "", brand: brand || "", plain: false };
}

/** @param {string} [text] @returns {string} */
function named(text) {
    const s = String(text || "");
    if (fontGlyph(s)) return s;
    const cp = s.codePointAt(0) || 0;
    return cp >= 0xe000 ? phosphorForNerd(cp) : "";
}

/**
 * The tile a launcher row wears when it has no artwork of its own.
 * @param {any} row @param {{ glyph: string, brand: string } | null} [bind] shortcutMeta's icon for a shortcut row @returns {Mark}
 */
export function markOf(row, bind) {
    const r = row || {};
    const kind = String(r.kind || "");
    if (kind === "emoji" || kind === "glyph" || kind === "symbol") return { icon: "", tone: "graphite", letter: "", brand: "", plain: true };
    if (kind === "action") {
        const a = r.action || r, known = ACTIONS[a.was || a.name];
        return known ? mark(known.icon, known.tone, known.brand) : mark(named(a.mark || a.glyph) || "command");
    }
    if (kind === "bind" && bind) return mark(bind.glyph, TONE_OF[bind.glyph] || GROUPS[String(r.group || "").split("|")[0]], bind.brand);
    if (kind === "mode") {
        const known = MODES[String(r.prefix || "").trim()];
        return known ? mark(known.icon, known.tone) : mark("command");
    }
    if (kind === "setting") return mark(named(r.glyph) || "gear", PAGES[r.page] || "graphite");
    if (kind === "skill") return mark("sparkle", "purple", String(r.skill && r.skill.agents[0] || ""));
    if (kind === "agentModel") return mark("robot", "purple", "devin");
    if (kind === "worktree") return mark("git-branch", "green");
    if (kind === "task") return mark("robot", "purple", String(r.agent || "").toLowerCase());
    if (kind === "pkg") return r.pkg && r.pkg.installed ? mark("check-circle", "green") : mark("package", "green");
    if (kind === "catalog") {
        const tone = r.group === "Install" ? "green" : r.group === "Remove" ? "red" : r.group === "Update" ? "blue" : "graphite";
        return mark(named(r.mark) || "package", tone);
    }
    if (kind === "file") { const f = fileMark(r.name, r.dir); return mark(f.icon, f.tone); }
    if (kind === "kura") {
        const f = fileMark(r.name, false);
        return f.icon !== "file-text" ? mark(f.icon, f.tone) : mark(named(r.mark) || f.icon);
    }
    if (kind === "app") { const l = letterMark(r.name); return { icon: "", tone: l.tone, letter: l.letter, brand: "", plain: false }; }
    if (kind === "proc") return mark(named(r.mark) || "cpu");
    if (kind === "ext") {
        const icon = named(r.glyph), l = letterMark(r.name);
        return icon ? mark(icon, TONE_OF[icon] || "blue") : { icon: "", tone: l.tone, letter: l.letter, brand: "", plain: false };
    }
    const known = KINDS[kind];
    return known ? mark(known.icon, known.tone) : mark(named(r.mark || r.glyph) || "command");
}
