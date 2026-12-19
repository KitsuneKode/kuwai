// @ts-check

/**
 * @typedef {{
 *   provider: string, id?: string, model: string, day: string,
 *   in: number, out: number, cacheWrite: number, cacheWrite1h: number, cacheRead: number,
 *   cost?: number
 * }} UsageRecord
 * @typedef {{
 *   in: number, out: number,
 *   cacheRead?: number | null, cacheWrite?: number | null, cacheWrite1h?: number | null
 * }} Rates
 * @typedef {Rates & { minPrompt: number }} LongRates
 * @typedef {Rates & { from: string, long?: LongRates, sources?: string[], checked?: string }} PriceChange
 * @typedef {Rates & {
 *   match: string, long?: LongRates, changes?: PriceChange[], sources?: string[], checked?: string
 * }} PriceRow
 * @typedef {{ in: number, out: number, read: number, write5m: number, write1h: number }} RateCard
 * @typedef {{ cacheRead?: number, cacheWrite5m?: number, cacheWrite1h?: number }} PriceDefaults
 * @typedef {{ models?: PriceRow[], defaults?: PriceDefaults } | null | undefined} PriceTable
 * @typedef {{ tokens: number, cost: number, unpriced: number, models: Record<string, number> }} DayBucket
 * @typedef {Record<string, Record<string, DayBucket>>} DaysMap
 * @typedef {{ lastIndexOf: (v: number) => number, subarray: (s: number, e: number) => { toString: (enc: string) => string } }} ByteBufferLike
 */

/** @param {unknown} v @returns {number} */
const num = (v) => (Number.isFinite(Number(v)) ? Number(v) : 0);

/** @param {number | string | Date} ms @returns {string} */
export function dayOf(ms) {
  const d = new Date(ms);
  if (Number.isNaN(d.getTime())) return "";
  /** @param {number} n */
  const p = (n) => String(n).padStart(2, "0");
  return `${d.getFullYear()}-${p(d.getMonth() + 1)}-${p(d.getDate())}`;
}

/**
 * @param {{
 *   type?: string, timestamp?: string,
 *   message?: {
 *     id?: string, model?: string,
 *     usage?: {
 *       input_tokens?: unknown, output_tokens?: unknown,
 *       cache_creation_input_tokens?: unknown, cache_read_input_tokens?: unknown,
 *       cache_creation?: { ephemeral_1h_input_tokens?: unknown }
 *     }
 *   }
 * } | null | undefined} o
 * @returns {UsageRecord | null}
 */
export function claudeLine(o) {
  const m = o && o.message;
  const u = m && m.usage;
  if (!o || !u || !m.id || o.type === "user") return null;
  const cc = u.cache_creation || {};
  const w1h = num(cc.ephemeral_1h_input_tokens);
  const wAll = num(u.cache_creation_input_tokens);
  return {
    provider: "claude", id: m.id, model: String(m.model || ""), day: dayOf(Date.parse(o.timestamp || "")),
    in: num(u.input_tokens), out: num(u.output_tokens),
    cacheWrite: Math.max(0, wAll - w1h), cacheWrite1h: w1h, cacheRead: num(u.cache_read_input_tokens),
  };
}

/**
 * @param {{
 *   type?: string, timestamp?: string,
 *   payload?: {
 *     type?: string, model?: string,
 *     info?: {
 *       last_token_usage?: {
 *         input_tokens?: unknown, output_tokens?: unknown,
 *         cached_input_tokens?: unknown, cache_write_input_tokens?: unknown
 *       }
 *     }
 *   }
 * } | null | undefined} o
 * @param {{ model?: string }} ctx
 * @returns {UsageRecord | null}
 */
export function codexLine(o, ctx) {
  if (!o) return null;
  const p = o.payload || {};
  if (o.type === "turn_context" || o.type === "session_meta") {
    if (p.model) ctx.model = String(p.model);
    return null;
  }
  if (o.type !== "event_msg" || p.type !== "token_count" || !p.info || !p.info.last_token_usage) return null;
  const u = p.info.last_token_usage;
  const cached = num(u.cached_input_tokens);
  return {
    provider: "codex", model: ctx.model || "", day: dayOf(Date.parse(o.timestamp || "")),
    in: Math.max(0, num(u.input_tokens) - cached), out: num(u.output_tokens),
    cacheWrite: num(u.cache_write_input_tokens), cacheWrite1h: 0, cacheRead: cached,
  };
}

/**
 * @param {{
 *   role?: string, modelID?: string, cost?: unknown,
 *   time?: { created?: unknown },
 *   tokens?: {
 *     input?: unknown, output?: unknown, reasoning?: unknown,
 *     cache?: { write?: unknown, read?: unknown }
 *   }
 * } | null | undefined} o
 * @returns {UsageRecord | null}
 */
export function opencodeMessage(o) {
  if (!o || o.role !== "assistant" || !o.tokens) return null;
  const t = o.tokens, c = t.cache || {};
  /** @type {UsageRecord} */
  const rec = {
    provider: "opencode", model: String(o.modelID || ""), day: o.time && o.time.created != null ? dayOf(num(o.time.created)) : "",
    in: num(t.input), out: num(t.output) + num(t.reasoning), cacheWrite: num(c.write), cacheWrite1h: 0, cacheRead: num(c.read),
  };
  if (num(o.cost) > 0) rec.cost = num(o.cost);
  return rec;
}

const RATE_KEYS = /** @type {const} */ (["in", "out", "cacheRead", "cacheWrite", "cacheWrite1h", "long"]);

