// @ts-check

/**
 * @param {number} from
 * @param {number} count
 * @param {((index: number) => boolean) | null} [skip]
 * @returns {number}
 */
function findForward(from, count, skip) {
    const start = Math.max(0, from);
    for (let i = start; i < count; i++) {
        if (!skip || !skip(i)) return i;
    }
    return -1;
}

/**
 * @param {number} from
 * @param {number} count
 * @param {((index: number) => boolean) | null} [skip]
 * @returns {number}
 */
function findBackward(from, count, skip) {
    const start = Math.min(count - 1, from);
    for (let i = start; i >= 0; i--) {
        if (!skip || !skip(i)) return i;
    }
    return -1;
}

/**
 * @param {number} current
 * @param {number} count
 * @param {((index: number) => boolean) | null} [skip]
 * @returns {number}
 */
export function recoverIndex(current, count, skip) {
    const n = Math.max(0, Math.floor(count || 0));
    if (n === 0 || current < 0) return -1;
    if (current < n) {
        const next = findForward(current, n, skip);
        if (next >= 0) return next;
        return findBackward(current - 1, n, skip);
    }
    return findBackward(n - 1, n, skip);
}

/**
 * @param {number} current
 * @param {number} removedIndex
 * @param {number} newCount
 * @param {((index: number) => boolean) | null} [skip]
 * @returns {number}
 */
export function recoverAfterRemoval(current, removedIndex, newCount, skip) {
    const n = Math.max(0, Math.floor(newCount || 0));
    if (n === 0 || current < 0) return -1;
    if (removedIndex < current) {
        return recoverIndex(current - 1, n, skip);
    }
    if (removedIndex > current) {
        if (current < n && (!skip || !skip(current))) return current;
        return recoverIndex(current, n, skip);
    }
    return recoverIndex(current, n, skip);
}

/**
 * @param {any[]} prevKeys
 * @param {any[]} nextKeys
 * @param {number} current
 * @param {((index: number) => boolean) | null} [skip]
 * @returns {number}
 */
export function recoverByKey(prevKeys, nextKeys, current, skip) {
    const next = Array.isArray(nextKeys) ? nextKeys : [];
    const prev = Array.isArray(prevKeys) ? prevKeys : [];
    const n = next.length;
    if (n === 0 || current < 0) return -1;
    if (current < prev.length) {
        const curKey = prev[current];
        const stillAt = next.indexOf(curKey);
        if (stillAt >= 0 && (!skip || !skip(stillAt))) return stillAt;
        for (let i = current + 1; i < prev.length; i++) {
            const at = next.indexOf(prev[i]);
            if (at >= 0 && (!skip || !skip(at))) return at;
        }
        for (let i = current - 1; i >= 0; i--) {
            const at = next.indexOf(prev[i]);
            if (at >= 0 && (!skip || !skip(at))) return at;
        }
    }
    return recoverIndex(current, n, skip);
}
