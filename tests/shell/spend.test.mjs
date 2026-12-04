// Spend from local agent logs (lib/spend.mjs, bin/kuwai-spend).
import { describe, expect, test } from 'bun:test';
import { mkdtempSync, mkdirSync, writeFileSync, appendFileSync, readFileSync } from 'node:fs';
import { join } from 'node:path';
import { tmpdir } from 'node:os';
import { spawnSync } from 'node:child_process';
import { claudeLine, codexLine, opencodeMessage, priceOf, ratesOf, costOf, add, summary, dayOf, tokensText, completeLines } from '../../lib/spend.mjs';
import { turnCost, costs } from '../../lib/t3usage.mjs';

const prices = JSON.parse(readFileSync(new URL('../../lib/spend-prices.json', import.meta.url), 'utf8'));
const at = '2026-11-20T10:00:00.000Z';
const claude = (id, model, u) => ({ type: 'assistant', timestamp: at, message: { id, model, usage: u } });

describe('reading the logs', () => {
  test('a Claude Code message: its tokens, 1-hour cache writes apart', () => {
    const r = claudeLine(claude('m1', 'claude-opus-5-5', { input_tokens: 2, output_tokens: 251, cache_creation_input_tokens: 29457, cache_read_input_tokens: 24569, cache_creation: { ephemeral_1h_input_tokens: 29457, ephemeral_5m_input_tokens: 0 } }));
    expect(r).toMatchObject({ provider: 'claude', id: 'm1', in: 2, out: 251, cacheWrite: 0, cacheWrite1h: 29457, cacheRead: 24569, day: dayOf(Date.parse(at)) });
    expect(claudeLine({ type: 'user', message: { content: 'hi' } })).toBeNull();
  });
  test('Codex: the model from turn_context, cached input taken out of input', () => {
    const ctx = {};
    expect(codexLine({ type: 'turn_context', payload: { model: 'gpt-5.5-codex' } }, ctx)).toBeNull();
    const r = codexLine({ type: 'event_msg', timestamp: at, payload: { type: 'token_count', info: { last_token_usage: { input_tokens: 29726, cached_input_tokens: 6912, output_tokens: 217 } } } }, ctx);
    expect(r).toMatchObject({ provider: 'codex', model: 'gpt-5.5-codex', in: 22814, cacheRead: 6912, out: 217 });
  });
  test('opencode: its own cost when it has one; reasoning counts as output', () => {
    const r = opencodeMessage({ role: 'assistant', modelID: 'claude-opus-4.5', time: { created: Date.parse(at) }, cost: 0.42, tokens: { input: 10, output: 5, reasoning: 3, cache: { read: 100, write: 7 } } });
    expect(r).toMatchObject({ provider: 'opencode', in: 10, out: 8, cacheRead: 100, cacheWrite: 7, cost: 0.42 });
    expect(costOf(prices, r)).toBe(0.42);
    expect(opencodeMessage({ role: 'assistant', modelID: 'claude-opus-4.5', tokens: { input: 1, output: 1 } }).day).toBe('');
  });
});

describe('pricing', () => {
  test('current models from the table, cache reads and writes as it says', () => {
    expect(priceOf(prices, 'claude-opus-5-5')).toMatchObject({ in: 4, out: 20, cacheRead: 0.2 });
    expect(priceOf(prices, 'claude-sonnet-5')).toMatchObject({ in: 2 });
    expect(priceOf(prices, 'claude-sonnet-5-5')).toMatchObject({ cacheRead: 0.1 });
    // 1M in, 1M out, 1M 5-minute writes (1.25×), 1M 1-hour writes (2×), 1M reads.
    const c = costOf(prices, { provider: 'claude', model: 'claude-opus-5-5', in: 1e6, out: 1e6, cacheWrite: 1e6, cacheWrite1h: 1e6, cacheRead: 1e6 });
    expect(c).toBeCloseTo(4 + 20 + 5 + 8 + 0.2, 6);
  });
  test('a model the table doesn\'t know: tokens without a price', () => {
    expect(costOf(prices, { provider: 'codex', model: 'gpt-5.5-codex', in: 1, out: 1, cacheWrite: 0, cacheWrite1h: 0, cacheRead: 0 })).toBeNull();
    const days = {};
    add(days, { provider: 'codex', model: 'x', day: '2026-11-20', in: 10, out: 0, cacheWrite: 0, cacheWrite1h: 0, cacheRead: 0 }, null);
    expect(summary(days, '2026-11-20').codex.today).toEqual({ tokens: 10, cost: 0, priced: false });
  });
  test('today and the last seven days', () => {
    const days = {};
    const rec = (day, n) => ({ provider: 'claude', model: 'claude-haiku-5-5', day, in: n, out: 0, cacheWrite: 0, cacheWrite1h: 0, cacheRead: 0 });
    add(days, rec('2026-11-20', 1e6), 0.1);
    add(days, rec('2026-11-14', 1e6), 0.1);
    add(days, rec('2026-11-13', 1e6), 0.1);           // eight days back: not in the week
    const s = summary(days, '2026-11-20');
    expect(s.claude.today.tokens).toBe(1e6);
    expect(s.claude.week).toEqual({ tokens: 2e6, cost: 0.2, priced: true });
    expect(tokensText(1234567)).toBe('1.2M');
    expect(tokensText(845000)).toBe('845K');
  });
  test('only complete lines, offsets in bytes', () => {
    const { lines, used } = completeLines(Buffer.from('é1\né2\npart'));
    expect(lines).toEqual(['é1', 'é2']);
    expect(used).toBe(Buffer.byteLength('é1\né2\n'));
  });
});

