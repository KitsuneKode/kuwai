import { describe, expect, test } from 'bun:test';
import { readFileSync } from 'node:fs';

const src = readFileSync(new URL('../../shell/services/Activities.qml', import.meta.url), 'utf8');

describe('the privacy dot ignores kuwai\'s own audio plumbing', () => {
  test('the dictation mic filter (kuwai_*) and passive streams are not apps using the mic', () => {
    expect(src).toContain('if (/^kuwai_/.test(p["node.name"] || "") || p["node.passive"] === true || p["node.passive"] === "true") return true;');
  });
});
