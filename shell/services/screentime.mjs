// @ts-check

/**
 * @typedef {{ active: number, idle: number, locked: number, sleep: number, paused: number, agent: number }} ScreenStates
 * @typedef {{ score: number, productiveSeconds: number, deepSeconds: number, deepBlocks: number, longestSeconds: number, longestApp: string, peakHour: number | null }} ScreenFocus
 * @typedef {{ provider: string, label: string, seconds: number }} ScreenAgent
 * @typedef {{ key: string, label: string, category: string, seconds: number, limitSeconds: number, overLimit: boolean }} ScreenAppEntry
 * @typedef {{ bucketUtcUs: number, hour: number, offset: string, seconds: number, agentSeconds: number, byCategory: Record<string, number> }} ScreenHour
 * @typedef {{ date: string, label: string, seconds: number, agentSeconds: number, idleSeconds: number, byCategory: Record<string, number>, switches: number, pickups: number, gapCount: number }} ScreenWeekDay
 * @typedef {{
 *   date: string, zone: string, totalSeconds: number, dailyAverageSeconds: number,
 *   deltaVsAvgPct: number | null, sameTime?: boolean, states: ScreenStates, agents: ScreenAgent[],
 *   focus: ScreenFocus, switches: number, pickups: number, apps: ScreenAppEntry[],
 *   categories: Record<string, unknown>, hours: ScreenHour[], gaps: unknown[]
 * }} ScreenDay
 * @typedef {{
 *   zone: string, recordedDays?: number, averageDays?: number, days: ScreenWeekDay[], totalSeconds: number,
 *   dailyAverageSeconds: number, states: ScreenStates, agents: ScreenAgent[],
 *   focus: ScreenFocus, switches: number, pickups: number, apps: ScreenAppEntry[]
 * }} ScreenWeek
 * @typedef {{
 *   key: string, label: string, category: string, date: string, zone: string,
 *   limitSeconds: number, overLimit: boolean, todaySeconds: number, weekSeconds: number,
 *   dailyAverageSeconds: number, sessionCount: number,
 *   todaySessions: { startLabel: string, endLabel: string, durationS: number, durationText: string }[],
 *   hours: { hour: number, seconds: number }[],
 *   days: { date: string, label: string, seconds: number }[]
 * }} ScreenAppDetail
 */

/** @type {Record<string, { label: string, tone: string }>} */
const CATEGORY_META = {
    development: { label: "Development", tone: "accent" },
    design: { label: "Design", tone: "indigo" },
    browsing: { label: "Browsing", tone: "cyan" },
    communication: { label: "Communication", tone: "green" },
    writing: { label: "Writing", tone: "mint" },
    media: { label: "Media", tone: "pink" },
    gaming: { label: "Gaming", tone: "orange" },
    utilities: { label: "Utilities", tone: "gray" },
    uncategorized: { label: "Other", tone: "gray" },
};

export const CATEGORY_OPTIONS = [
    "development", "browsing", "design", "communication",
    "writing", "media", "gaming", "utilities",
].map(id => ({ id, label: CATEGORY_META[id].label, tone: CATEGORY_META[id].tone }));

export const LIMIT_PRESETS = [
    { id: "off", label: "Off", seconds: 0 },
    { id: "30m", label: "30m", seconds: 1800 },
    { id: "1h", label: "1h", seconds: 3600 },
    { id: "2h", label: "2h", seconds: 7200 },
    { id: "4h", label: "4h", seconds: 14400 },
];

const DAYS = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"];
const MONTHS = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"];

/** @returns {ScreenStates} */
export function emptyStates() {
    return { active: 0, idle: 0, locked: 0, sleep: 0, paused: 0, agent: 0 };
}

/** @returns {ScreenFocus} */
export function emptyFocus() {
    return { score: 0, productiveSeconds: 0, deepSeconds: 0, deepBlocks: 0, longestSeconds: 0, longestApp: "", peakHour: null };
}

/** @returns {ScreenDay} */
export function emptyDay() {
    return {
        date: "", zone: "", totalSeconds: 0, dailyAverageSeconds: 0, deltaVsAvgPct: null,
        states: emptyStates(), agents: [], focus: emptyFocus(), switches: 0, pickups: 0,
        apps: [], categories: {}, hours: [], gaps: [],
    };
}

