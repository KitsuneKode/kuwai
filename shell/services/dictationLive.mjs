// @ts-check
import { TERMINAL } from "../modules/voxtype/voxRing.mjs";

/**
 * @typedef {{ n: number, say: string }} DoOption
 * @typedef {{
 *   kind: string, at: number, take: string, chars: number, limit: boolean,
 *   cls?: string, verb?: string, say?: string, heard?: string, near?: string,
 *   hint?: string[], options?: DoOption[], voice?: boolean, what?: string,
 *   askId?: string, choices?: string[], hold?: number, ask?: string
 * }} LiveEnding
 * @typedef {{ state: string, at: number, take: string, cls: string, ask?: string }} DoLiveState
 * @typedef {{ id: string, at: number }} PendingTake
 * @typedef {{
 *   command?: string, state?: string, muted?: boolean, silent?: boolean,
 *   quiet?: boolean, ending?: { kind: string } | null
 * }} PhaseInput
 * @typedef {{
 *   phase: string, ask?: string, hidden?: boolean, hint?: unknown[],
 *   options?: DoOption[], what?: string, heard?: string, verb?: string,
 *   inField?: boolean, final?: string, open?: boolean, text?: string
 * }} WordsInput
 * @typedef {{
 *   phase?: string, here?: boolean, away?: boolean, bare?: boolean,
 *   panel?: string, grown?: boolean, banner?: boolean, peek?: boolean,
 *   device?: boolean, activity?: string, auth?: boolean, critical?: boolean
 * }} StageInput
 */

export const WORDS_WAIT_MS = 400;

export const VOICE_SCALE = 0.3;

/** @param {number} glow @param {boolean} still @returns {{ scale: number, floor: number }} */
export function voiceDot(glow, still) {
    const g = Math.max(0, Math.min(1, Number(glow) || 0));
    return { scale: still ? 1 : 1 + VOICE_SCALE * g, floor: Math.min(1, 0.45 + 0.55 * g) };
}

export const TIMED_OUT_MS = 5500;
/** @type {Record<string, string>} */
const SOURCE_NAMES = {
    local: 'Local', groq: 'Groq', groq2: 'Groq', openrouter: 'OpenRouter', cerebras: 'Cerebras', mistral: 'Mistral',
    opencode: 'OpenCode', spec: 'Early', rules: 'Rules', skip: 'Rules', short: 'Rules', snippet: 'Snippet',
    passthrough: 'Raw', raw: 'Raw'
};

/** @typedef {{ at: number, via: string, take: string, note: string }} CleanupResult */

/** @param {unknown} line @returns {CleanupResult | null} */
export function cleanupResult(line) {
    const p = String(line || '').split('\n')[0].replace(/\s+$/, '').split(' ');
    if (p.length < 3 || p.length > 4) return null;
    const [at, via, take, note = ''] = p;
    if (!/^\d{10,16}$/.test(at) || !/^[a-z0-9_-]{1,40}$/.test(via) || !/^[0-9]{0,24}$/.test(take) || !/^[a-z-]{0,16}$/.test(note)) return null;
    return { at: Number(at), via, take, note: note === '-' ? '' : note };
}

/** @param {unknown} raw @returns {number} */
export function cleanupMs(raw) {
    let o = null;
    try { o = typeof raw === 'string' ? JSON.parse(raw || 'null') : raw; } catch (e) { o = null; }
    const d = o && typeof o === 'object' ? /** @type {{ durations_ms?: Record<string, unknown> }} */ (o).durations_ms : null;
    const ms = d && typeof d === 'object' ? Number(d.cleanup_ms) : NaN;
    return Number.isFinite(ms) && ms >= 0 && ms < 600000 ? Math.round(ms) : -1;
}

