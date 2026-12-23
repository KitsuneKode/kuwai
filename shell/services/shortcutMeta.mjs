// @ts-check

/**
 * A palette entry as the Shortcuts panel and Settings hold it.
 * @typedef {{ id?: string, kind?: string, group?: string, sub?: string, text?: string, keys?: string, def?: string, altKeys?: string[], name?: string, on?: boolean, aid?: string }} Entry
 */
/** @typedef {{ appIcon: string, apps: string[], brand: string, glyph: string }} Meta */
/** @typedef {{ id: string, label: string, count: number }} ChipEntry */

export const GROUP_ORDER = Object.freeze(["Launch", "Apps", "Shell", "Capture", "Windows", "Workspaces", "Columns", "Screens", "Media", "Dictation", "Hardware", "Gestures", "Pickers", "Theming", "Zoom", "Utilities", "Features", "Modes"]);
export const CHIPS = Object.freeze(["All", "Gestures", "Launch", "Apps", "Shell", "Capture", "Windows", "Screens", "Workspaces", "Media", "Dictation", "Features", "Modes"]);
export const WS_KEEP = 3;

/** @param {string | undefined} g @returns {number} */
export function groupRank(g) {
    const i = GROUP_ORDER.indexOf(String(g || "").split("|")[0]);
    return i < 0 ? 50 : i;
}

export const SYNONYMS = Object.freeze([
    ["terminal", "kitty", "ghostty", "console", "term", "tty"],
    ["browser", "chrome", "zen", "brave", "firefox", "chromium", "web"],
    ["screenshot", "snip", "snap", "annotate", "capture", "reaper", "shot"],
    ["editor", "code", "zed", "ide", "vscode"],
    ["volume", "audio", "mute", "sound", "speaker", "hardware", "media"],
    ["clipboard", "copy", "paste", "clip", "shell"],
    ["dictation", "dictate", "mic", "microphone", "voice", "speech", "shuush"],
    ["files", "file manager", "dolphin", "nautilus", "thunar", "folder", "finder"],
    ["music", "spotify", "cider", "song", "player"],
    ["chat", "discord", "telegram", "whatsapp", "message"],
    ["notes", "note", "obsidian", "notion", "jot"],
    ["close", "kill", "quit"],
    ["settings", "preferences", "prefs", "config"],
    ["wi-fi", "wifi", "network", "internet"],
    ["agents", "agent", "claude", "codex", "devin", "gemini", "ai"],
    ["power", "shutdown", "reboot", "restart", "suspend", "logout"],
    ["game", "games", "steam", "gaming"],
    ["wallpaper", "wallpapers", "background"],
    ["brightness", "brighter", "dimmer", "backlight"],
    ["monitor", "btop", "task manager", "htop"],
    ["screen", "screens", "monitor", "monitors", "display", "displays"],
    ["launcher", "search", "spotlight", "run"],
    ["gesture", "gestures", "trackpad", "touchpad", "swipe", "pinch", "mouse", "scroll"]
].map(c => Object.freeze(c)));

const KEY_ALIAS = /** @type {Record<string, string>} */ ({
    super: "super", cmd: "super", command: "super", win: "super", meta: "super", logo: "super", mod: "super", mod4: "super", "⌘": "super",
    ctrl: "ctrl", control: "ctrl", ctl: "ctrl", "⌃": "ctrl",
    alt: "alt", option: "alt", opt: "alt", mod1: "alt", "⌥": "alt",
    shift: "shift", "⇧": "shift",
    prt: "print", prtsc: "print", prtscn: "print", print: "print", printscreen: "print", prnt: "print",
    enter: "return", return: "return", ret: "return", "↵": "return",
    esc: "escape", escape: "escape", del: "delete", delete: "delete", bksp: "backspace", backspace: "backspace",
    tab: "tab", space: "space", pgup: "prior", pgdn: "next", left: "left", right: "right", up: "up", down: "down",
    grave: "grave", "`": "grave", slash: "slash", "/": "slash", comma: "comma", ",": "comma", period: "period", ".": "period",
    equal: "equal", "=": "equal", minus: "minus", "-": "minus", "[": "bracketleft", "]": "bracketright"
});
const MODS = ["super", "ctrl", "alt", "shift"];