/** @returns {ScreenWeek} */
export function emptyWeek() {
    return {
        zone: "", days: [], totalSeconds: 0, dailyAverageSeconds: 0,
        states: emptyStates(), agents: [], focus: emptyFocus(), switches: 0, pickups: 0, apps: [],
    };
}

/** @returns {ScreenAppDetail} */
export function emptyApp() {
    return {
        key: "", label: "", category: "uncategorized", date: "", zone: "",
        limitSeconds: 0, overLimit: false, todaySeconds: 0, weekSeconds: 0,
        dailyAverageSeconds: 0, sessionCount: 0, todaySessions: [], hours: [], days: [],
    };
}

/** @param {{ failed?: boolean, ready?: boolean, paused?: boolean, totalSeconds: number, appCount: number }} state @returns {"error" | "loading" | "paused" | "empty" | "ready"} */
export function viewState({ failed, ready, paused, totalSeconds, appCount }) {
    if (failed) return "error";
    if (!ready) return "loading";
    if (paused && !(totalSeconds > 0)) return "paused";
    if (!(totalSeconds > 0) || !(appCount > 0)) return "empty";
    return "ready";
}

/** @param {unknown} seconds @returns {string} */
export function formatDuration(seconds) {
    const s = Math.max(0, Math.round(Number(seconds) || 0));
    if (s === 0) return "0m";
    if (s < 60) return "< 1m";
    const totalMin = Math.floor(s / 60);
    const h = Math.floor(totalMin / 60);
    const m = totalMin % 60;
    if (h > 0 && m > 0) return h + "h " + m + "m";
    if (h > 0) return h + "h";
    return m + "m";
}

/** @param {unknown} hour @returns {string} */
export function formatHour(hour) {
    const h = ((Number(hour) || 0) % 24 + 24) % 24;
    if (h === 0) return "12a";
    if (h === 12) return "12p";
    return h < 12 ? h + "a" : (h - 12) + "p";
}

/** @param {unknown} isoDate @returns {string} */
export function formatDayShort(isoDate) {
    const parts = String(isoDate || "").split("-").map(Number);
    if (parts.length !== 3 || parts.some(n => !Number.isFinite(n))) return "";
    const d = new Date(Date.UTC(parts[0], parts[1] - 1, parts[2]));
    return DAYS[d.getUTCDay()] || "";
}

/** @param {number} offset @param {unknown} isoDate @returns {string} */
export function formatDayLabel(offset, isoDate) {
    if (offset === 0) return "Today";
    if (offset === -1) return "Yesterday";
    const parts = String(isoDate || "").split("-").map(Number);
    if (parts.length === 3 && !parts.some(n => !Number.isFinite(n))) {
        const d = new Date(Date.UTC(parts[0], parts[1] - 1, parts[2]));
        return (DAYS[d.getUTCDay()] || "") + ", " + (MONTHS[d.getUTCMonth()] || "") + " " + d.getUTCDate();
    }
    return Math.abs(offset) + "d ago";
}

/** @param {number} offsetDays @returns {string} */
export function isoDateOffset(offsetDays) {
    const now = new Date();
    now.setDate(now.getDate() + (Number(offsetDays) || 0));
    const y = now.getFullYear();
    const m = String(now.getMonth() + 1).padStart(2, "0");
    const d = String(now.getDate()).padStart(2, "0");
    return y + "-" + m + "-" + d;
}

/** @param {unknown} fromIso @param {unknown} toIso @returns {number} */
export function isoDayDiff(fromIso, toIso) {
    const a = String(fromIso || "").split("-").map(Number);
    const b = String(toIso || "").split("-").map(Number);
    if (a.length !== 3 || b.length !== 3 || a.some(n => !Number.isFinite(n)) || b.some(n => !Number.isFinite(n))) return 0;
    const msA = Date.UTC(a[0], a[1] - 1, a[2]);
    const msB = Date.UTC(b[0], b[1] - 1, b[2]);
    return Math.round((msA - msB) / 86400000);
}

/** @param {unknown} id @returns {{ id: string, label: string, tone: string }} */
export function categoryMeta(id) {
    const key = String(id || "uncategorized").toLowerCase();
    const known = CATEGORY_META[key];
    if (known) return { id: key, label: known.label, tone: known.tone };
    return { id: key, label: key.slice(0, 1).toUpperCase() + key.slice(1), tone: "gray" };
}