/** @param {CleanupResult | null | undefined} r @param {string} take @param {number} ms @returns {string} */
export function cleanupSource(r, take, ms) {
    if (!r || !take || r.take !== String(take)) return '';
    const via = r.via.replace(/-partial$/, '');
    if (via === 'private') return '';
    const name = SOURCE_NAMES[via] || '';
    if (!name) return '';
    const time = ms >= 0 ? ms + ' ms' : '';
    if (r.note === 'off' && (name === 'Raw' || name === 'Rules'))
        return name + ' · ' + (ms >= TIMED_OUT_MS ? 'timed out' : 'unavailable');
    if (name === 'Raw') return 'Raw';
    return [name, r.note === 'backup' ? 'backup' : '', time].filter(x => x).join(' · ');
}

/** @param {string} phase @param {boolean} [hidden] @returns {string[]} */
export function afterTake(phase, hidden) {
    if (hidden) return [];
    if (phase === 'delivered') return ['undo', 'paste'];
    if (phase === 'clipboard') return ['paste'];
    return [];
}

/** @param {string | null | undefined} cls @returns {number} */
export function wordsWaitFor(cls) {
    return TERMINAL.test(String(cls || '')) ? 0 : WORDS_WAIT_MS;
}
export const QUIET_AFTER_MS = 3000;
export const SILENT_AFTER_MS = 2500;
export const SPEECH = 0.3;
export const SIGNAL = 0.0003;
export const PENDING_MS = 10 * 60000;
export const LIVE_CHARS = 400;
export const LINE_CHARS = 160;
export const BARS = 5;

/** @type {Record<string, number>} */
export const HOLD_MS = {
    delivered: 1800, clipboard: 5000, recovered: 12000, private: 2600,
    cancelled: 1400, nothing: 2200, silent: 4500, failed: 4500, untyped: 5000,
    sent: 1400, 'send-gone': 2600, 'send-moved': 2600, 'send-unsent': 2600, 'send-none': 2200,
    'send-failed': 3000, commands: 1800, stopped: 4500,
    did: 1400, 'do-ask': 6000, 'do-miss': 3200, 'do-nothing': 4500, 'do-help': 6000, 'do-not': 2600,
    'do-failed': 3000, 'do-cancelled': 1400, 'do-status': 6000
};

export const DO_FRESH_MS = 4000;
/** @type {Record<string, number>} */
export const DO_LIVE_MS = { listening: 120000, hearing: 25000, wake: 5000 };
export const HEARD_CHARS = 60;
export const ASK_CHARS = 80;
export const LINE_FIT = 48;

/** @param {string[]} parts @returns {string} */
function fit(parts) {
    let out = '';
    for (const p of parts) {
        const next = out ? out + ' · ' + p : p;
        if (out && next.length > LINE_FIT) break;
        out = next;
    }
    return out;
}

/** @param {unknown} say @returns {string} */
function who(say) {
    const parts = String(say || '').split(' · ');
    return parts.length > 2 ? parts.slice(0, 2).join(' · ') : String(say || '');
}

/** @type {Record<string, string>} */
const DO_KINDS = {
    sent: 'sent', gone: 'send-gone', moved: 'send-moved', unsent: 'send-unsent', none: 'send-none',
    failed: 'send-failed', commands: 'commands'
};

/** @type {Record<string, string>} */
const KINDS = {
    ok: 'delivered', delivered: 'delivered', output_complete: 'delivered',
    clipboard_only: 'clipboard', window_closed: 'clipboard', recovered: 'recovered', private_not_inserted: 'private',
    audio_kept: 'failed',
    cancelled: 'cancelled', no_speech: 'nothing', too_short: 'nothing', empty: 'nothing',
    no_input: 'silent', error: 'failed', failed: 'failed', output_failed: 'untyped'
};

export const ENDINGS = Object.keys(HOLD_MS);
export const LIVE = ['listening', 'quiet', 'muted', 'silent-mic'];

/**
 * @param {Record<string, unknown> | null | undefined} record
 * @param {{ since?: number, id?: string } | null | undefined} [take]
 * @returns {LiveEnding | null}
 */