/** @param {string} w @returns {string} */
function keyNorm(w) {
    const k = KEY_ALIAS[w];
    if (k) return k;
    if (/^[0-9]$/.test(w)) return "code:" + (w === "0" ? 19 : Number(w) + 9);
    return w;
}
/** @param {string} w @returns {boolean} */
function keyish(w) {
    return !!KEY_ALIAS[w] || /^[a-z0-9]$/.test(w) || /^f\d{1,2}$/.test(w);
}
/** @param {string} s @returns {string[]} */
function words(s) {
    return String(s || "").toLowerCase().split(/[\s+]+/).filter(w => w);
}
/** @param {string} s @returns {string[]} */
function wordsOf(s) {
    const low = String(s || "").toLowerCase();
    const plain = low.split(/[^a-z0-9]+/).filter(w => w);
    const joined = low.split(/[^a-z0-9-]+/).filter(w => w.includes("-")).map(w => w.replace(/-/g, "")).filter(w => w);
    return plain.concat(joined.filter(w => !plain.includes(w)));
}
/** @param {string} keys @returns {string[]} */
function keyTokens(keys) {
    /** @type {string[]} */
    const out = [];
    for (const part of String(keys || "").split("+")) {
        const p = part.trim().toLowerCase();
        if (!p) continue;
        const code = /^code:(\d+)$/.exec(p);
        out.push(keyNorm(p));
        if (code && Number(code[1]) >= 10 && Number(code[1]) <= 19) out.push(String((Number(code[1]) - 9) % 10));
    }
    return out;
}
/** @param {string} keys @returns {string} */
function chordKey(keys) {
    const toks = keyTokens(keys).filter(t => !/^[0-9]$/.test(t));
    const mods = MODS.filter(m => toks.includes(m));
    const rest = toks.filter(t => !MODS.includes(t));
    return mods.concat(rest.slice(-1)).join("+");
}

/**
 * The chord a query spells ("cmd+t", "alt f4", "prt"), or "" when it isn't one.
 * @param {string} query @returns {string}
 */
export function chordQuery(query) {
    const q = String(query || "").trim().toLowerCase();
    const toks = words(q);
    if (!toks.length || !toks.every(keyish)) return "";
    const keys = toks.map(keyNorm);
    const mods = keys.filter(k => MODS.includes(k));
    const rest = keys.filter(k => !MODS.includes(k));
    if (rest.length !== 1) return "";
    if (!mods.length && !(rest[0] === "print" || /^f\d{1,2}$/.test(rest[0]))) return "";
    return MODS.filter(m => mods.includes(m)).concat(rest).join("+");
}

const searchTerms = new Map([
    ["SUPER+CTRL+RETURN", "headphones earbuds audio output play prompt pill notch action"],
    ["SUPER+ALT+F", "pair split screen two windows equally half"],
    ["SUPER+ALT+A", "fit windows screen arrange all reset columns"],
    ["SUPER+CTRL+ALT+L", "switch layout tile tiling split screen dwindle divider"],
    ["SUPER+SHIFT+F", "maximize restore fill window space"],
    ["SUPER+CTRL+S", "resize width height window"],
    ["SUPER+TAB", "overview workspaces windows"],
    ["SUPER+CTRL+SPACE", "system tray quick settings"]
]);

/** @param {Entry} e */
function fields(e) {
    const parts = String(e.group || "").split("|");
    const keys = [e.keys, e.def].concat(e.altKeys || []).filter(k => !!k).map(String);
    const chordTokens = keys.map(k => keyTokens(k));
    const title = String(e.text || "").toLowerCase();
    const sub = (parts.slice(1).join(" ") + " " + String(e.sub || "")).trim().toLowerCase();
    const terms = searchTerms.get(e.aid || "") || "";
    return {
        terms: terms.split(" ").filter(w => w),
        title, sub,
        starts: " " + wordsOf(title).join(" "),
        named: title + " " + terms,
        flat: title.replace(/-/g, ""),
        words: wordsOf(title),
        subWords: wordsOf(sub),
        chords: keys.map(chordKey),
        group: parts[0].toLowerCase(),
        name: String(e.name || "").toLowerCase(),
        chordTokens,
        tokens: chordTokens.reduce((/** @type {string[]} */ all, k) => all.concat(k), [])
    };
}
/** @param {string} w @returns {string[]} */
export function synonymsOf(w) {
    if (!w) return [];
    /** @type {string[]} */
    const out = [];
    for (const c of SYNONYMS) {
        if (!c.some(m => m === w || (w.length >= 3 && m.startsWith(w)))) continue;
        for (const m of c) if (m !== w && !out.includes(m)) out.push(m);
    }
    return out;
}
/** @param {string} title @param {string[]} tw @param {string} m @returns {boolean} */
function boundary(title, tw, m) {
    return m.includes(" ") || m.includes("-") ? title.includes(m) : tw.some(t => t.startsWith(m));
}

