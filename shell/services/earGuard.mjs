// @ts-check

export const LOUD_THRESHOLD = 0.75;
export const SUMMARY_DAYS = 7;

/**
 * @typedef {{ day: string, minutes: number, loudMinutes: number, levelSum: number, devices: Record<string, number> }} ListeningDay
 * @typedef {{ version: number, days: ListeningDay[] }} ListeningSummary
 */

/**
 * @param {{
 *   sinkName?: string,
 *   worn?: boolean,
 *   volume?: number,
 *   muted?: boolean,
 *   playing?: boolean,
 *   ignoredSinks?: Record<string, boolean> | null,
 *   warnedSinks?: Record<string, number | boolean> | null,
 *   threshold?: number
 * }} [opts]
 * @returns {boolean}
 */
export function shouldWarn({
    sinkName = "",
    worn = false,
    volume = 0,
    muted = false,
    playing = false,
    ignoredSinks = null,
    warnedSinks = null,
    threshold = LOUD_THRESHOLD,
} = {}) {
    if (!playing || muted || !sinkName || !worn) return false;
    if (ignoredSinks && ignoredSinks[sinkName]) return false;
    if (warnedSinks && warnedSinks[sinkName]) return false;
    return Number(volume) >= threshold;
}

/** @param {number} ts @returns {string} */
export function dayKey(ts) {
    const d = new Date(ts);
    const y = d.getFullYear();
    const m = String(d.getMonth() + 1).padStart(2, "0");
    const day = String(d.getDate()).padStart(2, "0");
    return `${y}-${m}-${day}`;
}

/** @returns {ListeningSummary} */
export function emptySummary() {
    return { version: 1, days: [] };
}

/** @param {string} text @returns {ListeningSummary} */
export function parseSummary(text) {
    let doc = null;
    try { doc = JSON.parse(text); } catch (e) { return emptySummary(); }
    if (!doc || typeof doc !== "object" || !Array.isArray(doc.days)) return emptySummary();
    /** @type {ListeningDay[]} */
    const days = [];
    for (const entry of doc.days) {
        if (!entry || typeof entry.day !== "string" || !/^\d{4}-\d{2}-\d{2}$/.test(entry.day)) continue;
        const minutes = Math.max(0, Math.round(Number(entry.minutes) || 0));
        const loudMinutes = Math.max(0, Math.min(minutes, Math.round(Number(entry.loudMinutes) || 0)));
        const levelSum = Math.max(0, Number(entry.levelSum) || 0);
        /** @type {Record<string, number>} */
        const devices = {};
        if (entry.devices && typeof entry.devices === "object") {
            for (const [k, v] of Object.entries(entry.devices)) {
                const mins = Math.max(0, Math.round(Number(v) || 0));
                if (k && mins > 0) devices[String(k).slice(0, 80)] = mins;
            }
        }
        days.push({ day: entry.day, minutes, loudMinutes, levelSum, devices });
    }
    return { version: 1, days: days.slice(-SUMMARY_DAYS) };
}

/**
 * @param {ListeningSummary} summary
 * @param {{ enabled: boolean, worn: boolean, playing: boolean, muted: boolean, volume: number, deviceTitle?: string, now: number, minutes?: number }} sample
 * @returns {ListeningSummary}
 */
export function recordListening(summary, sample) {
    if (!sample || !sample.enabled || !sample.worn || !sample.playing || sample.muted) return summary;
    const mins = Math.max(1, Math.round(Number(sample.minutes) || 1));
    const vol = Math.max(0, Math.min(1, Number(sample.volume) || 0));
    const key = dayKey(sample.now);
    const prevDays = Array.isArray(summary && summary.days) ? summary.days : [];
    const nextDays = prevDays.map(d => ({
        day: d.day,
        minutes: d.minutes,
        loudMinutes: d.loudMinutes,
        levelSum: d.levelSum,
        devices: Object.assign({}, d.devices)
    }));
    let bucket = nextDays.find(d => d.day === key);
    if (!bucket) {
        bucket = { day: key, minutes: 0, loudMinutes: 0, levelSum: 0, devices: {} };
        nextDays.push(bucket);
    }
    bucket.minutes += mins;
    if (vol >= LOUD_THRESHOLD) bucket.loudMinutes += mins;
    bucket.levelSum = Math.round((bucket.levelSum + vol * mins) * 100) / 100;
    const dev = String(sample.deviceTitle || "").trim().slice(0, 80);
    if (dev) bucket.devices[dev] = (bucket.devices[dev] || 0) + mins;
    nextDays.sort((a, b) => a.day.localeCompare(b.day));
    return { version: 1, days: nextDays.slice(-SUMMARY_DAYS) };
}

/** @param {number} minutes @returns {string} */
export function formatDuration(minutes) {
    const m = Math.max(0, Math.round(Number(minutes) || 0));
    if (m < 60) return m + " min";
    const h = Math.floor(m / 60);
    const rem = m % 60;
    return rem ? `${h} h ${rem} min` : `${h} h`;
}

/**
 * @param {ListeningSummary} summary
 * @param {number} now
 * @returns {{ todayMinutes: number, weekMinutes: number, weekLoudMinutes: number, avgPct: number, headline: string, detail: string }}
 */
export function describeSummary(summary, now) {
    const days = Array.isArray(summary && summary.days) ? summary.days : [];
    const todayKey = dayKey(now);
    const today = days.find(d => d.day === todayKey);
    const todayMinutes = today ? today.minutes : 0;
    let weekMinutes = 0;
    let weekLoudMinutes = 0;
    let levelSum = 0;
    /** @type {Record<string, number>} */
    const totals = {};
    for (const d of days) {
        weekMinutes += d.minutes;
        weekLoudMinutes += d.loudMinutes;
        levelSum += d.levelSum;
        for (const [k, v] of Object.entries(d.devices || {})) totals[k] = (totals[k] || 0) + v;
    }
    if (weekMinutes === 0) {
        return {
            todayMinutes: 0,
            weekMinutes: 0,
            weekLoudMinutes: 0,
            avgPct: 0,
            headline: "No headphone listening recorded yet",
            detail: "Only tracks audio played on headphones, earbuds and hearing aids."
        };
    }
    const avgPct = Math.round((levelSum / weekMinutes) * 100);
    const tone = weekLoudMinutes === 0 ? "all moderate"
        : weekLoudMinutes <= 15 ? formatDuration(weekLoudMinutes) + " loud"
        : formatDuration(weekLoudMinutes) + " above 75%";
    const topDevice = Object.entries(totals).sort((a, b) => b[1] - a[1])[0];
    const headline = todayMinutes > 0
        ? "Today: " + formatDuration(todayMinutes) + " · 7 days: " + formatDuration(weekMinutes)
        : "Last 7 days: " + formatDuration(weekMinutes);
    const detail = ["Average " + avgPct + "%", tone, topDevice ? "mostly " + topDevice[0] : ""].filter(x => x).join(" · ");
    return { todayMinutes, weekMinutes, weekLoudMinutes, avgPct, headline, detail };
}
