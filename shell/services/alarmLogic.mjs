// @ts-check

export const SNOOZE_MIN = 9;
export const STALE_MS = 3600000;

/**
 * @typedef {{ id: number, label: string, hour: number, minute: number, at: number, on: boolean, snoozed?: boolean }} Alarm
 */

/** @param {number} hour @param {number} minute @param {number} now @returns {number} */
export function nextAt(hour, minute, now) {
    const d = new Date(now);
    d.setHours(hour, minute, 0, 0);
    if (d.getTime() <= now) d.setDate(d.getDate() + 1);
    return d.getTime();
}

/** @param {unknown} input @param {number} now @returns {{ at: number, label: string, hour: number, minute: number } | null} */
export function parse(input, now) {
    const m = /^(?:alarm\s+)?(?:at\s+)?(\d{1,2})(?::(\d{2}))?\s*(am|pm)?\b\s*(.*)$/i.exec(String(input || "").trim());
    if (!m) return null;
    let h = +m[1];
    const min = +(m[2] || 0);
    const ap = (m[3] || "").toLowerCase();
    if (h > 23 || min > 59 || (ap && (h < 1 || h > 12))) return null;
    if (ap === "pm" && h < 12) h += 12;
    if (ap === "am" && h === 12) h = 0;
    return { at: nextAt(h, min, now), label: m[4].trim() || "Alarm", hour: h, minute: min };
}

/** @param {number} h12 @param {boolean} pm @returns {number} */
export function to24(h12, pm) {
    const h = ((Math.round(h12) % 12) + 12) % 12;
    return pm ? h + 12 : h;
}

/** @param {number} h24 @returns {{ h12: number, pm: boolean }} */
export function to12(h24) {
    const h = ((Math.round(h24) % 24) + 24) % 24;
    return { h12: h % 12 === 0 ? 12 : h % 12, pm: h >= 12 };
}

/** @param {any} a @param {number} now @returns {Alarm} */
export function normalize(a, now) {
    const at = +a.at || now;
    const d = new Date(at);
    const hour = Number.isInteger(a.hour) ? a.hour : d.getHours();
    const minute = Number.isInteger(a.minute) ? a.minute : d.getMinutes();
    const out = { id: +a.id || at, label: String(a.label || "Alarm"), hour, minute, at, on: a.on !== false };
    if (a.snoozed) Object.assign(out, { snoozed: true });
    return out;
}

/** @param {Alarm[]} list @returns {Alarm[]} */
export function order(list) {
    return list.slice().sort((x, y) => (x.on === y.on ? 0 : x.on ? -1 : 1) || x.at - y.at || x.id - y.id);
}

/** @param {Alarm[]} list @param {number} hour @param {number} minute @param {string} name @param {number} now @returns {Alarm[]} */
export function add(list, hour, minute, name, now) {
    const a = { id: now, label: String(name || "").trim() || "Alarm", hour, minute, at: nextAt(hour, minute, now), on: true };
    return order([...list.filter(x => x.id !== now), a]);
}

/** @param {Alarm[]} list @param {number} id @param {boolean} on @param {number} now @returns {Alarm[]} */
export function setOn(list, id, on, now) {
    return order(list.map(a => {
        if (a.id !== id) return a;
        const out = Object.assign({}, a, { on, at: on ? nextAt(a.hour, a.minute, now) : a.at });
        delete out.snoozed;
        return out;
    }));
}

/** @param {Alarm[]} list @param {number} id @returns {Alarm[]} */
export function stop(list, id) {
    return order(list.map(a => {
        if (a.id !== id) return a;
        const out = Object.assign({}, a, { on: false });
        delete out.snoozed;
        return out;
    }));
}

/** @param {Alarm[]} list @param {number} id @param {number} mins @param {number} now @returns {Alarm[]} */
export function snooze(list, id, mins, now) {
    return order(list.map(a => a.id === id ? Object.assign({}, a, { on: true, snoozed: true, at: now + mins * 60000 }) : a));
}

/** @param {Alarm[]} list @param {number} id @param {string} name @returns {Alarm[]} */
export function rename(list, id, name) {
    return list.map(a => a.id === id ? Object.assign({}, a, { label: String(name || "").trim() || "Alarm" }) : a);
}

/** @param {Alarm[]} list @returns {Alarm | null} */
export function next(list) {
    return order(list).find(a => a.on) || null;
}

/** @param {Alarm[]} list @param {number} now @param {number} ringingId @returns {{ due: Alarm | null, stale: Alarm[] }} */
export function check(list, now, ringingId) {
    const on = list.filter(a => a.on && a.id !== ringingId);
    const stale = on.filter(a => now - a.at >= STALE_MS);
    const due = on.find(a => a.at <= now && now - a.at < STALE_MS) || null;
    return { due, stale };
}
