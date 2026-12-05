// @ts-check

export const MAX_DOTS = 3;

/** @param {Date} a @param {Date} b @returns {boolean} */
export function sameDay(a, b) {
    return a.getFullYear() === b.getFullYear() && a.getMonth() === b.getMonth() && a.getDate() === b.getDate();
}

/** @param {Date} d @param {number} n @returns {Date} */
export function addDays(d, n) {
    return new Date(d.getFullYear(), d.getMonth(), d.getDate() + n);
}

/** @param {Date} d @returns {Date} */
export function monthOf(d) {
    return new Date(d.getFullYear(), d.getMonth(), 1);
}

/** @param {Date} a @param {Date} b @returns {boolean} */
export function sameMonth(a, b) {
    return a.getFullYear() === b.getFullYear() && a.getMonth() === b.getMonth();
}

/** @param {Date} first @param {number} lead @returns {Date[]} */
export function gridDays(first, lead) {
    const start = addDays(first, -lead);
    const out = [];
    for (let i = 0; i < 42; i++) out.push(addDays(start, i));
    return out;
}

/** @param {Date} month @param {Date} selected @param {number} n @returns {{ month: Date, selected: Date }} */
export function shiftMonth(month, selected, n) {
    const m = new Date(month.getFullYear(), month.getMonth() + n, 1);
    const last = new Date(m.getFullYear(), m.getMonth() + 1, 0).getDate();
    return { month: m, selected: new Date(m.getFullYear(), m.getMonth(), Math.min(selected.getDate(), last)) };
}

/** @param {Date} month @param {Date} d @returns {{ month: Date, selected: Date }} */
export function selectDay(month, d) {
    return { month: sameMonth(month, d) ? month : monthOf(d), selected: d };
}

/** @param {Date} d @returns {number} */
export function isoWeek(d) {
    const t = new Date(Date.UTC(d.getFullYear(), d.getMonth(), d.getDate()));
    const day = t.getUTCDay() || 7;
    t.setUTCDate(t.getUTCDate() + 4 - day);
    const y0 = new Date(Date.UTC(t.getUTCFullYear(), 0, 1));
    return Math.ceil(((t.getTime() - y0.getTime()) / 86400000 + 1) / 7);
}

/**
 * @typedef {"left" | "right" | "up" | "down" | "prevMonth" | "nextMonth" | "today"} CalendarMove
 * @param {CalendarMove} move @param {Date} month @param {Date} selected @param {Date} today
 * @returns {{ month: Date, selected: Date }}
 */
export function navigate(move, month, selected, today) {
    switch (move) {
    case "left": return selectDay(month, addDays(selected, -1));
    case "right": return selectDay(month, addDays(selected, 1));
    case "up": return selectDay(month, addDays(selected, -7));
    case "down": return selectDay(month, addDays(selected, 7));
    case "prevMonth": return shiftMonth(month, selected, -1);
    case "nextMonth": return shiftMonth(month, selected, 1);
    case "today": return selectDay(month, today);
    }
    return { month, selected };
}

/** @param {number} count @returns {{ dots: number, count: string }} */
export function marks(count) {
    if (!(count > 0)) return { dots: 0, count: "" };
    if (count <= MAX_DOTS) return { dots: count, count: "" };
    return { dots: 0, count: String(count) };
}

/**
 * @typedef {{ start: number, end: number, title?: string, allDay?: boolean }} DayEvent
 * @param {DayEvent} e @param {number} now @returns {"now" | "past" | "allDay" | "later"}
 */
export function tone(e, now) {
    if (e.allDay) return "allDay";
    if (e.end <= now) return "past";
    if (e.start <= now) return "now";
    return "later";
}

/** @param {DayEvent[]} events @param {Date} day @returns {DayEvent[]} */
export function eventsOn(events, day) {
    const a = new Date(day.getFullYear(), day.getMonth(), day.getDate()).getTime(), b = a + 86400000;
    return events.filter(e => e.start < b && e.end > a);
}

/** @param {DayEvent[]} events @param {Date[]} days @returns {number[]} */
export function countsFor(events, days) {
    return days.map(d => eventsOn(events, d).length);
}