describe('dated prices and long prompts', () => {
  const rec = (model, day, u) => ({ provider: 'x', model, day, in: 0, out: 0, cacheWrite: 0, cacheWrite1h: 0, cacheRead: 0, ...u });
  test('Gemini 3.8 Flash doubles on 2027-01-01, not the day before', () => {
    expect(priceOf(prices, 'gemini-3.8-flash', '2026-12-31')).toMatchObject({ in: 0.75, out: 3.75, cacheRead: 0.075 });
    expect(priceOf(prices, 'gemini-3.8-flash-high', '2027-01-01')).toMatchObject({ in: 1.5, out: 7.5, cacheRead: 0.15 });
    expect(costOf(prices, rec('gemini-3.8-flash', '2026-12-31', { in: 1e6, out: 1e6 }))).toBeCloseTo(4.5, 9);
    expect(costOf(prices, rec('gemini-3.8-flash', '2027-01-01', { in: 1e6, out: 1e6 }))).toBeCloseTo(9, 9);
  });
  test('Gemini 4 Carbon and Argon: introductory to 2026-11-30, standard from 2026-12-01', () => {
    expect(priceOf(prices, 'gemini-4-carbon', '2026-11-30')).toMatchObject({ in: 2, out: 10 });
    expect(priceOf(prices, 'gemini-4-argon', '2026-12-01')).toMatchObject({ in: 4, out: 20, cacheRead: 0.2 });
  });
  test('a change replaces every price: one it leaves out falls back to the defaults, not the old price', () => {
    const t = { defaults: { cacheRead: 0.1 }, models: [{ match: '^m$', in: 1, out: 2, cacheRead: 0.5, changes: [{ from: '2027-01-01', in: 3, out: 6 }] }] };
    expect(ratesOf(t, /** @type {any} */ (priceOf(t, 'm', '2027-02-01'))).read).toBeCloseTo(0.3, 9);
    expect(priceOf(t, 'm', '2026-12-31')).toMatchObject({ in: 1, cacheRead: 0.5 });
  });
  test('the latest change on or before the day wins, whatever order they are written in', () => {
    const t = { models: [{ match: '^m$', in: 1, out: 1, changes: [{ from: '2027-06-01', in: 9, out: 9 }, { from: '2027-01-01', in: 5, out: 5 }] }] };
    expect(priceOf(t, 'm', '2027-03-01')).toMatchObject({ in: 5 });
    expect(priceOf(t, 'm', '2027-06-01')).toMatchObject({ in: 9 });
  });
  test('without a day, today\'s price', () => {
    const t = { models: [{ match: '^m$', in: 1, out: 1, changes: [{ from: '2000-01-01', in: 2, out: 2 }, { from: '9999-01-01', in: 3, out: 3 }] }] };
    expect(priceOf(t, 'm')).toMatchObject({ in: 2 });
  });
  test('an unknown model has no price on any day', () => {
    expect(priceOf(prices, 'gemini-9-ultra', '2027-01-01')).toBeNull();
    expect(costOf(prices, rec('gemini-9-ultra', '2027-01-01', { in: 1 }))).toBeNull();
  });
  test('Haiku 5.5 over 100,000 prompt tokens, cache reads counted in the prompt', () => {
    expect(costOf(prices, rec('claude-haiku-5-5', '2026-12-05', { in: 100000, out: 1e6 }))).toBeCloseTo(0.01 + 0.5, 9);
    expect(costOf(prices, rec('claude-haiku-5-5', '2026-12-05', { in: 1, cacheRead: 100000, out: 1e6 }))).toBeCloseTo((1 * 0.5 + 100000 * 0.05) / 1e6 + 2.5, 9);
  });
  test('GPT-6.2 Sol: cache writes at 1.25x, past 272K the long prices', () => {
    expect(costOf(prices, rec('gpt-6.2-sol', '2026-12-05', { in: 1e5, cacheWrite: 1e5, cacheRead: 7e4, out: 1e4 })))
      .toBeCloseTo((1e5 * 2 + 1e5 * 2.5 + 7e4 * 0.1 + 1e4 * 10) / 1e6, 9);
    expect(costOf(prices, rec('gpt-6.2-sol', '2026-12-05', { in: 272001, out: 1e6 }))).toBeCloseTo(272001 * 4 / 1e6 + 15, 9);
  });
  test('T3 turn totals are priced on their own day', () => {
    const t = { model: 'gemini-3.8-flash', input: 1e6, cached: 0, creation: 0, output: 0 };
    expect(turnCost({ ...t, day: '2026-12-31' }, prices).cost).toBeCloseTo(0.75, 9);
    expect(turnCost({ ...t, day: '2027-01-01' }, prices).cost).toBeCloseTo(1.5, 9);
    const r = costs([{ kind: 'thread', id: 'a', model: 'gemini-3.8-flash', day: '2026-12-31', input: 1e6, cached: 0, creation: 0, output: 0, gaps: 0 },
      { kind: 'thread', id: 'a', model: 'gemini-3.8-flash', day: '2027-01-01', input: 1e6, cached: 0, creation: 0, output: 0, gaps: 0 }], prices);
    expect(r.threads.a.cost).toBeCloseTo(2.25, 9);
  });
});

