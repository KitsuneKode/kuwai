/**
 * @typedef {{
 *   id: string,
 *   pid: number,
 *   startTicks: number,
 *   bootId: string,
 *   startedAt: number,
 *   pausedTotalMs: number,
 *   pausedAt: number | null,
 *   mode: string,
 *   target: string,
 *   screens: string[],
 *   phase: "recording" | "paused" | "stopping",
 *   keystrokes: boolean,
 * }} ReaperContractRecording
 *
 * @typedef {{
 *   id: string,
 *   path: string,
 *   title: string,
 *   durationMs: number,
 *   at: number,
 * }} ReaperContractLastSaved
 *
 * @typedef {{
 *   v: 1,
 *   recording: ReaperContractRecording | null,
 *   lastSaved: ReaperContractLastSaved | null,
 * }} ReaperContractV1
 */

const VALID_PHASES = new Set(["recording", "paused", "stopping"]);

/**
 * @param {unknown} raw
 * @returns {ReaperContractV1 | null}
 */
export function parseReaperStateV1(raw) {
    let data = raw;
    if (typeof raw === "string") {
        const trimmed = raw.trim();
        if (!trimmed) return null;
        try {
            data = JSON.parse(trimmed);
        } catch (_error) {
            return null;
        }
    }
    if (!data || typeof data !== "object" || /** @type {{ v?: unknown }} */ (data).v !== 1) {
        return null;
    }
    const obj = /** @type {{ recording?: unknown, lastSaved?: unknown }} */ (data);
    let recording = null;
    if (obj.recording && typeof obj.recording === "object") {
        const r = /** @type {Record<string, unknown>} */ (obj.recording);
        const phase = typeof r.phase === "string" && VALID_PHASES.has(r.phase)
            ? /** @type {"recording" | "paused" | "stopping"} */ (r.phase)
            : null;
        if (typeof r.id === "string" && r.id && typeof r.pid === "number" && r.pid > 0 && phase) {
            recording = {
                id: r.id,
                pid: Math.trunc(r.pid),
                startTicks: typeof r.startTicks === "number" && r.startTicks >= 0 ? Math.trunc(r.startTicks) : 0,
                bootId: typeof r.bootId === "string" ? r.bootId : "",
                startedAt: typeof r.startedAt === "number" ? r.startedAt : 0,
                pausedTotalMs: typeof r.pausedTotalMs === "number" && r.pausedTotalMs >= 0 ? Math.trunc(r.pausedTotalMs) : 0,
                pausedAt: typeof r.pausedAt === "number" ? r.pausedAt : null,
                mode: typeof r.mode === "string" ? r.mode : "display",
                target: typeof r.target === "string" ? r.target : "",
                screens: Array.isArray(r.screens) ? r.screens.filter(s => typeof s === "string" && s.length > 0) : [],
                phase,
                keystrokes: r.keystrokes === true,
            };
        }
    }
    let lastSaved = null;
    if (obj.lastSaved && typeof obj.lastSaved === "object") {
        const s = /** @type {Record<string, unknown>} */ (obj.lastSaved);
        if (typeof s.id === "string" && s.id && typeof s.path === "string" && s.path) {
            lastSaved = {
                id: s.id,
                path: s.path,
                title: typeof s.title === "string" ? s.title : "",
                durationMs: typeof s.durationMs === "number" && s.durationMs >= 0 ? Math.trunc(s.durationMs) : 0,
                at: typeof s.at === "number" && s.at >= 0 ? Math.trunc(s.at) : 0,
            };
        }
    }
    return { v: 1, recording, lastSaved };
}

/**
 * @param {ReaperContractV1 | null} state
 * @param {{ bootId?: string, startTicksForPid?: (pid: number) => number | null }} env
 * @returns {boolean}
 */
export function isReaperRecordingLive(state, env) {
    if (!state || !state.recording) return false;
    const rec = state.recording;
    if (rec.bootId && env.bootId && rec.bootId !== env.bootId) return false;
    if (typeof env.startTicksForPid !== "function") return true;
    const liveTicks = env.startTicksForPid(rec.pid);
    if (liveTicks === null || liveTicks === undefined) return false;
    return rec.startTicks > 0 ? liveTicks === rec.startTicks : true;
}

/**
 * @typedef {{
 *   active: true,
 *   id: string,
 *   since: number,
 *   target: string,
 *   pid: string,
 *   paused: boolean,
 *   pausedTotalMs: number,
 *   pausedSince: number,
 *   screens: string[],
 *   mode: string,
 *   stopping: boolean,
 *   keystrokes: boolean,
 * }} ReaperRecInfo
 *
 * @typedef {{
 *   authoritative: boolean,
 *   recording: ReaperContractRecording | null,
 *   stale: boolean,
 *   info: ReaperRecInfo | null,
 *   savedKey: string,
 *   saved: ReaperContractLastSaved | null,
 * }} ReaperContractStep
 */

/**
 * @param {unknown} stat
 * @returns {number | null}
 */
export function statStartTicks(stat) {
    const text = String(stat || "");
    const close = text.lastIndexOf(")");
    if (close < 0) return null;
    const field = text.slice(close + 1).trim().split(/\s+/)[19];
    return field !== undefined && /^[0-9]+$/.test(field) ? Number(field) : null;
}

/**
 * @param {unknown} raw
 * @returns {string}
 */
export function bootIdOf(raw) {
    const id = String(raw || "").trim().toLowerCase();
    return /^[0-9a-f-]{8,64}$/.test(id) ? id : "";
}

/**
 * @param {ReaperContractRecording} rec
 * @param {number} nowSec
 * @returns {ReaperRecInfo}
 */
export function contractRecInfo(rec, nowSec) {
    const paused = rec.phase === "paused";
    return {
        active: true,
        id: rec.id,
        since: rec.startedAt > 0 ? rec.startedAt : nowSec,
        target: rec.target,
        pid: String(rec.pid),
        paused,
        pausedTotalMs: rec.pausedTotalMs,
        pausedSince: paused ? (rec.pausedAt !== null && rec.pausedAt > 0 ? rec.pausedAt : nowSec) : 0,
        screens: rec.screens.slice(),
        mode: rec.mode,
        stopping: rec.phase === "stopping",
        keystrokes: rec.keystrokes === true,
    };
}

/**
 * @param {ReaperContractLastSaved | null} saved
 * @returns {string}
 */
export function savedKey(saved) {
    return saved ? saved.id + "\n" + saved.path : "";
}

/**
 * @param {ReaperContractRecording} rec
 * @returns {string}
 */
export function recordingKey(rec) {
    return rec.id + "\n" + rec.pid + "\n" + rec.startTicks;
}

/**
 * @param {unknown} raw
 * @param {{ nowSec: number, bootId?: string, seenSaved?: string, primed?: boolean }} env
 * @returns {ReaperContractStep}
 */
export function contractStep(raw, env) {
    const state = parseReaperStateV1(raw);
    const seen = env.seenSaved || "";
    if (!state) return { authoritative: false, recording: null, stale: false, info: null, savedKey: seen, saved: null };
    const rec = state.recording;
    const stale = !!rec && !isReaperRecordingLive(state, { bootId: env.bootId || "" });
    const key = savedKey(state.lastSaved);
    const fresh = key !== "" && key !== seen && env.primed === true;
    return {
        authoritative: true,
        recording: stale ? null : rec,
        stale,
        info: rec && !stale ? contractRecInfo(rec, env.nowSec) : null,
        savedKey: key || seen,
        saved: fresh ? state.lastSaved : null,
    };
}
