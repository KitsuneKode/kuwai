// @ts-check

/** @typedef {{ why: string[], kernel: boolean }} PendingRestart */

/** @param {{ boot?: unknown, why?: unknown, kernel?: unknown } | null | undefined} saved @param {string | null | undefined} boot @returns {PendingRestart | null} */
export function pending(saved, boot) {
  if (!saved || typeof saved !== "object" || !boot || saved.boot !== boot) return null;
  const why = Array.isArray(saved.why) ? saved.why.filter(/** @type {(w: unknown) => w is string} */ (w => typeof w === "string" && w.trim() !== "")) : [];
  if (!why.length && !saved.kernel) return null;
  if (saved.kernel && why.indexOf("the kernel") < 0) why.unshift("the kernel");
  return { why, kernel: !!saved.kernel };
}

/** @param {string[]} words @returns {string} */
export function listed(words) {
  if (words.length <= 1) return words.join("");
  return words.slice(0, -1).join(", ") + " and " + words[words.length - 1];
}

/** @param {string} s @returns {string} */
function opening(s) {
  return /^(the|graphics) /.test(s) ? s.charAt(0).toUpperCase() + s.slice(1) : s;
}

/** @param {PendingRestart | null | undefined} p @returns {string} */
export function reasons(p) {
  if (!p || !p.why.length) return "";
  return opening(listed(p.why)) + " changed. Open apps keep the old copy until you restart.";
}

/** @param {PendingRestart | null | undefined} p @returns {string} */
export function summary(p) {
  if (!p || !p.why.length) return "";
  const first = opening(p.why[0]);
  return p.why.length === 1 ? first + " changed" : first + " and " + (p.why.length - 1) + " more changed";
}