/** @param {unknown} raw @returns {ScreenStates} */
function parseStates(raw) {
    const src = /** @type {Record<string, unknown>} */ (raw && typeof raw === "object" ? raw : {});
    return {
        active: Math.max(0, Number(src.active) || 0),
        idle: Math.max(0, Number(src.idle) || 0),
        locked: Math.max(0, Number(src.locked) || 0),
        sleep: Math.max(0, Number(src.sleep) || 0),
        paused: Math.max(0, Number(src.paused) || 0),
        agent: Math.max(0, Number(src.agent) || 0),
    };
}

/** @param {unknown} raw @returns {ScreenFocus} */
function parseFocus(raw) {
    const src = /** @type {Record<string, unknown>} */ (raw && typeof raw === "object" ? raw : {});
    return {
        score: Math.max(0, Math.min(100, Math.round(Number(src.score) || 0))),
        productiveSeconds: Math.max(0, Number(src.productive_seconds) || 0),
        deepSeconds: Math.max(0, Number(src.deep_seconds) || 0),
        deepBlocks: Math.max(0, Math.round(Number(src.deep_blocks) || 0)),
        longestSeconds: Math.max(0, Number(src.longest_seconds) || 0),
        longestApp: String(src.longest_app || ""),
        peakHour: typeof src.peak_hour === "number" ? src.peak_hour : null,
    };
}

/** @param {unknown} raw @returns {ScreenAgent[]} */
function parseAgents(raw) {
    if (!Array.isArray(raw)) return [];
    return raw
        .filter((/** @type {Record<string, unknown> | null | undefined} */ a) => !!a && Number(a.seconds) > 0)
        .map((/** @type {Record<string, unknown>} */ a) => ({
            provider: String(a.provider || "agent"),
            label: String(a.label || a.provider || "Agent"),
            seconds: Math.max(0, Number(a.seconds) || 0),
        }));
}

/** @param {Record<string, unknown>} a @param {boolean} [checkDailyLimit] @returns {ScreenAppEntry} */
function parseAppEntry(a, checkDailyLimit = true) {
    const lim = Math.max(0, Number(a.limit_seconds) || 0);
    const sec = Math.max(0, Number(a.seconds) || 0);
    return {
        key: String(a.key || ""),
        label: String(a.label || a.key || "Unknown"),
        category: String(a.category || "uncategorized"),
        seconds: sec,
        limitSeconds: lim,
        overLimit: !!(a.over_limit || (checkDailyLimit && lim > 0 && sec >= lim)),
    };
}

/** @param {unknown} raw @returns {ScreenDay | null} */
export function parseDay(raw) {
    try {
        const d = typeof raw === "string" ? JSON.parse(raw) : raw;
        if (!d || typeof d !== "object") return null;
        return {
            date: String(d.date || ""),
            zone: String(d.zone || ""),
            totalSeconds: Math.max(0, Number(d.total_seconds) || 0),
            dailyAverageSeconds: Math.max(0, Number(d.daily_average_seconds) || 0),
            sameTime: d.delta_basis === "same_time",
            deltaVsAvgPct: typeof d.delta_vs_avg_pct === "number" ? Math.round(d.delta_vs_avg_pct) : null,
            states: parseStates(d.states),
            agents: parseAgents(d.agents),
            focus: parseFocus(d.focus),
            switches: Math.max(0, Math.round(Number(d.switches) || 0)),
            pickups: Math.max(0, Math.round(Number(d.pickups) || 0)),
            apps: Array.isArray(d.apps) ? d.apps.map((/** @type {Record<string, unknown>} */ a) => parseAppEntry(a, true)) : [],
            categories: d.categories && typeof d.categories === "object" ? d.categories : {},
            hours: Array.isArray(d.hours) ? d.hours.map((/** @type {Record<string, unknown>} */ h) => ({
                bucketUtcUs: Number(h.bucket_utc_us) || 0,
                hour: Number(h.hour) || 0,
                offset: String(h.offset || ""),
                seconds: Math.max(0, Number(h.seconds) || 0),
                agentSeconds: Math.max(0, Number(h.agent_seconds) || 0),
                byCategory: /** @type {Record<string, number>} */ (h.by_category && typeof h.by_category === "object" ? h.by_category : {}),
            })) : [],
            gaps: Array.isArray(d.gaps) ? d.gaps : [],
        };
    } catch (e) {
        return null;
    }
}

