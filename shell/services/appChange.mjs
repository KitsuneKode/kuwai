/** @typedef {{ repo?: boolean, aur?: string[], flatpak?: string[], add?: string[], remove?: string[], flatpakAdd?: string[], flatpakRemove?: string[] }} Plan */
/** @typedef {{ id: string, title?: string, icon?: string, app?: string, size?: number }} Seen */
/** @typedef {{ op: "add" | "remove", ids: string[] }} Change */
/** @typedef {{ e?: string, id?: string, phase?: string, what?: string, k?: number, n?: number }} FeedEvent */

/** @param {string} ref */
export function bare(ref) {
    return String(ref || "").replace(/^.*:/, "");
}

/** @param {Plan | null | undefined} plan @param {Seen | null | undefined} [seen] @returns {Change | null} */
export function changeOf(plan, seen) {
    const p = plan || {};
    const aur = p.aur || [];
    if (p.repo || (p.flatpak || []).length) return null;
    const add = [...(p.add || []), ...(p.flatpakAdd || []).map(bare)];
    const remove = [...(p.remove || []), ...(p.flatpakRemove || []).map(bare)];
    if (aur.length) {
        if (aur.length > 1 || add.length || remove.length || !seen || seen.id !== aur[0]) return null;
        add.push(aur[0]);
    }
    if (!!add.length === !!remove.length) return null;
    return add.length ? { op: "add", ids: add } : { op: "remove", ids: remove };
}

/** @param {Change | null} change @param {Seen | null | undefined} seen @param {string} [entryName] */
export function nameOf(change, seen, entryName) {
    if (!change) return "";
    if (change.ids.length > 1) return change.ids.length + " packages";
    const id = change.ids[0];
    if (entryName) return entryName;
    if (seen && seen.id === id && seen.title) return seen.title;
    return id.split(".").length > 2 ? id.slice(id.lastIndexOf(".") + 1) : id;
}

/** @param {Change | null} change @param {string} name */
export function doing(change, name) {
    return change ? (change.op === "add" ? "Installing " : "Removing ") + name : "";
}

/** @param {FeedEvent} ev @param {string} was */
export function stageOf(ev, was) {
    const id = String(ev.id || "");
    if (ev.e === "phase") {
        if (id === "add") return "Downloading";
        if (id === "build") return "Building";
        if (id === "flatpak-add" || id === "install") return "Installing";
        if (id === "remove" || id === "flatpak-remove") return "Removing";
        return id === "after" ? "Finishing" : was;
    }
    if (ev.e !== "progress") return was;
    const what = String(ev.what || "");
    if (/^(?:checking|loading)\b/.test(what)) return "Checking";
    if (/^(?:installing|reinstalling|upgrading|downgrading)\b/.test(what)) return "Installing";
    return /^removing\b/.test(what) ? "Removing" : was;
}

/** @param {FeedEvent} ev @param {number} was */
export function ringOf(ev, was) {
    const id = String(ev.id || "");
    const part = Math.max(0, Math.min(1, Number(ev.k) / Math.max(1, Number(ev.n)) || 0));
    const at = ev.e === "phase" ? /** @type {Record<string, number>} */ ({ check: 0.06, add: 0.12, build: 0.25, "flatpak-add": 0.35, "flatpak-remove": 0.5, remove: 0.4, install: 0.8, after: 0.98 })[id] || 0
        : ev.e !== "progress" ? 0
        : ev.phase === "install" ? 0.8 + 0.16 * part
        : ev.phase !== "add" && ev.phase !== "remove" ? 0
        : /^(?:checking|loading)\b/.test(String(ev.what || "")) ? 0.55
        : 0.6 + 0.36 * part;
    return Math.max(was, at);
}

/**
 * @param {{ change: Change, name: string, openable: boolean, result: { ok?: boolean, unknown?: boolean, partial?: boolean, reason?: string } | null, size?: string, error?: string }} o
 * @returns {{ ok: boolean, title: string, sub: string, act: "open" | "done" | "details" }}
 */
export function endingOf(o) {
    const r = o.result || {};
    if (!r.ok || r.unknown) return {
        ok: false,
        title: (o.change.op === "add" ? "Couldn’t install " : "Couldn’t remove ") + o.name,
        sub: r.unknown ? "It stopped before it finished" : brief(o.error) || brief(r.reason) || "Details say why, and what to try",
        act: "details"
    };
    if (o.change.op === "remove") return { ok: true, title: o.name + " removed", sub: "Your own files weren’t touched", act: "done" };
    const installed = "Installed" + (o.size ? " · " + o.size : "");
    return o.openable ? { ok: true, title: o.name + " is ready", sub: installed, act: "open" }
        : { ok: true, title: o.name + " installed", sub: o.size || "Ready to use", act: "done" };
}

/** @param {string | undefined} s */
function brief(s) {
    return s && s.length <= 48 && !/\blog\b/.test(s) ? s : "";
}

/** @param {string} s */
function plain(s) {
    return String(s || "").toLowerCase().replace(/[^a-z0-9]/g, "");
}

/**
 * @param {{ name: string, app?: string, icon?: string, aur?: boolean, installed?: boolean }} p
 * @param {Array<{ name: string, icon?: string, flatpak?: boolean }>} hits
 * @returns {{ app: string, icon: string }}
 */
export function pictureOf(p, hits) {
    if (p.app || p.icon) return { app: p.app || "", icon: p.icon || "" };
    if (p.aur) return { app: "", icon: "" };
    const twin = hits.find(h => h.flatpak && h.icon && plain(h.name) === plain(p.name));
    return { app: "", icon: twin?.icon || "" };
}
