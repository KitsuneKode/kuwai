// @ts-check

const volatileTop = ["t"];

/** @param {any} doc @returns {{ doc: any, beats: Record<string, number>, hasBeats: boolean, sig: string }} */
export function split(doc) {
    const beats = /** @type {Record<string, number>} */ ({});
    if (!doc || typeof doc !== "object" || Array.isArray(doc)) return { doc: doc, beats: beats, hasBeats: false, sig: JSON.stringify(doc ?? null) };
    const out = /** @type {Record<string, any>} */ ({});
    for (const k of Object.keys(doc)) if (volatileTop.indexOf(k) < 0) out[k] = doc[k];
    let hasBeats = false;
    if (Array.isArray(doc.agents)) {
        out.agents = doc.agents.map(/** @param {any} a */ a => {
            if (!a || typeof a !== "object" || !a.published_at) return a;
            hasBeats = true;
            if (a.key === undefined || a.key === null || a.key === "") return a;
            beats[String(a.key)] = Number(a.published_at) || 0;
            const row = /** @type {Record<string, any>} */ ({});
            for (const k of Object.keys(a)) if (k !== "published_at") row[k] = a[k];
            return row;
        });
    }
    return { doc: out, beats: beats, hasBeats: hasBeats, sig: JSON.stringify(out) };
}

/** @param {any} row @param {Record<string, number>} beats @returns {number} */
export function publishedAt(row, beats) {
    if (!row) return 0;
    if (row.published_at) return Number(row.published_at) || 0;
    return (beats && row.key !== undefined && beats[String(row.key)]) || 0;
}

/** @param {any} row @param {Record<string, number>} beats @param {number} nowMs @param {number} staleS @returns {boolean} */
export function fresh(row, beats, nowMs, staleS) {
    const at = publishedAt(row, beats);
    return !at || nowMs / 1000 - at <= staleS;
}

/** @param {Record<string, number> | null | undefined} before @param {Record<string, number>} after @param {number} nowMs @param {number} staleS @returns {boolean} */
export function revived(before, after, nowMs, staleS) {
    for (const k of Object.keys(after || {})) {
        const was = before ? before[k] : 0;
        if (was && nowMs / 1000 - was > staleS && nowMs / 1000 - after[k] <= staleS) return true;
    }
    return false;
}

/** @param {string} prevSig @param {Record<string, number>} prevBeats @param {any} doc @param {number} nowMs @param {number} staleS */
export function ingest(prevSig, prevBeats, doc, nowMs, staleS) {
    const s = split(doc);
    return {
        changed: s.sig !== prevSig,
        doc: s.doc,
        sig: s.sig,
        beats: s.beats,
        hasBeats: s.hasBeats,
        revived: revived(prevBeats, s.beats, nowMs, staleS)
    };
}