/** @param {unknown} raw @returns {ScreenWeek | null} */
export function parseWeek(raw) {
    try {
        const d = typeof raw === "string" ? JSON.parse(raw) : raw;
        if (!d || typeof d !== "object") return null;
        return {
            zone: String(d.zone || ""),
            recordedDays: Math.max(0, Math.round(Number(d.recorded_days) || 0)),
            averageDays: Math.max(0, Math.round(Number(d.average_days ?? d.recorded_days) || 0)),
            totalSeconds: Math.max(0, Number(d.total_seconds) || 0),
            dailyAverageSeconds: Math.max(0, Number(d.daily_average_seconds) || 0),
            states: parseStates(d.states),
            agents: parseAgents(d.agents),
            focus: parseFocus(d.focus),
            switches: Math.max(0, Math.round(Number(d.switches) || 0)),
            pickups: Math.max(0, Math.round(Number(d.pickups) || 0)),
            days: Array.isArray(d.days) ? d.days.map((/** @type {Record<string, unknown>} */ x) => ({
                date: String(x.date || ""),
                label: formatDayShort(x.date),
                seconds: Math.max(0, Number(x.total_seconds) || 0),
                agentSeconds: Math.max(0, Number(x.agent_seconds) || 0),
                idleSeconds: Math.max(0, Number(x.idle_seconds) || 0),
                byCategory: /** @type {Record<string, number>} */ (x.by_category && typeof x.by_category === "object" ? x.by_category : {}),
                switches: Math.max(0, Math.round(Number(x.switches) || 0)),
                pickups: Math.max(0, Math.round(Number(x.pickups) || 0)),
                gapCount: Math.max(0, Number(x.gap_count) || 0),
            })) : [],
            apps: Array.isArray(d.apps) ? d.apps.map((/** @type {Record<string, unknown>} */ a) => parseAppEntry(a, false)) : [],
        };
    } catch (e) {
        return null;
    }
}

/** @param {unknown} raw @returns {ScreenAppDetail | null} */
export function parseApp(raw) {
    try {
        const d = typeof raw === "string" ? JSON.parse(raw) : raw;
        if (!d || typeof d !== "object" || !d.key) return null;
        const lim = Math.max(0, Number(d.limit_seconds) || 0);
        const todaySec = Math.max(0, Number(d.today_seconds) || 0);
        return {
            key: String(d.key),
            label: String(d.label || d.key),
            category: String(d.category || "uncategorized"),
            date: String(d.date || ""),
            zone: String(d.zone || ""),
            limitSeconds: lim,
            overLimit: !!(d.over_limit || (lim > 0 && todaySec >= lim)),
            todaySeconds: todaySec,
            weekSeconds: Math.max(0, Number(d.week_seconds) || 0),
            dailyAverageSeconds: Math.max(0, Number(d.daily_average_seconds) || 0),
            sessionCount: Math.max(0, Math.round(Number(d.session_count) || 0)),
            todaySessions: Array.isArray(d.today_sessions) ? d.today_sessions.map((/** @type {Record<string, unknown>} */ s) => ({
                startLabel: String(s.start_label || ""),
                endLabel: String(s.end_label || ""),
                durationS: Math.max(0, Number(s.duration_s) || 0),
                durationText: formatDuration(s.duration_s),
            })) : [],
            hours: Array.isArray(d.hours) ? d.hours.map((/** @type {Record<string, unknown>} */ h) => ({
                hour: Number(h.hour) || 0,
                seconds: Math.max(0, Number(h.seconds) || 0),
            })) : [],
            days: Array.isArray(d.days) ? d.days.map((/** @type {Record<string, unknown>} */ x) => ({
                date: String(x.date || ""),
                label: formatDayShort(x.date),
                seconds: Math.max(0, Number(x.seconds) || 0),
            })) : [],
        };
    } catch (e) {
        return null;
    }
}

/** @param {unknown} raw @returns {{ paused: boolean, exists: boolean, zone: string } | null} */
export function parseStatus(raw) {
    try {
        const d = typeof raw === "string" ? JSON.parse(raw) : raw;
        if (!d || typeof d !== "object") return null;
        return { paused: !!d.paused, exists: !!d.exists, zone: String(d.zone || "") };
    } catch (e) {
        return null;
    }
}