/**
 * How well one word of a query meets an entry: a whole title word (650), the
 * start of one (600), a synonym in the title (400), inside the title (300),
 * one of its keys (200), its group or sub-group (100), its name (50), or 0.
 * @param {ReturnType<typeof fields>} f @param {{ w: string, key: string, syn: string[] }} part @param {boolean} allowKeys @returns {number}
 */
function wordScore(f, part, allowKeys) {
    const w = part.w, syn = part.syn, tw = f.words;
    if (tw.includes(w)) return 650;
    if (tw.some(t => t.startsWith(w))) return 600;
    let best = 0;
    if (syn.some(m => boundary(f.title, tw, m))) best = 400;
    else if (f.title.includes(w)) best = 300;
    if (!best && f.terms.some(term => term === w || (w.length >= 3 && term.startsWith(w)))) best = 400;
    if (!best && allowKeys && f.tokens.includes(part.key)) best = 200;
    if (!best && (f.group.includes(w) || f.sub.includes(w) || syn.some(m => f.group === m || f.subWords.includes(m)))) best = 100;
    if (!best && f.name.includes(w)) best = 50;
    return best;
}

/** @param {string} query */
function asked(query) {
    const q = String(query || "").trim().toLowerCase();
    const list = words(q);
    return { q, flat: q.replace(/-/g, ""), chord: chordQuery(q), keyed: q.includes("+") && list.every(keyish),
        parts: list.map(w => ({ w, key: keyNorm(w), syn: synonymsOf(w) })) };
}

/**
 * An entry's relevance to a query, 0 when some word misses: an exact title
 * (1000) beats a title that starts with it (800), then the weakest word's
 * match; a chord spelled with spaces meets the entries that hold it (290).
 * One spelled with "+" ("cmd+t") is only ever keys: the entries holding it
 * (900), then those holding every one of its keys (200).
 * @param {ReturnType<typeof fields>} f @param {ReturnType<typeof asked>} ask @returns {number}
 */
function scoreOf(f, ask) {
    const q = ask.q, chord = ask.chord;
    if (!q) return 0;
    const chordHit = chord !== "" && f.chords.includes(chord);
    if (ask.keyed) {
        if (chordHit) return 900 + chord.split("+").length / 1000;
        if (chord !== "") return 0;
        return f.chordTokens.some(ct => ask.parts.every(p => ct.includes(p.key))) ? 200 : 0;
    }
    const allowKeys = chord === "" || chordHit;
    let least = Infinity, sum = 0;
    for (const part of ask.parts) {
        const s = wordScore(f, part, allowKeys);
        least = Math.min(least, s);
        sum += s;
        if (!s && !chordHit) return 0;
    }
    const whole = f.title === q || f.flat === ask.flat ? 1000 : f.title.startsWith(q) || f.flat.startsWith(ask.flat) ? 800 : 0;
    const base = least > 0 ? Math.max(whole, least) : 0;
    return Math.max(base, chordHit ? 290 : 0) + sum / 1000;
}

/**
 * Whether an entry can score above the floor at all, without scoring it.
 * @param {ReturnType<typeof fields>} f @param {ReturnType<typeof asked>} ask @param {number} floor @returns {boolean}
 */
function worth(f, ask, floor) {
    if (floor < 200 || ask.chord || ask.keyed || f.title.startsWith(ask.q) || f.flat.startsWith(ask.flat)) return true;
    for (const part of ask.parts) {
        if (floor >= 400 ? f.starts.indexOf(" " + part.w) < 0 : f.named.indexOf(part.w) < 0 && !part.syn.some(m => f.title.indexOf(m) >= 0)) return false;
    }
    return true;
}

/** @param {Entry} e @param {string} query @returns {number} */
export function matchScore(e, query) {
    return scoreOf(fields(e), asked(query));
}

/**
 * Entries made ready to search on every keystroke: the same action under
 * several chords is one result that keeps them all.
 * @template {Entry} T
 * @param {T[]} entries @returns {{ e: T, f: ReturnType<typeof fields> }[]}
 */