export function ending(record, take) {
    if (!record || typeof record !== 'object') return null;
    const kind = KINDS[String(record.outcome || '')];
    if (!kind) return null;
    const at = Number(record.at_ms) || 0;
    const since = Number(take && take.since) || 0;
    if (!(at >= since - 1000)) return null;
    const id = String((take && take.id) || '');
    if (record.take_id && id && String(record.take_id) !== id) return null;
    return { kind, at, take: String(record.take_id || ''), chars: Number(record.chars) || 0, limit: record.limit_reached === true };
}

/** @type {Record<string, string>} */
const COMMAND_KINDS = {
    did: 'did', ask: 'do-ask', miss: 'do-miss', nothing: 'do-nothing', help: 'do-help', not: 'do-not',
    cancelled: 'do-cancelled', status: 'do-status'
};

/** @param {unknown} list @param {number} n @returns {string[]} */
function strings(list, n) {
    return (Array.isArray(list) ? list : []).slice(0, n).map(x => String(x || '')).filter(x => x);
}

const CARD_ID = /^[a-z0-9]{1,40}$/;

/** @param {Record<string, unknown> | null | undefined} record @param {number} now @returns {LiveEnding | null} */
export function doEnding(record, now) {
    if (!record || typeof record !== 'object') return null;
    const result = String(record.result || '');
    const command = COMMAND_KINDS[result] || (result === 'failed' && record.verb ? 'do-failed' : '');
    const kind = command || DO_KINDS[result];
    if (!kind) return null;
    const at = Number(record.at_ms) || 0;
    const until = Number(record.until_ms) || 0;
    const life = kind === 'do-ask' && until > at ? Math.min(HOLD_MS['do-ask'] * 2, until - at) : DO_FRESH_MS;
    if (!(at > 0) || Math.abs((Number(now) || 0) - at) > life) return null;
    /** @type {LiveEnding} */
    const e = { kind, at, take: String(record.take_id || ''), cls: String(record.class || ''), chars: 0, limit: false };
    if (!command) return e;
    return Object.assign(e, {
        verb: String(record.verb || ''), say: String(record.say || ''), heard: String(record.heard || ''),
        near: String(record.near || ''), hint: strings(record.hint, 12),
        options: (Array.isArray(record.options) ? record.options : []).slice(0, 5)
            .map((/** @type {{ n?: unknown, say?: unknown } | null | undefined} */ o, i) => ({ n: Number(o && o.n) || i + 1, say: String((o && o.say) || '') })),
        voice: record.voice === true, what: heard(record.what, ASK_CHARS),
        askId: CARD_ID.test(String(record.ask_id || '')) ? String(record.ask_id) : '',
        choices: strings(record.choices, 5).filter(c => CARD_ID.test(c)),
        hold: kind === 'do-ask' && until > at ? Math.min(HOLD_MS['do-ask'] * 2, until - at) : 0
    });
}

const AGENT_VERBS = ['allow', 'allow_always', 'deny', 'stop', 'tell', 'agent', 'slash', 'status'];

/** @param {LiveEnding | null | undefined} e @returns {LiveEnding | null | undefined} */
export function redact(e) {
    if (!e || typeof e !== 'object') return e;
    const agent = AGENT_VERBS.indexOf(String(e.verb || '')) >= 0;
    /** @type {LiveEnding} */
    const r = Object.assign({}, e, { heard: '', what: '', near: '', ask: '' });
    if (Array.isArray(e.options)) r.options = e.options.map(o => ({ n: o.n, say: '' }));
    if (agent || e.kind === 'do-status') r.hint = [];
    if (agent && e.kind !== 'do-status') r.say = '';
    return r;
}

/** @param {LiveEnding | null | undefined} e @param {number} n @returns {string[]} */
export function answer(e, n) {
    if (!e || e.kind !== 'do-ask' || !e.askId) return [];
    const c = (e.choices || [])[(Number(n) || 1) - 1];
    return c ? ['answer', e.askId, c] : [];
}

/** @param {LiveEnding | null | undefined} e @returns {string[]} */
export function leave(e) {
    return e && e.kind === 'do-ask' && e.askId ? ['leave', e.askId] : [];
}

