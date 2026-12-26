.pragma library
// Search explicit settings metadata; no UI source parsing or instantiation.

const FILLER = new Set("a an and any are as at be by can cant do does dont for from get how i if im in into is it its let like make me my not of or please should so some that the their them there this to too use want was way what when where which who why will with you your change set turn adjust setting settings option choose enable disable stop keep kuwai desktop computer something".split(" "));
const ALIKE = [
    ["big", "bigger", "large", "larger", "size", "scale", "zoom", "tiny", "small", "smaller"],
    ["dark", "light", "theme", "appearance"],
    ["transparent", "transparency", "blur", "blurry", "glass", "opaque"],
    ["animation", "animations", "motion", "effects", "sliding"],
    ["screen", "display", "monitor"],
    ["mic", "microphone"],
    ["loud", "volume", "louder", "quieter"],
    ["speaker", "headphone", "output"],
    ["trackpad", "touchpad"],
    ["mouse", "pointer", "cursor"],
    ["scroll", "scrolling"],
    ["fast", "faster", "speed", "slow", "slower", "quick"],
    ["shortcut", "hotkey", "keybinding", "keybind"],
    ["typeface", "font"],
    ["popup", "toast", "notification", "alert"],
    ["wallpaper", "background"],
    ["color", "colour", "tint"],
    ["suspend", "sleep", "hibernate"],
    ["awake", "caffeine"],
    ["bedtime", "wind"],
    ["event", "calendar", "meeting"],
    ["song", "music", "playing"],
    ["update", "upgrade"],
    ["backup", "restore", "snapshot"],
    ["person", "people", "sender"],
    ["fingerprint", "touch"],
    ["dictation", "voice", "speech"],
    ["position", "place"],
    ["lock", "locked", "locking"],
    ["photo", "picture", "image"],
    ["export", "import", "transfer", "move"],
    ["reset", "default", "undo"]
];