/** @param {string} mode @param {ScreenDay | null | undefined} day @returns {{ text: string, tone: string }} */
export function deltaBadge(mode, day) {
    if (mode !== "day" || !day || typeof day.deltaVsAvgPct !== "number") return { text: "", tone: "gray" };
    const pct = day.deltaVsAvgPct;
    if (Math.abs(pct) < 3) return { text: "On avg", tone: "gray" };
    const sign = pct > 0 ? "+" : "−";
    return {
        text: sign + Math.abs(pct) + (day.sameTime ? "% vs avg by now" : "% vs avg"),
        tone: pct > 15 ? "orange" : pct < 0 ? "green" : "cyan",
    };
}

/** @param {string} mode @param {ScreenDay | null | undefined} day @param {ScreenWeek | null | undefined} week @returns {string} */
export function insightLine(mode, day, week) {
    const src = mode === "week" ? week : day;
    const f = (src && src.focus) || emptyFocus();
    /** @type {string[]} */
    const parts = [];
    if (f.longestSeconds >= 300 && f.longestApp) {
        parts.push("Longest focus " + formatDuration(f.longestSeconds) + " in " + f.longestApp);
    }
    if (f.deepBlocks > 0) {
        parts.push(f.deepBlocks === 1 ? "1 deep block" : f.deepBlocks + " deep blocks");
    }
    if (mode === "day" && typeof f.peakHour === "number") {
        parts.push("Peak " + formatHour(f.peakHour));
    }
    return parts.join(" · ");
}

/** @param {string} mode @param {ScreenDay | null | undefined} day @param {ScreenWeek | null | undefined} week */
export function agentChips(mode, day, week) {
    const src = mode === "week" ? week : day;
    const list = (src && Array.isArray(src.agents) ? src.agents : []).slice(0, 4);
    return list.map(a => ({
        provider: a.provider,
        label: a.label,
        seconds: a.seconds,
        text: a.label + " · " + formatDuration(a.seconds),
    }));
}

/** @param {string} mode @param {ScreenDay | null | undefined} day @param {ScreenWeek | null | undefined} week */
export function kpiStats(mode, day, week) {
    const src = mode === "week" ? week : day;
    const st = (src && src.states) || emptyStates();
    const f = (src && src.focus) || emptyFocus();
    const awaySec = (st.idle || 0) + (st.locked || 0);
    const agentSec = st.agent || 0;
    const pickups = (src && src.pickups) || 0;
    const switches = (src && src.switches) || 0;
    return [
        {
            id: "focus",
            label: "Work",
            value: f.score > 0 ? f.score + "%" : "—",
            tone: f.score >= 65 ? "green" : "accent",
            interactive: false,
            hasData: f.score > 0,
        },
        {
            id: "agents",
            label: "Agents",
            value: formatDuration(agentSec),
            tone: "purple",
            interactive: false,
            hasData: agentSec > 0,
        },
        {
            id: "away",
            label: "Away",
            value: formatDuration(awaySec),
            tone: "gray",
            interactive: false,
            hasData: awaySec > 0,
        },
        {
            id: "pickups",
            label: pickups > 0 ? "Pickups" : "Switches",
            value: String(pickups > 0 ? pickups : switches),
            tone: "cyan",
            interactive: false,
            hasData: (pickups > 0 || switches > 0),
        },
    ];
}

/** @param {Record<string, number> | null | undefined} byCategory @param {number} barSec @param {string} categoryFilter @returns {{ id: string, tone: string, ratio: number }[]} */
function stackedSegments(byCategory, barSec, categoryFilter) {
    if (barSec <= 0) return [];
    if (categoryFilter) {
        return [{ id: categoryFilter, tone: categoryMeta(categoryFilter).tone, ratio: 1 }];
    }
    /** @type {[string, number][]} */
    const entries = Object.entries(byCategory || {})
        .map(([k, v]) => /** @type {[string, number]} */ ([k, Math.max(0, Number(v) || 0)]))
        .filter(([, v]) => v > 0)
        .sort((a, b) => b[1] - a[1]);
    if (entries.length === 0) {
        return [{ id: "active", tone: "accent", ratio: 1 }];
    }
    const sum = entries.reduce((acc, [, v]) => acc + v, 0) || barSec;
    const top = entries.slice(0, 3);
    const topSum = top.reduce((acc, [, v]) => acc + v, 0);
    const segs = top.map(([k, v]) => ({ id: k, tone: categoryMeta(k).tone, ratio: v / sum }));
    if (entries.length > 3 && sum - topSum > 0) {
        segs.push({ id: "other", tone: "gray", ratio: (sum - topSum) / sum });
    }
    return segs;
}