/** @param {Record<string, unknown> | null | undefined} record @param {number} now @returns {DoLiveState | null} */
export function doLive(record, now) {
    if (!record || typeof record !== 'object') return null;
    const state = record.result === 'listening' && record.verb === 'wake' ? 'wake' : String(record.result || '');
    const ttl = DO_LIVE_MS[state];
    const at = Number(record.at_ms) || 0;
    if (!ttl || !(at > 0) || (Number(now) || 0) - at > ttl) return null;
    /** @type {DoLiveState} */
    const l = { state, at, take: String(record.take_id || ''), cls: String(record.class || '') };
    if (record.ask) l.ask = heard(record.ask, ASK_CHARS);
    return l;
}

/** @param {unknown} text @param {number} [n] @returns {string} */
export function heard(text, n) {
    const t = String(text || '').replace(/\s+/g, ' ').trim();
    const max = n || HEARD_CHARS;
    return t.length > max ? t.slice(0, max - 1) + '…' : t;
}

/** @param {string} kind @param {{ hold?: number } | null | undefined} [e] @returns {number} */
export function holdFor(kind, e) {
    return (e && e.hold) || HOLD_MS[kind] || 0;
}

/** @param {string | undefined} state @returns {boolean} */
export function listening(state) {
    return state === 'recording' || state === 'streaming';
}

export const COMMAND_LIVE = ['do-listening', 'do-working'];

/** @param {PhaseInput} s @returns {string} */
export function phase(s) {
    if (s.command === 'wake' && s.state === 'idle') return 'do-listening';
    if (s.command === 'listening' && listening(s.state)) return s.muted ? 'muted' : s.silent ? 'silent-mic' : 'do-listening';
    if (s.command === 'hearing' || (s.command === 'listening' && s.state === 'transcribing')) return 'do-working';
    if (listening(s.state)) return s.muted ? 'muted' : s.silent ? 'silent-mic' : s.quiet ? 'quiet' : 'listening';
    if (s.state === 'transcribing') return 'writing';
    if (s.ending && HOLD_MS[s.ending.kind]) return s.ending.kind;
    return '';
}

/** @param {{ elapsed: number, text?: string, lastSpeech: number, now: number }} s @returns {boolean} */
export function tooQuiet(s) {
    return s.elapsed >= QUIET_AFTER_MS && !s.text && !(s.lastSpeech > 0 && s.now - s.lastSpeech < QUIET_AFTER_MS - 500);
}

/** @param {{ feeding: boolean, elapsed: number, lastSignal: number }} s @returns {boolean} */
export function micSilent(s) {
    return s.feeding && s.elapsed >= SILENT_AFTER_MS && !(s.lastSignal > 0);
}

/** @param {unknown} cls @param {unknown} [desktopName] @returns {string} */
export function appName(cls, desktopName) {
    let name = String(desktopName || '').trim();
    if (!name) {
        const c = String(cls || '').trim();
        if (!c) return '';
        const last = (c.split('.').pop() || '').replace(/[-_]+/g, ' ').replace(/([a-z])([A-Z])/g, '$1 $2').trim();
        name = last.charAt(0).toUpperCase() + last.slice(1);
    }
    return name.length > 24 ? name.slice(0, 23) + '…' : name;
}

/** @param {unknown} text @param {number} [n] @returns {string} */
export function tail(text, n) {
    const t = String(text || '').replace(/\s+/g, ' ').trim();
    const max = n || LIVE_CHARS;
    if (t.length <= max) return t;
    const cut = t.indexOf(' ', t.length - max);
    return '…' + t.slice(cut > 0 ? cut + 1 : t.length - max);
}

/** @param {unknown} text @returns {string} */
export function firstLine(text) {
    const line = String(text || '').split(/\r?\n/).map(x => x.trim()).find(x => x) || '';
    return line.length > LINE_CHARS ? line.slice(0, LINE_CHARS - 1) + '…' : line;
}

