// @ts-check

/** @typedef {{ mark: string, names: string[], count: number }} Everyone */

/**
 * @param {unknown} hint
 * @returns {Everyone | null}
 */
export function everyone(hint) {
    if (!hint) return null;
    try {
        const d = JSON.parse(String(hint));
        const names = Array.isArray(d.names) ? d.names.map(String).map((/** @type {string} */ n) => n.replace(/\s+/g, " ").trim()).filter(Boolean) : [];
        const mark = String(d.mark || "");
        if (names.length < 2 || !/^[a-z0-9-]{16,64}$/.test(mark)) return null;
        return { mark, names, count: Math.max(names.length, Math.floor(Number(d.count)) || 0) };
    } catch (e) {
        return null;
    }
}

/**
 * @param {Everyone | null} all
 * @param {boolean} hidden
 */
export function peopleLine(all, hidden) {
    if (!all) return "";
    if (hidden) return all.count + " people";
    const shown = all.names.slice(0, all.count > 4 ? 3 : 4);
    const left = all.count - shown.length;
    return left > 0 ? shown.join(", ") + " and " + left + " more" : shown.slice(0, -1).join(", ") + " and " + shown[shown.length - 1];
}

/**
 * @param {Everyone | null} all
 * @param {string} text
 */
export function wire(all, text) { return all ? all.mark + "\n" + text : text; }

const SAYS = /(?:^|[^A-Za-zÀ-ɏ])(attached|attaching|enclosed|attachments?|attach|i(?:m|n)\s+anhang|anbei|angehängt|beigefügt|ci-joints?|ci-jointe?s?|pi[eè]ces?\s+jointes?|adjunt[oa]s?|en\s+adjunto|em\s+anexo|segue\s+anexo|in\s+allegato|allegat[oaie]|bijgevoegd|w\s+załączniku)(?=$|[^A-Za-zÀ-ɏ])/i;
const THEIRS = /\b(?:your\s+(?:\w+\s+)?|you(?:'ve|’ve|\s+have)?\s+|(?:thanks|thank\s+you|got|received|opened?|read|saw|seen)\s+(?:for\s+)?(?:the|that|this|all\s+the)\s+(?:\w+\s+)?)(?:attachments?|attached|enclosed)(?=$|[^A-Za-zÀ-ɏ])/gi;
const DENIED = /\b(?:no|not|without|never|can(?:no|'|’)?t|did(?:n'|n’)t|do(?:n'|n’)t|could(?:n'|n’)t|nothing(?:\s+is)?)\s+(?:\w+\s+)?(?:an?\s+)?(?:attach(?:ed|ments?|ing)?|enclosed)\b/gi;

/** @param {string} text */
export function promisesFile(text) {
    const own = String(text || "").split("\n").filter(l => !/^\s*>/.test(l)).join("\n");
    return SAYS.test(own.replace(DENIED, " ").replace(THEIRS, " "));
}
