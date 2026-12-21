// @ts-check
import { parse as seconds } from "./timerLogic.mjs";

const day = "(today|tomorrow|(?:next )?(?:sun(?:day)?|mon(?:day)?|tue(?:sday)?|wed(?:nesday)?|thu(?:rsday)?|fri(?:day)?|sat(?:urday)?)|\\d{4}-\\d{2}-\\d{2})";
const clock = "(\\d{1,2})(?::(\\d{2}))?\\s*(am|pm)?";
const dateTime = "(?:" + day + " )?(at )?" + clock + "(?: (tomorrow))?";
const prefix = new RegExp("^" + dateTime + "(?: (.*))?$", "i");
const suffix = new RegExp("^(.+?) " + dateTime + "$", "i");
const duration = "((?:\\d+(?:\\.\\d+)? *(?:hours?|hrs?|h|minutes?|mins?|m|seconds?|secs?|s) *)+)";
const later = new RegExp("^in " + duration + "(?: (.*))?$", "i");
const after = new RegExp("^(.+?) in " + duration + "$", "i");

/**
 * @param {unknown} input
 * @param {Date} [now]
 * @returns {{ at: number, text: string } | null}
 */
export function parse(input, now = new Date()) {
    const s = String(input || "").trim().replace(/\s+/g, " ").replace(/^remind(?: me)? /i, "");
    const first = later.exec(s), last = after.exec(s);
    if (first || last) {
        const delta = seconds(first ? first[1] : (last ? last[2] : ""));
        const at = new Date(now.getTime() + delta * 1000).getTime();
        const text = first ? (first[2] || "").replace(/^to /i, "") : (last ? last[1] : "");
        return delta > 0 && Number.isFinite(at) ? { at, text: text || "Reminder" } : null;
    }
    const head = prefix.exec(s);
    const tail = head && (head[1] || !head[7]) ? null : suffix.exec(s);
    const trailing = !!(tail && (tail[2] || tail[3] || tail[5] || tail[6] || tail[7]));
    const match = trailing && tail ? tail.slice(2) : head && head.slice(1);
    if (!match) return null;
    const [date, , hour, minute, meridiem, tomorrow, body] = match;
    if (date && tomorrow) return null;
    const rawWhen = (date || tomorrow || "").toLowerCase();
    const forcedNext = rawWhen.indexOf("next ") === 0;
    const when = forcedNext ? rawWhen.slice(5) : rawWhen;
    const min = Number(minute || 0);
    let h = Number(hour);
    if (min > 59 || h > 23 || (meridiem && (h < 1 || h > 12))) return null;
    if (meridiem) h = h % 12 + (meridiem.toLowerCase() === "pm" ? 12 : 0);
    const d = new Date(now);
    const weekday = ["sun", "mon", "tue", "wed", "thu", "fri", "sat"].indexOf(when.slice(0, 3));
    if (weekday >= 0) {
        let deltaDays = (weekday - d.getDay() + 7) % 7;
        if (forcedNext && deltaDays === 0) deltaDays = 7;
        d.setDate(d.getDate() + deltaDays);
    } else if (when === "tomorrow") d.setDate(d.getDate() + 1);
    else if (when.includes("-")) {
        const [y, m, dayOfMonth] = when.split("-").map(Number);
        d.setFullYear(y, m - 1, dayOfMonth);
        if (d.getMonth() !== m - 1 || d.getDate() !== dayOfMonth) return null;
    }
    d.setHours(h, min, 0, 0);
    if (!when && !meridiem && h < 12 && d <= now) d.setHours(h + 12);
    if (d <= now && (!when || weekday >= 0)) {
        d.setDate(d.getDate() + (weekday >= 0 ? 7 : 1));
        d.setHours(h, min);
    }
    if (!(d > now) || (when && d.getHours() !== h)) return null;
    const text = trailing && tail ? tail[1] : (body || "").replace(/^to /i, "");
    return { at: d.getTime(), text: text || "Reminder" };
}