export function indexOf(entries) {
    /** @type {Map<string, { e: T, f: ReturnType<typeof fields> }>} */
    const seen = new Map();
    for (const e of entries || []) {
        const id = String(e.group || "") + "|" + String(e.text || ""), had = seen.get(id);
        if (!had) { seen.set(id, { e, f: fields(e) }); continue; }
        const lead = !had.e.keys || /mouse|XF86/i.test(String(had.e.keys)) ? e : had.e, other = lead === e ? had.e : e;
        const merged = Object.assign({}, lead, { altKeys: (lead.altKeys || []).concat(other.altKeys || [], other.keys ? [other.keys] : []) });
        seen.set(id, { e: merged, f: fields(merged) });
    }
    return Array.from(seen.values());
}

/**
 * @template {Entry} T
 * @param {{ e: T, f: ReturnType<typeof fields> }[]} index @param {string} query @param {number} [floor] @returns {{ e: T, score: number }[]}
 */
export function searchIndex(index, query, floor) {
    const ask = asked(query), least = floor || 0;
    /** @type {{ e: T, score: number, i: number }[]} */
    const out = [];
    for (let i = 0; i < index.length; i++) {
        const x = index[i], score = worth(x.f, ask, least) ? scoreOf(x.f, ask) : 0;
        if (score > least) out.push({ e: x.e, score, i });
    }
    return out.sort((a, b) => b.score - a.score || groupRank(a.e.group) - groupRank(b.e.group) || a.i - b.i);
}

/**
 * The entries to list: narrowed to a chip's group, then (searching) by
 * relevance first, group order and title after; browsing, in group order
 * and the palette's own order.
 * @template {Entry} T
 * @param {T[]} entries @param {string} query @param {string} [chip]
 * @returns {(T & { score: number })[]}
 */
export function rank(entries, query, chip) {
    const q = String(query || "").trim(), ask = asked(q);
    const g = chip && chip !== "All" ? chip : "";
    const list = (entries || []).map((e, i) => ({ e, i, score: q ? scoreOf(fields(e), ask) : 0 }))
        .filter(x => (!g || String(x.e.group || "").split("|")[0] === g) && (!q || x.score > 0));
    list.sort((a, b) => q
        ? (b.score - a.score) || (groupRank(a.e.group) - groupRank(b.e.group)) || String(a.e.text || "").localeCompare(String(b.e.text || "")) || a.i - b.i
        : (groupRank(a.e.group) - groupRank(b.e.group)) || String(a.e.group || "").split("|")[0].localeCompare(String(b.e.group || "").split("|")[0]) || a.i - b.i);
    return list.map(x => Object.assign({}, x.e, { score: x.score }));
}

const WS_NUMBERED = /^(?:workspace|move window to workspace|send window to workspace) (\d+)\b/i;
/** @param {Entry} e @returns {number} */
export function workspaceNumber(e) {
    if (String(e.group || "") !== "Workspaces") return 0;
    const m = WS_NUMBERED.exec(String(e.text || ""));
    return m ? Number(m[1]) : 0;
}

/**
 * Browsing: workspaces 1–3 stay, the rest of the numbered ones fold behind
 * one row that opens them. Searching or on the Workspaces chip, all show.
 * @template {Entry} T
 * @param {T[]} list @param {boolean} open
 * @returns {(T | { id: string, kind: string, group: string, sub: string, text: string, count: number, open: boolean })[]}
 */
export function collapseWorkspaces(list, open) {
    const hidden = (list || []).filter(e => workspaceNumber(e) > WS_KEEP);
    if (!hidden.length) return (list || []).slice();
    const top = Math.max.apply(null, hidden.map(workspaceNumber));
    const more = {
        id: "ws-more", kind: "more", group: "Workspaces", sub: "Switch, move and send",
        text: open ? "Fewer workspaces" : "Workspaces " + (WS_KEEP + 1) + "–" + top, count: hidden.length, open
    };
    /** @type {any[]} */
    const out = [];
    let lastNumbered = -1;
    for (const e of list) {
        const n = workspaceNumber(e);
        if (n > WS_KEEP && !open) continue;
        out.push(e);
        if (n > 0) lastNumbered = out.length - 1;
    }
    out.splice(lastNumbered + 1, 0, more);
    return out;
}

/**
 * The chips over the list: All, then each chip's group that has entries, with counts.
 * @param {Entry[]} entries @returns {ChipEntry[]}
 */
