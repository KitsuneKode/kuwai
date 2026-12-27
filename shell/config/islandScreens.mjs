export const VALID = {
    look: ["minimal", "hidden", "full"],
    shape: ["notch", "floating"],
    split: ["on", "off"],
    activities: ["all", "focused", "quiet"]
};

const SCREEN_RE = /^[A-Za-z0-9._-]{1,64}$/;

export function parse(list) {
    const out = Object.create(null);
    if (!Array.isArray(list)) return out;
    for (let i = 0; i < list.length; i++) {
        const raw = list[i];
        if (typeof raw !== "string") continue;
        const colon = raw.indexOf(":");
        const eq = raw.indexOf("=", colon + 1);
        if (colon <= 0 || eq <= colon + 1) continue;
        const screen = raw.slice(0, colon);
        const key = raw.slice(colon + 1, eq);
        const val = raw.slice(eq + 1);
        if (!SCREEN_RE.test(screen)) continue;
        const allowed = VALID[key];
        if (!allowed || allowed.indexOf(val) < 0) continue;
        if (!out[screen]) out[screen] = Object.create(null);
        out[screen][key] = val;
    }
    return out;
}

export function serialize(map) {
    const entries = [];
    const screens = Object.keys(map || {}).sort();
    for (let i = 0; i < screens.length; i++) {
        const screen = screens[i];
        if (!SCREEN_RE.test(screen)) continue;
        const obj = map[screen];
        if (!obj || typeof obj !== "object") continue;
        const keys = Object.keys(obj).sort();
        for (let j = 0; j < keys.length; j++) {
            const k = keys[j];
            const v = obj[k];
            const allowed = VALID[k];
            if (!allowed || allowed.indexOf(v) < 0) continue;
            entries.push(screen + ":" + k + "=" + v);
        }
    }
    return entries;
}

export function setOverride(list, screenName, field, value) {
    if (!SCREEN_RE.test(String(screenName || ""))) return Array.isArray(list) ? list.slice() : [];
    const map = parse(list);
    const allowed = VALID[field];
    if (!allowed) return serialize(map);
    if (value === null || value === undefined || value === "" || value === "default") {
        if (map[screenName]) {
            delete map[screenName][field];
            if (Object.keys(map[screenName]).length === 0) delete map[screenName];
        }
    } else if (allowed.indexOf(value) >= 0) {
        if (!map[screenName]) map[screenName] = Object.create(null);
        map[screenName][field] = value;
    }
    return serialize(map);
}

export function clearScreen(list, screenName) {
    const map = parse(list);
    delete map[String(screenName || "")];
    return serialize(map);
}

export function resolve(screenName, globalCfg, list) {
    const g = globalCfg || {};
    const map = parse(list);
    const ov = (screenName && map[screenName]) ? map[screenName] : Object.create(null);
    const globalRest = g.islandRest || "minimal";
    const globalTucked = !!g.islandTucked;
    const globalLook = globalTucked ? "hidden" : (globalRest === "full" ? "full" : "minimal");
    const look = ov.look || globalLook;
    const rest = ov.look ? (ov.look === "full" ? "full" : "minimal") : globalRest;
    const tucked = ov.look ? ov.look === "hidden" : globalTucked;
    const shape = ov.shape || (g.islandStyle === "floating" ? "floating" : "notch");
    const split = ov.split ? ov.split === "on" : (g.islandSplit !== false);
    const activities = ov.activities || (g.onlyNeeded ? "focused" : "all");
    const overrides = Object.assign({}, ov);
    return {
        look: look,
        rest: rest,
        tucked: tucked,
        shape: shape,
        notch: shape === "notch",
        split: split,
        activities: activities,
        overrides: overrides,
        customized: Object.keys(overrides).length > 0
    };
}

export function showActivities(activities, focusedHere) {
    return activities === "all" || (activities === "focused" && !!focusedHere);
}

export function nextActivities(current) {
    const order = VALID.activities;
    const idx = order.indexOf(current);
    return order[(idx + 1) % order.length];
}
