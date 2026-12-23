// @ts-check

/** @param {string} text */
export function minutes(text) {
    const m = /^([01]\d|2[0-3]):([0-5]\d)$/.exec(String(text));
    return m ? Number(m[1]) * 60 + Number(m[2]) : -1;
}

/**
 * @param {Date} now
 * @param {string} from
 * @param {string} until
 */
export function windowStart(now, from, until) {
    const f = minutes(from), t = minutes(until), m = now.getHours() * 60 + now.getMinutes();
    if (f < 0 || t < 0 || f === t) return 0;
    if (!(f < t ? m >= f && m < t : m >= f || m < t)) return 0;
    const start = new Date(now);
    start.setHours(Math.floor(f / 60), f % 60, 0, 0);
    if (m < f) start.setDate(start.getDate() - 1);
    return start.getTime();
}

/**
 * @param {Date} now
 * @param {string} from
 * @param {string} until
 */
export function untilEdge(now, from, until) {
    const m = now.getHours() * 60 + now.getMinutes();
    const waits = [minutes(from), minutes(until)].filter(x => x >= 0).map(x => (x - m + 1440) % 1440 || 1440);
    if (!waits.length) return 0;
    return Math.min(...waits) * 60000 - now.getSeconds() * 1000 - now.getMilliseconds();
}

/**
 * @param {{ dnd: boolean, own: boolean, handled: number }} was
 * @param {boolean} on
 * @param {Date} now
 * @param {string} from
 * @param {string} until
 */
export function step(was, on, now, from, until) {
    const start = on ? windowStart(now, from, until) : 0;
    if (!start) return { dnd: was.own ? false : was.dnd, own: false, handled: on ? was.handled : 0 };
    if (was.handled === start) return was;
    return { dnd: true, own: was.own || !was.dnd, handled: start };
}