export function chipsOf(entries) {
    /** @type {Record<string, number>} */
    const n = {};
    for (const e of entries || []) {
        const g = String(e.group || "").split("|")[0];
        n[g] = (n[g] || 0) + 1;
    }
    return CHIPS.filter(c => c === "All" || n[c] > 0).map(c => ({ id: c, label: c, count: c === "All" ? (entries || []).length : n[c] }));
}

export const ESSENTIALS = Object.freeze(["SUPER+CTRL+RETURN", "SUPER+SHIFT+BACKSPACE", "SUPER+CTRL+N", "SUPER+N", "SUPER+CTRL+SPACE", "SUPER+BACKSPACE", "SUPER+A", "SUPER+CTRL+A"]);
export const STARTER = Object.freeze([
    "SUPER+A", "SUPER+SLASH", "SUPER+T", "SUPER+E", "SUPER+SHIFT+B",
    "SUPER+Q", "SUPER+W", "SUPER+F", "SUPER+SHIFT+F", "SUPER+TAB",
    "ALT+TAB", "ALT+GRAVE", "SUPER+LEFT", "SUPER+RIGHT", "SUPER+UP", "SUPER+DOWN",
    "SUPER+CTRL+LEFT", "SUPER+CTRL+RIGHT", "SUPER+CODE:10", "SUPER+S", "SUPER+O",
    "SUPER+N", "SUPER+CTRL+N", "SUPER+SHIFT+N", "SUPER+CTRL+A", "SUPER+CTRL+SPACE",
    "SUPER+CTRL+RETURN", "SUPER+SHIFT+BACKSPACE", "SUPER+V", "SUPER+P",
    "SUPER+CTRL+I", "SUPER+L", "SUPER+BACKSPACE"
]);
const MOD_ALIAS = Object.freeze({ SUPER: "SUPER", WIN: "SUPER", LOGO: "SUPER", MOD4: "SUPER", META: "SUPER", CTRL: "CTRL", CONTROL: "CTRL", ALT: "ALT", MOD1: "ALT", SHIFT: "SHIFT" });
const MOD_ORDER = Object.freeze(["SUPER", "CTRL", "ALT", "SHIFT"]);

/** @param {string | undefined} keys @returns {string} */
export function chordId(keys) {
    /** @type {Set<string>} */
    const mods = new Set();
    let key = "";
    for (const part of String(keys || "").split("+")) {
        const p = part.trim().toUpperCase();
        if (!p) continue;
        const m = /** @type {Record<string, string>} */ (MOD_ALIAS)[p];
        if (m) mods.add(m); else key = p;
    }
    return [...MOD_ORDER.filter(m => mods.has(m)), key].join("+");
}

/**
 * The pinned Essentials: the daily keys, in their order, found by their
 * default chord (so a moved key keeps its place), tagged with their group.
 * @template {Entry} T
 * @param {T[]} entries @returns {(T & { essential: boolean })[]}
 */
export function essentialsOf(entries) {
    /** @type {Map<string, T>} */
    const byId = new Map();
    for (const e of entries || []) {
        if (e.kind && e.kind !== "bind") continue;
        const id = e.aid || chordId(e.keys);
        if (!byId.has(id)) byId.set(id, e);
    }
    /** @type {(T & { essential: boolean })[]} */
    const out = [];
    for (const id of ESSENTIALS) {
        const e = byId.get(id);
        if (e) out.push(Object.assign({}, e, { sub: String(e.group || "").split("|")[0], group: "Essentials", essential: true }));
    }
    return out;
}

/**
 * Curated starter shortcuts (< 40) so a newcomer sees the essential daily keys
 * first instead of all ~300 binds, following each bind's live chord.
 * @template {Entry} T
 * @param {T[]} entries @returns {(T & { starter: boolean })[]}
 */
export function starterOf(entries) {
    /** @type {Map<string, T>} */
    const byId = new Map();
    for (const e of entries || []) {
        if (e.kind && e.kind !== "bind") continue;
        const id = e.aid || chordId(e.keys);
        if (!byId.has(id)) byId.set(id, e);
    }
    /** @type {(T & { starter: boolean })[]} */
    const out = [];
    for (const id of STARTER) {
        const e = byId.get(id);
        if (e) out.push(Object.assign({}, e, { sub: String(e.group || "").split("|")[0], starter: true }));
    }
    return out;
}