describe('the price list itself', () => {
  const rows = prices.models;
  test('every row and dated change names two sources, the provider\'s own first, and the day they were checked', () => {
    for (const r of [...rows, ...rows.flatMap(x => x.changes || [])]) {
      expect(r.sources.length).toBeGreaterThanOrEqual(2);
      for (const u of r.sources) expect(u).toMatch(/^https:\/\//);
      expect(r.checked).toMatch(/^\d{4}-\d{2}-\d{2}$/);
    }
  });
  test('changes are dated days, every price a positive number, each match a valid expression', () => {
    for (const r of rows) {
      expect(() => new RegExp(r.match)).not.toThrow();
      for (const x of [r, r.long, ...(r.changes || [])].filter(Boolean)) {
        expect(x.in).toBeGreaterThan(0);
        expect(x.out).toBeGreaterThan(0);
      }
      for (const c of r.changes || []) expect(c.from).toMatch(/^\d{4}-\d{2}-\d{2}$/);
    }
  });
  test('the models T3 lists here are priced, each by the row meant for it', () => {
    const want = { 'claude-fable-5-1': 10, 'claude-opus-4-5': 5, 'claude-opus-5': 5, 'claude-sonnet-4-6': 3, 'gpt-6-sol': 2, 'gpt-5.6-terra': 2,
      'gpt-5.4-mini': 0.75, 'gemini-3.6-flash-low': 0.75, 'gemini-3.7-flash-high': 0.75, 'gemini-3.1-pro-low': 2, 'grok-4.7': 2, 'grok-4.20': 1.25 };
    for (const [m, i] of Object.entries(want)) expect(priceOf(prices, m, '2026-12-05')?.in).toBe(i);
    expect(priceOf(prices, 'claude-fable-5-1')).toMatchObject({ cacheRead: 0.25 });
    expect(priceOf(prices, 'gemini-3.8-flash-lite-tts')).toBeNull();
  });
});

describe('kuwai-spend reads only what is new', () => {
  const bin = new URL('../../bin/kuwai-spend', import.meta.url).pathname;
  test('appended lines are counted once, a repeated message id once, a half-written line waits', () => {
    const home = mkdtempSync(join(tmpdir(), 'kuwai-spend-'));
    const dir = join(home, '.claude/projects/p');
    mkdirSync(dir, { recursive: true });
    const log = join(dir, 's.jsonl');
    const now = new Date().toISOString();
    const line = (id, n) => JSON.stringify({ type: 'assistant', timestamp: now, message: { id, model: 'claude-haiku-5-5', usage: { input_tokens: n, output_tokens: 0 } } }) + '\n';
    const run = () => {
      const r = spawnSync('node', [bin], { env: { HOME: home, XDG_CACHE_HOME: join(home, 'cache'), PATH: process.env.PATH }, encoding: 'utf8' });
      return JSON.parse(r.stdout.trim().split('\n').pop()).providers.claude.today.tokens;
    };
    writeFileSync(log, line('a', 100) + line('a', 100) + line('b', 10));   // a's second block repeats its usage
    expect(run()).toBe(110);
    appendFileSync(log, line('c', 1));
    expect(run()).toBe(111);
    expect(run()).toBe(111);                                               // nothing new: nothing added
    appendFileSync(log, '{"type":"assistant","timestamp":"' + now);        // half a line: waits
    expect(run()).toBe(111);
  });
});
