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

/** @param {{restartReview?: boolean, warnings?: string, failedUnits?: string[], failedUnitCount?: number, newFailedUnits?: string[], missingHeaderUnits?: string[], serviceCheckUnavailable?: boolean} | null} result */
export function serviceNotice(result) {
    if (result?.serviceCheckUnavailable) return { title: "Service check unavailable", detail: "The system could not report service health.", review: true };
    const units = result?.failedUnits || [];
    if (!units.length) return { title: "", detail: "", review: false };
    const count = result?.failedUnitCount || units.length;
    const added = result?.newFailedUnits;
    const headers = result?.missingHeaderUnits || [];
    const prior = Array.isArray(added) && !added.length;
    const extra = count > units.length ? " and " + (count - units.length) + " more" : "";
    const title = prior ? "Already failing before the update"
        : count === 1 ? "Service needs attention" : count + " services need attention";
    let detail = units.join(" · ") + extra;
    if (headers.length) detail += "\n" + (count > 1 ? headers.join(", ") + " · " : "")
        + (outcome(result) === "review" ? "Missing kernel headers. Check the update log before restarting." : "Missing kernel headers. Restart when ready, then check again.");
    else if (added?.length) detail += "\n" + (added.length === count ? "First seen after the update." : "New since the update: " + added.join(", "));
    return { title, detail, review: !prior || !!headers.length };
}

/**
 * @typedef {{ name: string, appId: string, pids?: number[] }} StaleApp
 * @param {StaleApp[] | null | undefined} apps
 * @param {string[] | null | undefined} [restartedIds]
 * @returns {{ title: string, detail: string, action: string, apps: StaleApp[] } | null}
 */
export function staleAppsNotice(apps, restartedIds = []) {
    if (!Array.isArray(apps) || !apps.length) return null;
    const done = new Set(Array.isArray(restartedIds) ? restartedIds : []);
    const remaining = apps.filter(a => a && typeof a.name === "string" && a.name.trim() && typeof a.appId === "string" && !done.has(a.appId));
    if (!remaining.length) return null;
    const names = remaining.map(a => a.name.trim());
    if (remaining.length === 1) {
        return {
            title: names[0] + " needs a restart",
            detail: "Still running with files replaced by this update.",
            action: "Restart " + names[0],
            apps: remaining
        };
    }
    const title = remaining.length === 2
        ? names[0] + " and " + names[1] + " need a restart"
        : names[0] + " and " + (remaining.length - 1) + " more apps need a restart";
    return {
        title,
        detail: remaining.length === 2 ? "Still running with files replaced by this update." : names.join(" · "),
        action: "Restart apps",
        apps: remaining
    };
}
