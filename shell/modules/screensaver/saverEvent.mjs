// @ts-check

export const windowMs = 24 * 3600000;
export const soonMins = 60;

/** @typedef {{ start: number, call?: string }} SaverEvent */
/** @typedef {{ at: string, dayOffset: number, tomorrow: string, named: string }} LineWords */

/** @param {SaverEvent} event @param {number} now @param {LineWords} o @returns {{ name: string, when: string, call: boolean }} */
export function line(event, now, o) {
    const mins = Math.max(1, Math.ceil((event.start - now) / 60000));
    const soon = mins < soonMins;
    const later = o.dayOffset >= 1;
    const call = !!(event.call && String(event.call).trim());
    if (o.named) {
        const when = soon ? "in " + mins + " min" : later ? o.tomorrow + " " + o.at : o.at;
        return { name: o.named, when: " · " + when, call };
    }
    const when = soon ? "in " + mins + " min" : later ? o.tomorrow.toLowerCase() + " at " + o.at : "at " + o.at;
    return { name: "Next event", when: " " + when, call };
}

/** @param {string} choice @param {boolean} locked @returns {"desktop" | "lock" | ""} */
export function namePlace(choice, locked) {
    if (choice !== "title") return "";
    return locked ? "lock" : "desktop";
}