/** @param {unknown} raw @param {number} since @returns {string} */
export function finalText(raw, since) {
    const s = String(raw || '');
    const nl = s.indexOf('\n');
    if (nl <= 0) return '';
    const at = Number(s.slice(0, nl)) || 0;
    if (!(at >= (Number(since) || 0) - 100)) return '';
    return s.slice(nl + 1).trim();
}

/** @param {WordsInput} s @returns {{ mode: string, text: string }} */
export function words(s) {
    if (s.phase === 'recovered') return { mode: 'note', text: 'Click to bring it back' };
    if ((s.phase === 'do-listening' || s.phase === 'do-working') && s.ask && !s.hidden)
        return { mode: 'final', text: s.ask };
    if (s.phase === 'do-status') {
        const h = fit(strings(s.hint, 5));
        return h ? { mode: 'final', text: h } : { mode: '', text: '' };
    }
    if (s.phase === 'do-ask' && !(s.options && s.options.length) && s.what)
        return s.hidden ? { mode: '', text: '' } : { mode: 'final', text: s.what };
    if (s.phase === 'do-nothing' || s.phase === 'do-help') {
        const h = strings(s.hint, 3);
        return h.length ? { mode: 'final', text: h.join(' · ') } : { mode: '', text: '' };
    }
    if (s.phase === 'do-miss')
        return !s.hidden && s.heard ? { mode: 'final', text: '“' + heard(s.heard, 120) + '”' } : { mode: '', text: '' };
    if (s.phase === 'do-ask' && s.options && s.options.length)
        return { mode: 'final', text: s.options.map(o => o.say ? o.n + ' ' + who(o.say) : String(o.n)).join(' · ') };
    if (s.phase === 'do-ask' && s.verb === 'teach')
        return !s.hidden && s.heard ? { mode: 'final', text: 'Heard “' + heard(s.heard, 120) + '”' } : { mode: '', text: '' };
    if (s.hidden || s.inField) return { mode: '', text: '' };
    if (s.phase === 'delivered' || s.phase === 'clipboard') {
        const line = firstLine(s.final);
        return line ? { mode: 'final', text: line } : { mode: '', text: '' };
    }
    if ((LIVE.indexOf(s.phase) >= 0 || s.phase === 'writing') && s.open && s.text)
        return { mode: 'live', text: tail(s.text) };
    return { mode: '', text: '' };
}

/** @param {string} phase @param {string} app @param {string} [why] @param {{ heard?: string, say?: string, options?: DoOption[], voice?: boolean } | null | undefined} [e] @returns {string} */
export function said(phase, app, why, e) {
    const to = app ? ' into ' + app : '';
    const d = e || {};
    switch (phase) {
    case 'do-listening': return d.heard ? tail(d.heard, 40) : 'Say a command';
    case 'do-working': return d.heard ? 'Checking · ' + tail(d.heard, 29) : 'Checking command';
    case 'did': return d.say || 'Done';
    case 'do-ask': return d.options && d.options.length ? (d.say || 'Which one?') + ' · say a number' : (d.say || 'Sure?') + (d.voice ? ' · say yes' : ' · tap Do');
    case 'do-status': return d.say || 'No agent is working';
    case 'do-miss': return 'Didn’t catch that';
    case 'do-nothing': return 'Say a command';
    case 'do-help': return 'You can say';
    case 'do-not': return d.say || 'Not done';
    case 'do-failed': return d.say || 'Couldn’t do that';
    case 'do-cancelled': return 'Cancelled · nothing done';
    case 'listening': return app;
    case 'private-listening': return app ? 'Private · ' + app : 'Private take';
    case 'quiet': return 'Too quiet';
    case 'muted': return 'Mic is muted';
    case 'silent-mic': return 'No sound from the mic';
    case 'writing': return 'Writing';
    case 'delivered': return 'Typed' + to;
    case 'clipboard': return 'Copied · paste it';
    case 'recovered': return 'Kept · the window changed';
    case 'private': return 'Private · not typed';
    case 'cancelled': return 'Cancelled · nothing typed';
    case 'nothing': return 'Didn’t hear anything';
    case 'silent': return 'The mic sent no sound';
    case 'failed': return why === 'limit' ? 'Too long to write out' : 'Couldn’t write that out';
    case 'untyped': return 'Couldn’t type it' + to;
    case 'sent': return app ? 'Sent · ' + app : 'Sent';
    case 'send-gone': return 'Not sent · window closed';
    case 'send-moved': return 'Not sent · focus moved';
    case 'send-unsent': return 'Not sent · nothing typed';
    case 'send-none': return 'Nothing to send yet';
    case 'send-failed': return 'Couldn’t send it';
    case 'commands': return 'Commands are off';
    case 'stopped': return 'Stopped · nothing typed';
    }
    return '';
}

