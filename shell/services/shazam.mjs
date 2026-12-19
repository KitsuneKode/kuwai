function cleanStr(v) {
    return typeof v === "string" ? v.trim() : "";
}

function safeHttp(url) {
    const u = cleanStr(url);
    return /^https?:\/\/[^\s]+$/i.test(u) ? u : "";
}

export function normalizeTrackKey(entry) {
    const key = cleanStr(entry && entry.key);
    if (key) return "k:" + key.toLowerCase();
    const artist = cleanStr(entry && entry.artist).toLowerCase().replace(/\s+/g, " ");
    const title = cleanStr(entry && entry.title).toLowerCase().replace(/\s+/g, " ");
    if (!artist && !title) return "";
    return "n:" + artist + "|" + title;
}

export function extractEntry(raw) {
    if (!raw || typeof raw !== "object") return null;
    const tr = raw.track && typeof raw.track === "object" ? raw.track : raw;
    const orig = raw.original && typeof raw.original === "object" ? raw.original : {};
    const origTrack = orig.track && typeof orig.track === "object" ? orig.track : {};
    const title = cleanStr(tr.title || origTrack.title);
    const artist = cleanStr(tr.subtitle || tr.artist || origTrack.subtitle);
    if (!title && !artist) return null;

    let album = "";
    const sections = Array.isArray(origTrack.sections) ? origTrack.sections : [];
    for (const sec of sections) {
        const meta = Array.isArray(sec && sec.metadata) ? sec.metadata : [];
        const hit = meta.find(m => m && String(m.title || "").toLowerCase() === "album" && cleanStr(m.text));
        if (hit) { album = cleanStr(hit.text); break; }
    }

    const images = origTrack.images && typeof origTrack.images === "object" ? origTrack.images : {};
    const coverArt = safeHttp(tr.cover_art || images.coverarthq || images.coverart || images.background || "");

    let ytMusicUrl = "";
    const providers = origTrack.hub && Array.isArray(origTrack.hub.providers) ? origTrack.hub.providers : [];
    for (const prov of providers) {
        if (!prov || String(prov.type || "").toUpperCase() !== "YOUTUBEMUSIC") continue;
        const acts = Array.isArray(prov.actions) ? prov.actions : [];
        const hit = acts.find(a => a && safeHttp(a.uri));
        if (hit) { ytMusicUrl = safeHttp(hit.uri); break; }
    }
    if (!ytMusicUrl) {
        const q = encodeURIComponent([title, artist].filter(Boolean).join(" "));
        ytMusicUrl = q ? "https://music.youtube.com/search?q=" + q : "";
    }

    const appleIdRaw = String(tr.apple_id || "").trim();
    const link = cleanStr(tr.url);
    const fromLink = /^https:\/\/music\.apple\.com\//i.test(link)
        ? /[?&]i=(\d{1,24})(?:[&#]|$)/.exec(link) || /\/song\/(?:[^/?#]+\/)?(\d{1,24})(?:[?#]|$)/.exec(link)
        : null;
    const appleId = /^\d{1,24}$/.test(appleIdRaw) ? appleIdRaw : fromLink ? fromLink[1] : "";
    const shazamUrl = safeHttp(tr.shazam_url || origTrack.url || "");
    const timestamp = Number(raw.timestamp) || 0;

    return {
        id: cleanStr(raw.id),
        key: cleanStr(tr.key || origTrack.key),
        title: title || "Unknown",
        artist: artist || "Unknown",
        album,
        coverArt,
        appleId,
        ytMusicUrl,
        shazamUrl,
        timestamp,
        count: Number.isSafeInteger(raw.count) && raw.count > 0 ? raw.count : 1,
    };
}

export function parseHistory(jsonlText) {
    if (typeof jsonlText !== "string" || !jsonlText.trim()) return [];
    const byKey = new Map();
    const lines = jsonlText.split("\n");
    for (const line of lines) {
        const s = line.trim();
        if (!s) continue;
        let doc = null;
        try { doc = JSON.parse(s); } catch (err) { continue; }
        const entry = extractEntry(doc);
        if (!entry) continue;
        const dk = normalizeTrackKey(entry);
        if (!dk) continue;
        const prev = byKey.get(dk);
        if (!prev) {
            byKey.set(dk, entry);
        } else {
            const newer = entry.timestamp >= prev.timestamp ? entry : prev;
            const older = newer === entry ? prev : entry;
            byKey.set(dk, Object.assign({}, older, newer, {
                coverArt: newer.coverArt || older.coverArt,
                appleId: newer.appleId || older.appleId,
                album: newer.album || older.album,
                ytMusicUrl: newer.ytMusicUrl || older.ytMusicUrl,
                shazamUrl: newer.shazamUrl || older.shazamUrl,
                count: prev.count + entry.count,
            }));
        }
    }
    return Array.from(byKey.values()).sort((a, b) => b.timestamp - a.timestamp);
}

export function ciderUrl(entry) {
    const id = cleanStr(entry && entry.appleId);
    return /^[0-9]{1,24}$/.test(id) ? "music://play/s/" + id : "";
}

export function ytMusicUrl(entry) {
    if (!entry) return "";
    const direct = safeHttp(entry.ytMusicUrl);
    if (direct && /^https:\/\/music\.youtube\.com\//i.test(direct)) return direct;
    const q = encodeURIComponent([cleanStr(entry.title), cleanStr(entry.artist)].filter(Boolean).join(" "));
    return q ? "https://music.youtube.com/search?q=" + q : "";
}

export function filterHistory(entries, query) {
    if (!Array.isArray(entries)) return [];
    const q = cleanStr(query).toLowerCase();
    if (!q) return entries;
    const terms = q.split(/\s+/).filter(Boolean);
    return entries.filter(e => {
        const hay = [e.title, e.artist, e.album].filter(Boolean).join(" ").toLowerCase();
        return terms.every(t => hay.includes(t));
    });
}