/** @param {string} mode @param {ScreenDay} day @param {ScreenWeek} week @param {{ showAgents?: boolean, categoryFilter?: string } | null | undefined} [options] */
export function chartBars(mode, day, week, options) {
    const opts = options || {};
    const showAgents = opts.showAgents !== false;
    const catFilter = String(opts.categoryFilter || "");

    const rawSlots = mode === "week"
        ? (week.days || []).map(d => {
            const sec = catFilter ? Math.max(0, Number((d.byCategory || {})[catFilter]) || 0) : d.seconds;
            const ag = showAgents ? (d.agentSeconds || 0) : 0;
            return {
                date: d.date,
                label: d.label,
                prefix: d.label || d.date,
                seconds: sec,
                agentSeconds: ag,
                byCategory: d.byCategory || {},
                showTick: true,
            };
        })
        : (day.hours || []).map((h, i) => {
            const sec = catFilter ? Math.max(0, Number((h.byCategory || {})[catFilter]) || 0) : h.seconds;
            const ag = showAgents ? (h.agentSeconds || 0) : 0;
            return {
                date: "",
                label: formatHour(h.hour),
                prefix: String(h.hour).padStart(2, "0") + ":00",
                seconds: sec,
                agentSeconds: ag,
                byCategory: h.byCategory || {},
                showTick: i === 0 || h.hour === 6 || h.hour === 12 || h.hour === 18,
            };
        });

    const peakActive = rawSlots.reduce((m, b) => Math.max(m, b.seconds), 0);
    const peakAgent = showAgents ? rawSlots.reduce((m, b) => Math.max(m, b.agentSeconds), 0) : 0;
    const peak = Math.max(peakActive, peakAgent);
    const scale = peak > 0 ? peak : 1;

    let avgSec = 0;
    let avgLabel = "";
    if (!catFilter && peakActive > 0) {
        if (mode === "week" && week.dailyAverageSeconds > 0) {
            avgSec = week.dailyAverageSeconds;
            avgLabel = "Avg " + formatDuration(avgSec);
        } else if (mode === "day") {
            const activeSlots = rawSlots.filter(s => s.seconds > 0);
            if (activeSlots.length >= 2) {
                avgSec = activeSlots.reduce((acc, s) => acc + s.seconds, 0) / activeSlots.length;
                avgLabel = "Avg " + formatDuration(avgSec) + "/h";
            }
        }
    }
    const avgRatio = avgSec > 0 && peak > 0 ? Math.max(0.02, Math.min(0.98, avgSec / scale)) : 0;

    return {
        peakSeconds: peak,
        peakLabel: peak > 0 ? formatDuration(peak) : "",
        avgRatio: avgRatio,
        avgLabel: avgLabel,
        hasAgents: rawSlots.some(s => s.agentSeconds > 0),
        bars: rawSlots.map(b => {
            const parts = [b.prefix, formatDuration(b.seconds)];
            if (b.agentSeconds > 0) parts.push("Agents " + formatDuration(b.agentSeconds));
            return {
                date: b.date,
                label: b.label,
                tip: parts.join(" · "),
                seconds: b.seconds,
                agentSeconds: b.agentSeconds,
                ratio: b.seconds > 0 ? Math.max(0.06, Math.min(1, b.seconds / scale)) : 0,
                agentRatio: b.agentSeconds > 0 ? Math.max(0.06, Math.min(1, b.agentSeconds / scale)) : 0,
                segments: stackedSegments(b.byCategory, b.seconds, catFilter),
                showTick: b.showTick,
            };
        }),
    };
}

/** @param {string} mode @param {ScreenAppDetail} appData */
export function appChartBars(mode, appData) {
    const tone = categoryMeta(appData.category).tone;
    const src = mode === "week"
        ? (appData.days || []).map(d => ({
            label: d.label,
            tip: (d.label || d.date) + " · " + formatDuration(d.seconds),
            seconds: d.seconds,
            showTick: true,
        }))
        : (appData.hours || []).map((h, i) => ({
            label: formatHour(h.hour),
            tip: String(h.hour).padStart(2, "0") + ":00 · " + formatDuration(h.seconds),
            seconds: h.seconds,
            showTick: i === 0 || h.hour === 6 || h.hour === 12 || h.hour === 18,
        }));
    const lim = mode === "week" ? (appData.limitSeconds || 0) : 0;
    const peakData = src.reduce((m, b) => Math.max(m, b.seconds), 0);
    const peak = Math.max(peakData, lim);
    const scale = peak > 0 ? peak : 1;
    return {
        tone: tone,
        peakSeconds: peakData,
        peakLabel: peakData > 0 ? formatDuration(peakData) : "",
        limitRatio: lim > 0 && peak > 0 ? Math.max(0.08, Math.min(0.96, lim / scale)) : 0,
        limitLabel: lim > 0 ? "Limit " + formatDuration(lim) : "",
        bars: src.map(b => ({
            label: b.label,
            tip: b.tip,
            seconds: b.seconds,
            ratio: b.seconds > 0 ? Math.max(0.06, Math.min(1, b.seconds / scale)) : 0,
            overLimit: lim > 0 && b.seconds >= lim,
            showTick: b.showTick,
        })),
    };
}

