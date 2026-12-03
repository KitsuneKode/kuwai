const RUNS_WHEN_OPENED = /\.(desktop|sh|bash|zsh|fish|csh|ksh|command|run|bin|appimage|exe|msi|bat|cmd|com|jar|x86_64|flatpakref|flatpakrepo|deb|rpm|pkg)$/i;

function segments(path) {
    const parts = String(path).split("/").filter(p => p !== "" && p !== ".");
    return parts.indexOf("..") >= 0 ? null : parts;
}

export function fileUri(path) {
    return "file://" + String(path).split("/").map(encodeURIComponent).join("/");
}

export function chipPath(raw, sandboxDir, home) {
    const p = String(raw === undefined || raw === null ? "" : raw).trim();
    const box = segments(sandboxDir || "");
    if (!p || /[\0\r\n]/.test(p) || !box || !box.length || !String(sandboxDir).startsWith("/")) return "";
    let parts;
    if (p.startsWith("/work/") || p === "/work" || !/^[/~]/.test(p)) {
        let rel = p;
        if (p.startsWith("/work")) {
            const bits = p.split("/");
            rel = bits.slice(bits[2] === box[box.length - 1] ? 3 : 2).join("/");
        }
        const inner = segments(rel);
        if (!inner || !inner.length) return "";
        parts = box.concat(inner);
    } else {
        if (/^~[^/]/.test(p)) return "";
        const homeParts = p.startsWith("~") ? segments(home || "") : [];
        if (!homeParts || (p.startsWith("~") && (!homeParts.length || !String(home).startsWith("/")))) return "";
        const rest = segments(p.replace(/^~/, ""));
        if (!rest || !rest.length) return "";
        parts = homeParts.concat(rest);
    }
    if (RUNS_WHEN_OPENED.test(parts[parts.length - 1])) return "";
    return "/" + parts.join("/");
}

export function chipUri(raw, sandboxDir, home) {
    const path = chipPath(raw, sandboxDir, home);
    return path ? fileUri(path) : "";
}