const APPS = Object.freeze([
    { re: /\bclaude\b/i, brand: "claude", apps: [], glyph: "robot" },
    { re: /\bcodex\b/i, brand: "codex", apps: [], glyph: "robot" },
    { re: /\bantigravity\b/i, brand: "antigravity", apps: [], glyph: "robot" },
    { re: /\bdevin\b/i, brand: "devin", apps: [], glyph: "robot" },
    { re: /\bt3 code\b/i, brand: "", apps: ["t3code"], glyph: "code" },
    { re: /\bkittymux\b/i, brand: "kittymux", apps: [], glyph: "terminal-window" },
    { re: /\bchrome\b/i, brand: "", apps: ["google-chrome", "google-chrome-stable", "chromium"], glyph: "google-chrome-logo" },
    { re: /\bbrave\b/i, brand: "", apps: ["brave-browser", "brave"], glyph: "globe" },
    { re: /\bzen\b/i, brand: "", apps: ["zen", "zen-browser", "app.zen_browser.zen"], glyph: "globe" },
    { re: /\bfirefox\b/i, brand: "", apps: ["firefox"], glyph: "globe" },
    { re: /^browser$/i, brand: "", apps: ["zen", "zen-browser", "firefox", "google-chrome", "chromium", "brave-browser"], glyph: "globe" },
    { re: /\bzed\b/i, brand: "", apps: ["dev.zed.Zed", "zed", "zeditor"], glyph: "code" },
    { re: /^editor$/i, brand: "", apps: ["dev.zed.Zed", "zed", "code", "codium", "cursor"], glyph: "code" },
    { re: /\bghostty\b/i, brand: "", apps: ["com.mitchellh.ghostty", "ghostty"], glyph: "terminal-window" },
    { re: /\b(terminal|kitty)\b/i, brand: "", apps: ["kitty"], glyph: "terminal-window" },
    { re: /^files$|\b(dolphin|nautilus)\b/i, brand: "", apps: ["org.kde.dolphin", "dolphin", "org.gnome.Nautilus", "nautilus", "thunar", "nemo"], glyph: "folder-open" },
    { re: /\bobsidian\b/i, brand: "", apps: ["obsidian", "md.obsidian.Obsidian"], glyph: "note-pencil" },
    { re: /\bnotion\b/i, brand: "", apps: ["notion-app", "notion"], glyph: "note-pencil" },
    { re: /\bdiscord\b/i, brand: "", apps: ["discord", "vesktop", "com.discordapp.Discord"], glyph: "chat-circle" },
    { re: /\btelegram\b/i, brand: "", apps: ["org.telegram.desktop", "telegram-desktop", "telegram"], glyph: "chat-circle" },
    { re: /\bwhatsapp\b/i, brand: "", apps: ["com.rtosta.zapzap", "zapzap", "whatsapp"], glyph: "chat-circle" },
    { re: /\bcider\b/i, brand: "", apps: ["cider", "sh.cider.Cider"], glyph: "music-notes" },
    { re: /\bspotify\b/i, brand: "", apps: ["spotify", "com.spotify.Client"], glyph: "music-notes" },
    { re: /\byoutube music\b/i, brand: "", apps: ["youtube-music", "com.github.th_ch.youtube_music"], glyph: "music-notes" },
    { re: /\b(songrec|shazam)\b/i, brand: "", apps: ["com.github.marinm.songrec", "songrec"], glyph: "music-note" },
    { re: /\breaper\b/i, brand: "", apps: ["reaper", "kuwai-reaper"], glyph: "camera" },
    { re: /\b(steam|game launcher)\b/i, brand: "", apps: ["steam"], glyph: "game-controller" },
    { re: /\bmpv\b/i, brand: "", apps: ["mpv"], glyph: "play-circle" },
    { re: /^system monitor$/i, brand: "", apps: ["btop"], glyph: "activity" },
    { re: /^sound settings$/i, brand: "", apps: ["pavucontrol", "org.pulseaudio.pavucontrol"], glyph: "speaker-high" }
]);