/** @param {ScreenAppEntry[] | null | undefined} apps @param {number} totalSeconds */
export function categoryChips(apps, totalSeconds) {
    /** @type {Record<string, number>} */
    const totals = {};
    for (const a of (apps || [])) {
        const c = a.category || "uncategorized";
        totals[c] = (totals[c] || 0) + (a.seconds || 0);
    }
    const denom = totalSeconds > 0 ? totalSeconds : Object.values(totals).reduce((s, n) => s + n, 0) || 1;
    return Object.entries(totals)
        .filter(([, sec]) => sec > 0)
        .sort((a, b) => b[1] - a[1] || a[0].localeCompare(b[0]))
        .map(([id, sec]) => {
            const meta = categoryMeta(id);
            return {
                id: meta.id,
                label: meta.label,
                tone: meta.tone,
                seconds: sec,
                ratio: Math.min(1, sec / denom),
                pct: Math.round(sec / denom * 100),
                text: meta.label + " · " + formatDuration(sec),
            };
        });
}

/** @param {ScreenAppEntry[] | null | undefined} apps @param {number} totalSeconds @param {string} [categoryFilter] @param {boolean} [isWeek] */
export function appRows(apps, totalSeconds, categoryFilter, isWeek = false) {
    const filtered = (apps || []).filter(a => !categoryFilter || a.category === categoryFilter);
    const maxSec = filtered.reduce((m, a) => Math.max(m, a.seconds || 0), 0) || 1;
    const denom = totalSeconds > 0 ? totalSeconds : 1;
    return filtered.map(a => {
        const meta = categoryMeta(a.category);
        const lim = a.limitSeconds || 0;
        const limRatio = !isWeek && lim > 0 ? Math.min(1, a.seconds / lim) : 0;
        const over = !!(a.overLimit || (!isWeek && lim > 0 && a.seconds >= lim));
        const near = !isWeek && !over && lim > 0 && limRatio >= 0.85;
        const subParts = [meta.label, Math.round(a.seconds / denom * 100) + "%"];
        if (over) subParts.push("Over " + formatDuration(lim));
        else if (lim > 0) subParts.push(formatDuration(lim) + " limit");
        return {
            key: a.key,
            label: a.label,
            category: meta.id,
            categoryLabel: meta.label,
            tone: over ? "orange" : meta.tone,
            seconds: a.seconds,
            timeText: formatDuration(a.seconds),
            pct: Math.round(a.seconds / denom * 100),
            ratio: !isWeek && lim > 0 ? Math.max(0.06, limRatio) : Math.max(0.04, Math.min(1, a.seconds / maxSec)),
            limitSeconds: lim,
            overLimit: over,
            nearLimit: near,
            subText: subParts.join(" · "),
        };
    });
}

export const APP_LIST_LIMIT = 12;

/**
 * @template {{ seconds: number }} T
 * @param {T[] | null | undefined} rows @param {number} [limit]
 * @returns {{ shown: T[], restCount: number, restSeconds: number, restText: string }}
 */
export function appListView(rows, limit = APP_LIST_LIMIT) {
    const all = rows || [];
    const cap = Math.max(1, Math.floor(Number(limit) || APP_LIST_LIMIT));
    const shown = all.slice(0, cap);
    const rest = all.slice(cap);
    const restSeconds = rest.reduce((acc, r) => acc + (Number(r.seconds) || 0), 0);
    const restCount = rest.length;
    const restText = restCount > 0
        ? (restCount === 1 ? "1 more app" : restCount + " more apps") + " · " + formatDuration(restSeconds)
        : "";
    return { shown, restCount, restSeconds, restText };
}

