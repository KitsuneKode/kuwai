// @ts-check
const entry = /^([A-Za-z0-9._-]{1,96})=(standard|adaptive|smooth)$/;

/** @param {string[]} entries */
export function perScreen(entries) {
    /** @type {Record<string, string>} */
    const map = Object.create(null);
    for (const value of entries) {
        const match = entry.exec(value);
        if (match) map[match[1]] = match[2];
    }
    return map;
}

/** @param {string[]} entries @param {string} name @param {string} mode */
export function change(entries, name, mode) {
    if (!/^[A-Za-z0-9._-]{1,96}$/.test(name)) return entries;
    const map = perScreen(entries);
    if (mode === "follow") delete map[name];
    else if (entry.test(name + "=" + mode)) map[name] = mode;
    else return entries;
    return Object.keys(map).sort().map(key => key + "=" + map[key]);
}

/** @param {number} scale @param {string} size */
export function scales(scale, size) {
    const choices = [1, 1.25, 1.5, 2];
    const qhd = /^(2560\s*×\s*1440|1440\s*×\s*2560)$/.test(size);
    if (qhd || Math.abs(scale - 4/3) < 0.0001) choices.push(4/3);
    if (!choices.some(n => Math.abs(scale - n) < 0.0001)) choices.push(scale);
    return choices.sort((a, b) => a - b).map(n => ({
        id: String(n),
        label: (n === 4/3 ? "1⅓" : String(Number(n.toFixed(3)))) + "×",
    }));
}

/** @param {string} size @param {number} scale */
export function workspace(size, scale) {
    const dims = /^(\d+)\s*×\s*(\d+)$/.exec(size);
    if (!dims || !(scale > 0) || !Number.isFinite(scale)) return "";
    return Math.round(Number(dims[1]) / scale) + " × " + Math.round(Number(dims[2]) / scale);
}

/** @param {number} hz */
export function frameTime(hz) {
    if (!(hz > 0) || !Number.isFinite(hz)) return "";
    return Number((1000 / hz).toFixed(2)) + " ms per frame";
}
