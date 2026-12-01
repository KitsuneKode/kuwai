// @ts-check

const STANDALONE_CODE = /^%[fFuUdDnNickvm]$/;
const ENV_ASSIGN = /^[A-Za-z_][A-Za-z0-9_]*=/;

/** @param {unknown} dir @param {string} home */
export function safeDir(dir, home) {
    let d = String(dir || "").trim();
    if (d.startsWith("~/")) d = home + d.slice(1);
    else if (d === "~") d = home;
    return d.startsWith("/") ? d : home;
}

/** @param {unknown} dir @param {string} home */
export function workingDirectoryProp(dir, home) {
    const raw = String(dir || "").trim();
    const wd = safeDir(raw, home);
    return raw ? "-" + wd : wd;
}

/** @param {unknown} list @returns {string[]} */
export function argList(list) {
    if (list == null || typeof list !== "object") return [];
    const n = /** @type {{ length?: unknown }} */ (list).length;
    if (typeof n !== "number" || n < 0) return [];
    return Array.from(/** @type {ArrayLike<unknown>} */ (list), String);
}

/** @param {unknown} list @param {{ name?: string, icon?: string, id?: string }} [meta] */
export function cleanExecArgs(list, meta) {
    const args = argList(list);
    const name = meta && meta.name ? String(meta.name) : "";
    const icon = meta && meta.icon ? String(meta.icon) : "";
    const id = meta && meta.id ? String(meta.id) : "";
    /** @type {string[]} */
    const out = [];
    for (let i = 0; i < args.length; i++) {
        const raw = args[i];
        if (STANDALONE_CODE.test(raw)) {
            if (raw === "%c" && name) out.push(name);
            else if (raw === "%k" && id) out.push(id);
            else if (raw === "%i" && icon) out.push("--icon", icon);
            continue;
        }
        const s = raw.replace(/%%|%[fFuUdDnNickvm]/g, m => {
            if (m === "%%") return "%";
            if (m === "%c") return name;
            if (m === "%k") return id;
            return "";
        });
        if (s !== "") out.push(s);
    }
    let firstCmd = 0;
    while (firstCmd < out.length && ENV_ASSIGN.test(out[firstCmd])) firstCmd++;
    if (firstCmd > 0 && firstCmd < out.length) return ["env"].concat(out);
    return out;
}
