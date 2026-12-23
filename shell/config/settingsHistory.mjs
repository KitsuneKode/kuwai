// @ts-check

/** @typedef {{ key: string, had: boolean, value: unknown, at: number, turn: number }} Step */

const TOGETHER_MS = 150;
const SAME_MS = 1500;
const MOST = 60;

/**
 * Remember what a setting was. Changes made by one press are one turn; the same setting changed again right away keeps its first value.
 * @param {ReadonlyArray<Step>} list @param {{ key: string, had: boolean, value: unknown }} was @param {number} now @returns {Step[]}
 */
export function push(list, was, now) {
    const last = list[list.length - 1];
    if (last && last.key === was.key && now - last.at < SAME_MS) return list.slice(0, -1).concat([Object.assign({}, last, { at: now })]);
    const turn = !last ? 1 : now - last.at < TOGETHER_MS ? last.turn : last.turn + 1;
    return list.concat([Object.assign({}, was, { at: now, turn: turn })]).slice(-MOST);
}

/** The last turn, newest first, and what is left. @param {ReadonlyArray<Step>} list @returns {{ list: Step[], steps: Step[] }} */
export function pop(list) {
    const last = list[list.length - 1];
    if (!last) return { list: [], steps: [] };
    return { list: list.filter(s => s.turn !== last.turn), steps: list.filter(s => s.turn === last.turn).reverse() };
}

/** What Undo would put back, in words. @param {ReadonlyArray<Step>} list @param {(key: string) => string} name @returns {string} */
export function label(list, name) {
    const steps = pop(list).steps;
    return !steps.length ? "" : steps.length === 1 || new Set(steps.map(s => name(s.key))).size === 1 ? name(steps[0].key) : steps.length + " settings";
}
