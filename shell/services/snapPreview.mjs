// @ts-check

/** @typedef {{ zone: string, x: number, y: number, width: number, height: number }} Zone */
/** @typedef {{ name: string, x: number, y: number, width: number, height: number }} Output */

const SAID = /^kuwai:snap:(?:(left|right|top|(?:top|bottom)-(?:left|right)),(-?\d+(?:\.\d+)?),(-?\d+(?:\.\d+)?),(\d+(?:\.\d+)?),(\d+(?:\.\d+)?))?$/;

/** @param {string} text @returns {Zone | null | undefined} */
export function said(text) {
    const m = SAID.exec(String(text || ""));
    if (!m) return undefined;
    if (!m[1]) return null;
    return { zone: m[1], x: Number(m[2]), y: Number(m[3]), width: Number(m[4]), height: Number(m[5]) };
}

/** @param {Zone | null} z @param {Output[]} outputs @returns {Output | null} */
export function outputOf(z, outputs) {
    if (!z) return null;
    const x = z.x + z.width / 2, y = z.y + z.height / 2;
    return outputs.find(o => x >= o.x && x < o.x + o.width && y >= o.y && y < o.y + o.height) || null;
}