/** @param {string} mode @param {string} categoryFilter @returns {string} */
export function appListTitle(mode, categoryFilter) {
    const base = mode === "week" ? "Most used this week" : "Most used";
    return categoryFilter ? base + " · " + categoryMeta(categoryFilter).label : base;
}

/** @param {string} mode @param {string} dayLabel @returns {{ kpi: string, chart: string, sessions: string }} */
export function appDetailTitles(mode, dayLabel) {
    const day = String(dayLabel || "Today");
    const today = day === "Today";
    return {
        kpi: day,
        chart: mode === "week" ? "Last 7 days" : (today ? "Today by hour" : day + " by hour"),
        sessions: today ? "Sessions today" : "Sessions · " + day,
    };
}

/** @param {number} dayOffset @param {string} customDate @param {(offset: number) => string} [isoFor] @returns {string} */
export function targetDate(dayOffset, customDate, isoFor = isoDateOffset) {
    if (customDate) return customDate;
    return dayOffset < 0 ? isoFor(dayOffset) : "";
}

/** @param {unknown} limitSeconds @returns {string} */
export function limitPresetId(limitSeconds) {
    const s = Math.max(0, Math.round(Number(limitSeconds) || 0));
    const found = LIMIT_PRESETS.find(p => p.seconds === s);
    return found ? found.id : (s > 0 ? "custom" : "off");
}

/** @param {unknown} gaps @returns {string} */
export function gapSummary(gaps) {
    const n = Array.isArray(gaps) ? gaps.length : 0;
    if (n <= 0) return "";
    return n === 1 ? "1 pause in tracking today" : n + " pauses in tracking today";
}

export const ATTENTION_GRACE_S = 300;
export const QUIET_PROBE_S = 10;

const VIDEO_PLAYERS = /mpv|vlc|celluloid|totem|haruna|showtime|clapper|kodi|jellyfin/i;

/**
 * @param {{ playing?: boolean, browser?: boolean, held?: boolean, window?: { cls?: string, fullscreen?: number, workspaceId?: number } | null, shownWorkspaces?: number[] }} s
 * @returns {string}
 */
export function watchingClass(s) {
    const w = s && s.window;
    if (!s || !s.playing || !w) return "";
    const cls = String(w.cls || "");
    if (cls === "" || !(s.shownWorkspaces || []).includes(Number(w.workspaceId))) return "";
    const video = !!s.held || (Number(w.fullscreen) || 0) > 0 || VIDEO_PLAYERS.test(cls);
    return video ? cls : "";
}

/**
 * @param {{ quietIdle?: boolean, inCall?: boolean, saverShowing?: boolean, screensOff?: boolean, locked?: boolean, watching?: string }} s
 * @returns {{ idle: boolean, watching: string }}
 */
export function attention(s) {
    const away = !!(s.saverShowing || s.screensOff || s.locked);
    const idle = away || (!!s.quietIdle && !s.inCall);
    return { idle: idle, watching: idle && !away ? String(s.watching || "") : "" };
}

/** @param {number} now @param {number} quietSince @param {number} heldUntil @param {boolean} [counting] @returns {number} */
export function backdateSeconds(now, quietSince, heldUntil, counting = false) {
    if (!(quietSince > 0) || counting) return 0;
    const from = Math.max(quietSince, Number(heldUntil) || 0);
    return Math.max(0, Math.min(3600, Math.round((now - from) / 1000)));
}

/** @param {boolean} wasIdle @param {number} now @param {number} quietSince @param {number} heldUntil @param {boolean} [counting] @returns {number} */
export function lockBackdateSeconds(wasIdle, now, quietSince, heldUntil, counting = false) {
    return wasIdle ? 0 : backdateSeconds(now, quietSince, heldUntil, counting);
}

/** @param {ScreenWeek | null | undefined} week @returns {string} */
export function weekAverageText(week) {
    const avg = week ? week.dailyAverageSeconds : 0;
    if (!(avg > 0)) return "Last 7 days";
    const n = week && typeof week.averageDays === "number" ? week.averageDays : 0;
    const basis = n > 0 && n < 7 ? " over " + n + (n === 1 ? " day" : " days") : "";
    return "Daily average " + formatDuration(avg) + basis;
}

export const RULE_TEXT = "Counts typing, pointing, a playing video and calls; a still screen up to " + Math.round(ATTENTION_GRACE_S / 60) + " min";