export const TONES = ['listening', 'writing', 'done', 'warn', 'bad'];

/** @param {string} phase @returns {"listening" | "writing" | "done" | "warn" | "bad" | "quiet"} */
export function tone(phase) {
    if (phase === 'listening') return 'listening';
    if (phase === 'did') return 'done';
    if (phase === 'do-ask' || phase === 'do-not') return 'warn';
    if (phase === 'do-failed') return 'bad';
    if (phase === 'do-listening' || phase === 'do-working' || phase === 'do-help' || phase === 'do-status') return 'writing';
    if (phase === 'do-miss' || phase === 'do-nothing' || phase === 'do-cancelled') return 'quiet';
    if (phase === 'quiet' || phase === 'muted' || phase === 'silent-mic' || phase === 'recovered' || phase === 'clipboard') return 'warn';
    if (phase === 'send-gone' || phase === 'send-moved' || phase === 'send-unsent') return 'warn';
    if (phase === 'delivered' || phase === 'sent') return 'done';
    if (phase === 'failed' || phase === 'untyped' || phase === 'silent' || phase === 'send-failed' || phase === 'stopped') return 'bad';
    if (phase === 'writing' || phase === 'commands') return 'writing';
    return 'quiet';
}

/** @param {string} phase @param {string} [verb] @returns {string} */
export function glyph(phase, verb) {
    switch (phase) {
    case 'do-listening': case 'do-working': case 'do-help': return 'command';
    case 'do-status': return 'robot';
    case 'did': return verb === 'send' ? 'paper-plane-right' : 'check';
    case 'do-ask': return 'hand';
    case 'do-miss': case 'do-nothing': return 'question';
    case 'do-not': return 'prohibit';
    case 'do-failed': return 'warning-circle';
    case 'do-cancelled': return 'x';
    case 'muted': return 'microphone-slash';
    case 'silent-mic': case 'silent': return 'microphone-slash';
    case 'delivered': return 'check';
    case 'clipboard': return 'clipboard-text';
    case 'recovered': return 'arrow-u-up-left';
    case 'private': return 'lock-simple';
    case 'cancelled': case 'nothing': return 'x';
    case 'failed': case 'untyped': case 'send-failed': case 'stopped': return 'warning-circle';
    case 'sent': return 'paper-plane-right';
    case 'send-gone': case 'send-moved': case 'send-unsent': case 'send-none': return 'prohibit';
    case 'commands': return 'command';
    }
    return '';
}

/** @param {(PendingTake | null | undefined)[] | null | undefined} pending @param {string | null | undefined} id @param {number} now @returns {PendingTake[]} */
export function started(pending, id, now) {
    const keep = (pending || []).filter(/** @type {(p: PendingTake | null | undefined) => p is PendingTake} */ (p => !!p && p.id !== id && now - p.at < PENDING_MS));
    return id ? keep.concat([{ id: String(id), at: now }]) : keep;
}

/** @param {(PendingTake | null | undefined)[] | null | undefined} pending @param {unknown} id @returns {PendingTake[]} */
export function finished(pending, id) {
    return (pending || []).filter(/** @type {(p: PendingTake | null | undefined) => p is PendingTake} */ (p => !!p && p.id !== String(id || '')));
}