/**
 * The row for a model as priced on a day (YYYY-MM-DD, local; today when not given): the first row whose `match`
 * fits, with the prices of its last change dated on or before that day in place of its own.
 * @param {PriceTable} table @param {unknown} model @param {string} [day] @returns {PriceRow | null}
 */
export function priceOf(table, model, day) {
  const m = String(model || "").toLowerCase();
  const on = day || dayOf(Date.now());
  for (const row of (table && table.models) || []) {
    if (!new RegExp(row.match).test(m)) continue;
    const change = (row.changes || []).filter(c => c && c.from <= on).sort((a, b) => (a.from < b.from ? -1 : 1)).pop();
    if (!change) return row;
    /** @type {PriceRow} */
    const out = { ...row };
    for (const k of RATE_KEYS) delete out[k];
    return Object.assign(out, Object.fromEntries(RATE_KEYS.filter(k => change[k] != null).map(k => [k, change[k]])));
  }
  return null;
}

/**
 * A row's prices per million tokens for one request: its long-prompt prices when the request's prompt (fresh input,
 * cache reads and cache writes) reaches `long.minPrompt`, cache prices the table's defaults times input when unnamed.
 * @param {PriceTable} table @param {PriceRow} row @param {number} [prompt] @returns {RateCard}
 */
export function ratesOf(table, row, prompt) {
  const p = row.long && prompt != null && prompt >= row.long.minPrompt ? row.long : row;
  const d = (table && table.defaults) || {};
  return {
    in: p.in, out: p.out,
    read: p.cacheRead != null ? p.cacheRead : p.in * (d.cacheRead ?? 0.1),
    write5m: p.cacheWrite != null ? p.cacheWrite : p.in * (d.cacheWrite5m ?? 1.25),
    write1h: p.cacheWrite1h != null ? p.cacheWrite1h : p.in * (d.cacheWrite1h ?? 2),
  };
}

/** @param {PriceTable} table @param {UsageRecord} rec @returns {number | null} */
export function costOf(table, rec) {
  if (typeof rec.cost === "number") return rec.cost;
  const p = priceOf(table, rec.model, rec.day);
  if (!p) return null;
  const r = ratesOf(table, p, rec.in + rec.cacheRead + rec.cacheWrite + rec.cacheWrite1h);
  return (rec.in * r.in + rec.out * r.out + rec.cacheWrite * r.write5m + rec.cacheWrite1h * r.write1h + rec.cacheRead * r.read) / 1e6;
}

/** @param {DaysMap} days @param {UsageRecord | null | undefined} rec @param {number | null | undefined} cost */
export function add(days, rec, cost) {
  if (!rec || !rec.day) return;
  const prov = (days[rec.provider] ||= {});
  const d = (prov[rec.day] ||= { tokens: 0, cost: 0, unpriced: 0, models: {} });
  const tokens = rec.in + rec.out + rec.cacheWrite + rec.cacheWrite1h + rec.cacheRead;
  d.tokens += tokens;
  if (cost == null) d.unpriced += tokens; else d.cost += cost;
  if (rec.model) d.models[rec.model] = (d.models[rec.model] || 0) + tokens;
}

/** @param {DaysMap} days @param {string} today @param {number} keep */
export function prune(days, today, keep) {
  const cut = dayOf(Date.parse(today + "T12:00:00") - keep * 86400000);
  let changed = false;
  for (const p of Object.keys(days)) for (const d of Object.keys(days[p])) if (d < cut) {
    delete days[p][d];
    changed = true;
  }
  return changed;
}

/**
 * @param {DaysMap} days
 * @param {string} today
 * @param {number} [n]
 * @returns {Record<string, { today: { tokens: number, cost: number, priced: boolean }, week: { tokens: number, cost: number, priced: boolean } }>}
 */
export function summary(days, today, n = 7) {
  const from = dayOf(Date.parse(today + "T12:00:00") - (n - 1) * 86400000);
  /** @type {Record<string, { today: { tokens: number, cost: number, priced: boolean }, week: { tokens: number, cost: number, priced: boolean } }>} */
  const out = {};
  for (const [p, byDay] of Object.entries(days)) {
    const t = byDay[today] || { tokens: 0, cost: 0, unpriced: 0 };
    let wt = 0, wc = 0, wu = 0;
    for (const [d, v] of Object.entries(byDay)) if (d >= from && d <= today) { wt += v.tokens; wc += v.cost; wu += v.unpriced; }
    out[p] = {
      today: { tokens: t.tokens, cost: round(t.cost), priced: t.unpriced < t.tokens || t.tokens === 0 },
      week: { tokens: wt, cost: round(wc), priced: wu < wt || wt === 0 },
    };
  }
  return out;
}
/** @param {number} v @returns {number} */
const round = (v) => Math.round(v * 100) / 100;

/** @param {number} n @returns {string} */
export function tokensText(n) {
  if (n >= 1e9) return (n / 1e9).toFixed(1) + "B";
  if (n >= 1e6) return (n / 1e6).toFixed(n >= 1e8 ? 0 : 1) + "M";
  if (n >= 1e3) return Math.round(n / 1e3) + "K";
  return String(Math.round(n));
}

/** @param {ByteBufferLike} buf @returns {{ lines: string[], used: number }} */
export function completeLines(buf) {
  const end = buf.lastIndexOf(10);
  if (end < 0) return { lines: [], used: 0 };
  return { lines: buf.subarray(0, end).toString("utf8").split("\n"), used: end + 1 };
}