const ACTIONS = Object.freeze([
    [/^(quit hyprland|log out\b.*)$/i, "sign-out"],
    [/\bclipboard\b/i, "clipboard-text"], [/\bnotifications?\b/i, "bell"], [/\bsettings\b/i, "gear"], [/\block\b/i, "lock"],
    [/\bpower\b/i, "power"], [/\bwi-?fi\b/i, "wifi-high"], [/\bbluetooth\b/i, "bluetooth"], [/\bcalendar\b/i, "calendar"],
    [/\bemoji\b/i, "smiley"], [/\bglyphs\b/i, "smiley"], [/\bwallpapers?\b/i, "image"], [/\bscreensaver\b/i, "image"], [/\bthemes?\b/i, "palette"],
    [/\bmeeting\b/i, "waveform"], [/\b(record|recording|recorder)\b/i, "record"], [/\bocr\b|copy the text/i, "text-t"], [/\bcolou?r\b/i, "eyedropper"], [/\bscreenshot\b/i, "camera"],
    [/\bclose\b|\bkill\b/i, "x"], [/\bfullscreen\b|\bmaximise\b/i, "arrows-out"], [/\bpicture-in-picture\b/i, "picture-in-picture"],
    [/\bmute\b/i, "speaker-slash"], [/\bvolume\b/i, "speaker-high"], [/\bmicrophone\b/i, "microphone"], [/\bplay\b/i, "play"],
    [/\bnext track\b/i, "skip-forward"], [/\bprevious track\b/i, "skip-back"], [/\bbright/i, "sun"], [/\bdimmer\b/i, "moon"],
    [/\bzoom in\b/i, "magnifying-glass-plus"], [/\bzoom out\b/i, "magnifying-glass-minus"], [/\bgame\b/i, "game-controller"],
    [/\bnote\b|\bjot\b/i, "note-pencil"], [/\bremind/i, "alarm"], [/\blauncher\b|\bfind\b/i, "magnifying-glass"], [/\bagents?\b/i, "robot"],
    [/\bdo not disturb\b/i, "moon-stars"], [/\bscratchpad\b/i, "tray"], [/\bmission control\b/i, "squares-four"], [/\bfocus session\b/i, "timer"],
    [/\bkeyboard\b/i, "keyboard"], [/\bdictat/i, "microphone"], [/\bswitch\b/i, "swap"]
].map(([re, g]) => Object.freeze({ re: /** @type {RegExp} */ (re), glyph: /** @type {string} */ (g) })));

const GROUP_GLYPH = /** @type {Record<string, string>} */ (Object.freeze({
    Launch: "rocket-launch", Apps: "squares-four", Shell: "command", Capture: "camera", Windows: "app-window",
    Workspaces: "stack", Columns: "columns", Screens: "monitor", Media: "play-circle", Dictation: "microphone",
    Hardware: "cpu", Gestures: "hand-swipe-right", Pickers: "list-magnifying-glass", Theming: "palette", Zoom: "magnifying-glass-plus",
    Utilities: "wrench", Features: "toggle-right", Modes: "sliders-horizontal", Essentials: "star"
}));
const SUB_GLYPH = /** @type {Record<string, string>} */ (Object.freeze({
    Audio: "speaker-high", Media: "music-notes", Brightness: "sun", Focus: "crosshair", Move: "arrows-out-cardinal",
    Resize: "arrows-out-simple", Scratchpad: "tray", Notes: "note-pencil"
}));

/** Every Phosphor name the resolver can give, for the tests to check against the font. @returns {string[]} */
export function glyphNames() {
    const all = APPS.map(a => a.glyph).concat(ACTIONS.map(a => a.glyph), Object.values(GROUP_GLYPH), Object.values(SUB_GLYPH), ["keyboard", "dots-three"]);
    return [...new Set(all)];
}

/**
 * The mark on a row's left: a brand (an agent's own logo), desktop entries to
 * try for an app's icon, and always a Phosphor name to fall back on.
 * @param {Entry} e @returns {Meta}
 */
export function iconOf(e) {
    const text = String(e && e.text || "").trim();
    const parts = String(e && e.group || "").split("|");
    if (e && e.kind === "more") return { appIcon: "", apps: [], brand: "", glyph: "dots-three" };
    if (e && e.kind !== "feature" && e.kind !== "mode") {
        const app = APPS.find(a => a.re.test(text));
        if (app) return { appIcon: app.apps[0] || "", apps: app.apps.slice(), brand: app.brand, glyph: app.glyph };
        const act = ACTIONS.find(a => a.re.test(text));
        if (act) return { appIcon: "", apps: [], brand: "", glyph: act.glyph };
    }
    const sub = parts[1] || "";
    return { appIcon: "", apps: [], brand: "", glyph: SUB_GLYPH[sub] || GROUP_GLYPH[parts[0]] || "keyboard" };
}
