// @ts-check

/** @typedef {{ why: string[], kernel: boolean, review?: boolean }} PendingRestart */

/** @param {{ boot?: unknown, why?: unknown, kernel?: unknown, review?: unknown } | null | undefined} saved @param {string | null | undefined} boot @returns {PendingRestart | null} */
export function pending(saved, boot) {
  if (!saved || typeof saved !== "object" || !boot || saved.boot !== boot) return null;
  const why = Array.isArray(saved.why) ? saved.why.filter(/** @type {(w: unknown) => w is string} */ (w => typeof w === "string" && w.trim() !== "")) : [];
  if (saved.review === true) return { why, kernel: !!saved.kernel, review: true };
  if (!saved.kernel && !needsRestart(why)) return null;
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
  if (p?.review) return "An update step failed. Check the update log before restarting.";
  if (!p || !p.why.length) return "";
  if (p.kernel) return "The running kernel is missing its modules. New devices may not work until you restart.";
  return opening(listed(p.why)) + " changed. Open apps keep the old copy until you restart.";
}

/** @param {PendingRestart | null | undefined} p @returns {string} */
export function summary(p) {
  if (p?.review) return "Check the update log";
  if (p?.kernel) return "Kernel update pending";
  if (!p || !p.why.length) return "";
  const first = opening(p.why[0]);
  return p.why.length === 1 ? first + " changed" : first + " and " + (p.why.length - 1) + " more changed";
}

/** @param {string[]} why */
function needsRestart(why) {
  return why.some(w => w !== "Quickshell" && w !== "Hyprland");
}

/** @param {{ok?: boolean, partial?: boolean, unknown?: boolean, restart?: boolean, restartNew?: boolean, restartWhy?: string[], restartReview?: boolean, warnings?: string} | null} result */
export function outcome(result) {
  const why = Array.isArray(result?.restartWhy) ? result.restartWhy : [];
  const review = !!result?.restartReview || /initramfs|startup image/i.test(result?.warnings || "");
  if (review) return "review";
  if (!result?.ok || result.partial || result.unknown || result.restartNew === false) return "";
  if (needsRestart(why) || (result.restart && !why.length)) return "restart";
  return why.length ? "session" : "";
}