/** @param {(PendingTake | null | undefined)[] | null | undefined} pending @param {string} state @param {unknown} current @returns {number} */
export function waiting(pending, state, current) {
    if (!state || state === 'idle') return 0;
    return (pending || []).filter(p => p && p.id !== String(current || '')).length;
}

/** @param {number[] | null | undefined} history @param {number} level @returns {number[]} */
export function ripple(history, level) {
    const h = [Math.max(0, Math.min(1, Number(level) || 0))].concat(history || []).slice(0, 2 * (BARS >> 1) + 1);
    return h;
}

/** @param {number[] | null | undefined} history @returns {number[]} */
export function bars(history) {
    const shape = [0.55, 0.8, 1, 0.8, 0.55];
    const h = history || [];
    const mid = BARS >> 1;
    /** @type {number[]} */
    const out = [];
    for (let i = 0; i < BARS; i++) {
        const d = Math.abs(i - mid);
        const v = h.length > 2 * d ? h[2 * d] : (h[0] || 0);
        out.push(Math.max(0, Math.min(1, Math.sqrt(v) * shape[i])));
    }
    return out;
}

/** @param {number} ms @returns {string} */
export function clock(ms) {
    const s = Math.max(0, Math.floor((Number(ms) || 0) / 1000));
    const h = Math.floor(s / 3600), m = Math.floor(s / 60) % 60, tail = ':' + String(s % 60).padStart(2, '0');
    return h > 0 ? h + ':' + String(m).padStart(2, '0') + tail : m + tail;
}

export const PRESS_MS = 1500;
export const TAP_MS = 300;
export const PRESSES = ['hold', 'release', 'toggle', 'command', 'cancel'];

/** @param {unknown} raw @returns {string} */
export function press(raw) {
    const word = String(raw || '').trim().split(/\s+/)[0];
    return PRESSES.indexOf(word) >= 0 ? word : '';
}

/** @param {string} kind @param {string} real @param {string} shown @param {number} heldMs @param {number} [tapGap] @returns {string} */
export function guess(kind, real, shown, heldMs, tapGap = Infinity) {
    const idle = !real || real === 'idle';
    if (kind === 'hold' && tapGap >= 0 && tapGap <= 350) return '';
    switch (kind) {
    case 'hold': case 'toggle': return idle ? 'recording' : listening(real) ? 'transcribing' : '';
    case 'command': return idle ? 'recording' : '';
    case 'release': return listening(shown) && heldMs >= TAP_MS ? 'transcribing' : '';
    case 'cancel': return listening(real) || real === 'transcribing' ? 'idle' : '';
    }
    return '';
}

/** @param {StageInput} s @returns {{ mode: string, warn: boolean }} */
export function stage(s) {
    if (!s.phase || !s.here || s.away) return { mode: '', warn: false };
    const busy = !!(s.bare || (s.panel && s.panel !== 'dictation') || s.grown || s.banner || s.peek || s.device || (s.activity && s.activity !== 'vox'));
    return { mode: busy ? 'split' : 'island', warn: busy && !!(s.auth || s.critical) };
}

export const MUST_SEE = ['clipboard', 'recovered', 'failed', 'untyped', 'silent', 'stopped'];

/** @param {LiveEnding | null | undefined} next @param {boolean} asking @returns {LiveEnding | null} */
export function later(next, asking) {
    if (!next) return null;
    return asking || MUST_SEE.indexOf(next.kind) >= 0 ? next : null;
}

/** @param {number} at @returns {LiveEnding} */
export function stopped(at) {
    return { kind: 'stopped', at: Number(at) || 0, take: '', chars: 0, limit: false };
}

/** @param {unknown} a @param {unknown} b @returns {boolean} */
export function sameWindow(a, b) {
    /** @param {unknown} x @returns {string} */
    const norm = x => String(x || '').toLowerCase().replace(/^0x/, '');
    return norm(a) !== '' && norm(a) === norm(b);
}
