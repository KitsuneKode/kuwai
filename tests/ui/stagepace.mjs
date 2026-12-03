export const MINUTE = 60000;
export const MARGIN = 1500;

/**
 * How long a scene takes from its start to its picture, at most.
 * @param {{settle?: number, lateSettle?: number, window?: boolean, open?: unknown}} scene
 * @returns {number}
 */
export function needs(scene) {
  return (scene.settle || (scene.window ? 900 : 700)) + (scene.lateSettle || 0) + (scene.open ? 600 : 0) + MARGIN;
}

/**
 * The wait before a scene starts: short, unless the minute would turn while it is staged, when the
 * scene starts once the clock's digits have rolled over.
 * @param {object} scene
 * @param {number} now milliseconds since the epoch
 * @param {number} rollMs how long the clock's digits take to roll
 * @returns {number}
 */
export function startDelay(scene, now, rollMs) {
  const turn = MINUTE - (now % MINUTE);
  return turn < needs(scene) ? turn + rollMs + 600 : 60;
}

/**
 * Whether the frame moved between the facts and the picture and should be taken again.
 * @param {boolean} caught a scene pictured mid-change on purpose
 * @param {number} tries retakes so far
 * @param {string} before the facts before the picture
 * @param {string} after the facts after it
 * @returns {boolean}
 */
export function retake(caught, tries, before, after) {
  return !caught && tries < 3 && before !== after;
}