function stem(w) {
    if (w.length > 5 && w.endsWith("ing")) w = w.slice(0, -3);
    else if (w.length > 4 && w.endsWith("ies")) return w.slice(0, -3) + "y";
    else if (w.length > 3 && w.endsWith("s") && !w.endsWith("ss")) w = w.slice(0, -1);
    if (w.length > 4 && w[w.length - 1] === w[w.length - 2] && !/[aeious]/.test(w[w.length - 1])) w = w.slice(0, -1);
    return w.length > 4 && w.endsWith("e") ? w.slice(0, -1) : w;
}
function split(text) {
    return String(text || "").toLowerCase().normalize("NFKD").replace(/[\u0300-\u036f’']/g, "").split(/[\s!-\/:-@\[-`{-~“”„…·–—]+/).filter(w => w);
}
const KIN = {};
for (const set of ALIKE) for (const w of set) KIN[stem(w)] = (KIN[stem(w)] || []).concat(set.map(stem)).filter(x => x !== stem(w));

function near(a, b, most) {
    if (Math.abs(a.length - b.length) > most || a[0] !== b[0]) return false;
    let before = [], last = Array.from({ length: b.length + 1 }, (_, i) => i);
    for (let i = 1; i <= a.length; i++) {
        const row = [i];
        for (let j = 1; j <= b.length; j++) {
            row[j] = Math.min(last[j] + 1, row[j - 1] + 1, last[j - 1] + (a[i - 1] === b[j - 1] ? 0 : 1));
            if (i > 1 && j > 1 && a[i - 1] === b[j - 2] && a[i - 2] === b[j - 1]) row[j] = Math.min(row[j], before[j - 2] + 1);
        }
        before = last;
        last = row;
    }
    return last[b.length] <= most;
}
function hit(words, w, whole, part) {
    if (words.has(w)) return whole;
    if (w.length > 1) for (const x of words) if (x.startsWith(w)) return part;
    return 0;
}

let indexed = null, indexedFrom = null;
function index(sections, rows) {
    if (indexed && indexedFrom && indexedFrom[0] === sections && indexedFrom[1] === rows) return indexed;
    const stems = t => new Set(split(t).map(stem));
    const pages = {}, vocabulary = new Set();
    for (const s of sections) {
        pages[s.id] = { section: s, name: stems(s.label), keys: stems(s.keys) };
        for (const w of [...pages[s.id].name, ...pages[s.id].keys]) vocabulary.add(w);
    }
    const list = rows.filter(r => pages[r.page]).map(r => {
        const it = { r: r, page: pages[r.page], label: stems(r.label), more: stems(r.words + " " + (r.group || "")), size: split(r.label).length, whole: split(r.label).join(" "), asks: (r.asks || []).map(a => [...new Set(split(a).filter(w => !FILLER.has(w)).map(stem))]) };
        for (const w of [...it.label, ...it.more]) vocabulary.add(w);
        return it;
    });
    indexedFrom = [sections, rows];
    return indexed = { pages: Object.values(pages), list: list, vocabulary: vocabulary };
}
function meanings(w, vocabulary) {
    const out = [{ w: w, k: 1 }].concat((KIN[w] || []).map(x => ({ w: x, k: 0.55 })));
    if (vocabulary.has(w) || w.length < 5 || [...vocabulary].some(x => x.startsWith(w))) return out;
    const most = w.length > 7 ? 2 : 1;
    for (const x of vocabulary) if (x.length > 3 && near(w, x, most)) {
        out.push({ w: x, k: 0.7 });
        for (const y of KIN[x] || []) out.push({ w: y, k: 0.4 });
    }
    return out;
}

// What matches q, best first: every word that says something (or its synonym,
// or what it was a typo for) is in the row or its page, one of them in the row.
// A long sentence may leave one word unmatched.
//   → [{ section, row: { key, label, detail, group, go } | null }]
function search(sections, rows, q, limit) {
    const typed = split(q);
    if (!typed.length || typed.length === 1 && typed[0].length < 2) return [];
    const said = typed.filter(w => !FILLER.has(w)), words = [...new Set((said.length ? said : typed).map(stem))];
    const ix = index(sections, rows), senses = words.map(w => meanings(w, ix.vocabulary)), spare = words.length > 3 ? 1 : 0;
    const phrase = typed.join(" "), spoken = new Set(typed.map(stem));
    const out = [];
    const best = (list, f) => list.reduce((n, m) => Math.max(n, m.k * f(m.w)), 0);
    for (const it of ix.list) {
        let score = 0, own = 0, missed = 0, named = 0;
        for (const s of senses) {
            const inLabel = best(s, w => hit(it.label, w, 10, 6)), inRow = Math.max(inLabel, best(s, w => hit(it.more, w, 3.5, 2)));
            if (inLabel) named++;
            if (inRow) { score += inRow; own++; continue; }
            const onPage = Math.max(best(s, w => hit(it.page.name, w, 2, 1)), best(s, w => hit(it.page.keys, w, 0.6, 0.3)));
            if (onPage) score += onPage;
            else missed++;
        }
        const asked = it.asks.reduce((n, a) => a.every(w => spoken.has(w)) ? Math.max(n, a.length) : n, 0);
        if (!asked && (!own || missed > spare)) continue;
        score -= missed * 4;
        score += 4 * named / Math.max(1, it.size);
        if (asked) score += 12 + 4 * asked;
        if (it.whole === phrase) score += 12;
        out.push({ section: it.page.section, row: { key: it.r.key || "", label: it.r.label, detail: it.r.detail, group: it.r.group, go: it.r.go }, score: score });
    }
    for (const p of ix.pages) {
        if (p.section.elsewhere) continue;
        let score = 0, ok = true;
        for (const s of senses) {
            const n = Math.max(best(s, w => hit(p.name, w, 8, 5)), best(s, w => hit(p.keys, w, 4.5, 1)));
            if (!n) { ok = false; break; }
            score += n;
        }
        if (!ok) continue;
        if (split(p.section.label).slice(0, typed.length).join(" ") === phrase) score += 14;
        out.push({ section: p.section, row: null, score: score });
    }
    out.sort((a, b) => b.score - a.score);
    return out.slice(0, limit || 12).map(r => ({ section: r.section, row: r.row }));
}
