import { describe, expect, test } from 'bun:test';
import { readFileSync } from 'node:fs';
import * as D from '../../shell/services/dictationLive.mjs';
import { surface } from "../helpers/surfaces.mjs";

const take = { id: '1795883552041990133', since: 1795883552206 };
const record = (over) => ({ outcome: 'delivered', take_id: take.id, session_started_at_ms: take.since, chars: 42, limit_reached: false, at_ms: take.since + 9000, ...over });

describe('how a take ended', () => {
  test('voxtype’s outcomes become the island’s endings', () => {
    const cases = { ok: 'delivered', delivered: 'delivered', output_complete: 'delivered', clipboard_only: 'clipboard',
      recovered: 'recovered', private_not_inserted: 'private', cancelled: 'cancelled', no_speech: 'nothing', too_short: 'nothing',
      empty: 'nothing', no_input: 'silent', error: 'failed', failed: 'failed', output_failed: 'untyped',
      window_closed: 'clipboard', audio_kept: 'failed' };
    for (const [outcome, kind] of Object.entries(cases)) expect(D.ending(record({ outcome }), take).kind).toBe(kind);
  });
  test('an outcome from an earlier take or another take is not this one’s', () => {
    expect(D.ending(record({ at_ms: take.since - 60000 }), take)).toBeNull();
    expect(D.ending(record({ take_id: '17' }), take)).toBeNull();
    expect(D.ending(record({ take_id: undefined }), take).kind).toBe('delivered');
    expect(D.ending(record({ outcome: 'something new' }), take)).toBeNull();
    expect(D.ending(null, take)).toBeNull();
  });
  test('a take cut by the time limit says so', () => {
    const e = D.ending(record({ outcome: 'error', limit_reached: true }), take);
    expect(D.said('failed', '', e.limit ? 'limit' : '')).toBe('Too long to write out');
  });
  test('each ending holds long enough to read, the one to act on longest', () => {
    for (const k of D.ENDINGS) expect(D.holdFor(k)).toBeGreaterThan(1000);
    expect(D.holdFor('recovered')).toBeGreaterThan(D.holdFor('failed'));
    expect(D.holdFor('delivered')).toBeLessThan(D.holdFor('failed'));
  });
});

describe('the phase the island shows', () => {
  test('listening, and the three ways it goes wrong, in order of what to fix first', () => {
    expect(D.phase({ state: 'recording' })).toBe('listening');
    expect(D.phase({ state: 'streaming', quiet: true })).toBe('quiet');
    expect(D.phase({ state: 'streaming', quiet: true, silent: true })).toBe('silent-mic');
    expect(D.phase({ state: 'streaming', quiet: true, silent: true, muted: true })).toBe('muted');
  });
  test('writing, then the ending, then nothing', () => {
    expect(D.phase({ state: 'transcribing', ending: { kind: 'delivered' } })).toBe('writing');
    expect(D.phase({ state: 'idle', ending: { kind: 'delivered' } })).toBe('delivered');
    expect(D.phase({ state: 'idle', ending: null })).toBe('');
    expect(D.phase({ state: 'review', ending: null })).toBe('');
  });
  test('too quiet: three seconds in, no words, no voice lately', () => {
    expect(D.tooQuiet({ elapsed: 2900, text: '', lastSpeech: 0, now: 10000 })).toBe(false);
    expect(D.tooQuiet({ elapsed: 3200, text: '', lastSpeech: 0, now: 10000 })).toBe(true);
    expect(D.tooQuiet({ elapsed: 3200, text: 'so', lastSpeech: 0, now: 10000 })).toBe(false);
    expect(D.tooQuiet({ elapsed: 3200, text: '', lastSpeech: 9500, now: 10000 })).toBe(false);
  });
  test('a mic that sends nothing is told apart from a quiet one only when it is being read', () => {
    expect(D.micSilent({ feeding: true, elapsed: 3000, lastSignal: 0 })).toBe(true);
    expect(D.micSilent({ feeding: false, elapsed: 3000, lastSignal: 0 })).toBe(false);
    expect(D.micSilent({ feeding: true, elapsed: 3000, lastSignal: 5 })).toBe(false);
  });
});

describe('words: one place, never twice, never private', () => {
  const base = { phase: 'listening', hidden: false, inField: false, open: true, text: 'so the idea is we cache the tokens', final: '' };
  test('where the field can’t show them, the island does', () => {
    expect(D.words(base)).toEqual({ mode: 'live', text: base.text });
    expect(D.words({ ...base, phase: 'writing' }).mode).toBe('live');
  });
  test('where the field shows them, the island shows none, at delivery too', () => {
    expect(D.words({ ...base, inField: true }).mode).toBe('');
    expect(D.words({ ...base, inField: true, phase: 'delivered', final: 'Done.' }).mode).toBe('');
  });
  test('a private take or a shared screen: no words, ever', () => {
    for (const phase of ['listening', 'writing', 'delivered']) expect(D.words({ ...base, phase, hidden: true, final: 'secret' }).mode).toBe('');
  });
  test('not before the field has had its moment to say it shows them', () => {
    expect(D.words({ ...base, open: false }).mode).toBe('');
  });
  test('delivered: the first line of what was typed', () => {
    expect(D.words({ ...base, phase: 'delivered', final: '\n  Ship it on Friday.\nSecond line' })).toEqual({ mode: 'final', text: 'Ship it on Friday.' });
    expect(D.words({ ...base, phase: 'delivered', final: '' }).mode).toBe('');
  });
  test('a kept take says how to bring it back, with no words in it', () => {
    expect(D.words({ ...base, phase: 'recovered', hidden: true })).toEqual({ mode: 'note', text: 'Click to bring it back' });
  });
  test('a long take keeps its newest words, cut at a word', () => {
    const long = Array.from({ length: 200 }, (_, i) => 'word' + i).join(' ');
    const t = D.tail(long);
    expect(t.length).toBeLessThanOrEqual(D.LIVE_CHARS + 1);
    expect(t.endsWith('word199')).toBe(true);
    expect(t.startsWith('…word')).toBe(true);
  });
  test('the cleaned text is this take’s only', () => {
    expect(D.finalText('1795883560000\nHello there.', take.since)).toBe('Hello there.');
    expect(D.finalText('1795880000000\nOld take.', take.since)).toBe('');
    expect(D.finalText('garbage', take.since)).toBe('');
  });
});

describe('what it says', () => {
  test('where the text goes, in the app’s own name', () => {
    expect(D.appName('com.t3tools.T3Code', 'T3 Code')).toBe('T3 Code');
    expect(D.appName('kitty', '')).toBe('Kitty');
    expect(D.appName('org.kde.dolphin', '')).toBe('Dolphin');
    expect(D.appName('', '')).toBe('');
    expect(D.appName('x', 'An application with a very long name indeed').length).toBe(24);
    expect(D.said('delivered', 'Kitty')).toBe('Typed into Kitty');
    expect(D.said('delivered', '')).toBe('Typed');
    expect(D.said('listening', 'T3 Code')).toBe('T3 Code');
  });
  test('every phase has words, a tone and (for an ending) a mark', () => {
    for (const p of D.LIVE.concat(['writing'], D.ENDINGS)) {
      expect(D.said(p, 'Kitty') || p === 'listening').toBeTruthy();
      expect(D.TONES.concat(['quiet'])).toContain(D.tone(p));
    }
    for (const p of D.ENDINGS) expect(D.glyph(p)).toBeTruthy();
  });
  test('no helper names, exit codes or paths', () => {
    for (const p of D.LIVE.concat(['writing'], D.ENDINGS)) expect(D.said(p, 'Kitty')).not.toMatch(/voxtype|shuush|exit|\/|code \d/i);
  });
  test('the clock', () => {
    expect(D.clock(0)).toBe('0:00');
    expect(D.clock(65400)).toBe('1:05');
    expect(D.clock(4512000)).toBe('1:15:12');
  });
});

describe('takes waiting to be written', () => {
  test('counted from the takes that started and have not ended, without the one in hand', () => {
    let p = D.started([], 'a', 1000);
    p = D.started(p, 'b', 2000);
    expect(D.waiting(p, 'recording', 'b')).toBe(1);
    p = D.finished(p, 'a');
    expect(D.waiting(p, 'recording', 'b')).toBe(0);
    expect(D.waiting(D.started(p, 'c', 3000), 'idle', 'c')).toBe(0);
  });
  test('a take whose end was never seen is forgotten', () => {
    const p = D.started(D.started([], 'a', 0), 'b', D.PENDING_MS + 1);
    expect(p.map(x => x.id)).toEqual(['b']);
  });
});

describe('the waveform', () => {
  test('five bars, loudest in the middle, a syllable spreading outwards', () => {
    let h = [];
    h = D.ripple(h, 1);
    const first = D.bars(h);
    expect(first.length).toBe(D.BARS);
    expect(first[2]).toBeGreaterThan(first[0]);
    for (let i = 0; i < 4; i++) h = D.ripple(h, 0);
    expect(D.bars(h)[2]).toBe(0);
    expect(D.bars(h)[0]).toBeGreaterThan(0);
  });
  test('quiet is flat', () => {
    expect(D.bars([]).every(v => v === 0)).toBe(true);
  });
});

describe('a terminal take shows its words at once', () => {
  test('terminals never show words in the field, so the pill does not wait for them', () => {
    for (const cls of ['kitty', 'foot', 'footclient', 'Alacritty', 'org.wezfurlong.wezterm', 'com.mitchellh.ghostty', 'org.kde.konsole', 'xterm'])
      expect(D.wordsWaitFor(cls)).toBe(0);
  });
  test('a window that may show words in the field keeps the wait', () => {
    for (const cls of ['firefox', 'com.t3tools.T3Code', 'org.gnome.TextEditor', 'code', 'stack', ''])
      expect(D.wordsWaitFor(cls)).toBe(D.WORDS_WAIT_MS);
    expect(D.wordsWaitFor(null)).toBe(D.WORDS_WAIT_MS);
    expect(D.wordsWaitFor(undefined)).toBe(D.WORDS_WAIT_MS);
  });
  test('the island opens the words without the timer for a terminal, and knows the take\'s window class', () => {
    const live = readFileSync(new URL('../../shell/services/DictationLive.qml', import.meta.url), 'utf8');
    expect(live).toContain('const wait = D.wordsWaitFor(targetClass);');
    expect(live).toContain('if (wait <= 0) { wordsWait.stop(); wordsOpen = true; return; }');
    expect(live).toContain('root.targetClass = String(w.class || "");');
  });
});

describe('after a take: undo it or paste it again', () => {
  test('a typed take can be undone or pasted again; one left on the clipboard can be pasted', () => {
    expect(D.afterTake('delivered')).toEqual(['undo', 'paste']);
    expect(D.afterTake('clipboard')).toEqual(['paste']);
    for (const p of ['', 'listening', 'writing', 'cancelled', 'failed', 'recovered', 'private', 'did'])
      expect(D.afterTake(p)).toEqual([]);
  });
  test('nothing is offered while the words are hidden', () => {
    expect(D.afterTake('delivered', true)).toEqual([]);
  });
  test('the panel offers both through shuush, and holds the ending while it is open', () => {
    const read = p => readFileSync(new URL('../../shell/' + p, import.meta.url), 'utf8');
    const live = read('services/DictationLive.qml');
    expect(live).toContain('function undoLast() { Quickshell.execDetached([Paths.bin + "/kuwai-clip", "undo-last"]); }');
    expect(live).toContain('function pasteLast() { Quickshell.execDetached([Paths.bin + "/kuwai-clip", "paste-last", "clean"]); }');
    expect(live).toContain('if (root.keepEnding()) return;');
    expect(live).toContain('if (!after.length || Island.panel !== "dictation") return false;');
    const panel = read('modules/island/DictationPanel.qml');
    expect(panel).toContain('onClicked: DictationLive.undoLast()');
    expect(panel).toContain('onClicked: DictationLive.pasteLast()');
  });
});

describe('wiring', () => {
  const read = p => readFileSync(new URL('../../shell/' + p, import.meta.url), 'utf8');
  test('the pill owns every take by default; the island hosts them only when chosen', () => {
    const schema = JSON.parse(read('config/settings-schema.json'));
    const e = schema.settings.find(s => s.key === 'dictationPill');
    expect(e.default).toBe('ticker');
    expect(e.enum[0]).toBe('ticker');
    expect(e.enum).toContain('island');
    expect(read('modules/voxtype/VoxtypeHost.qml')).toContain('sh.state.osdSuppressed || Settings.dictationPill === "island"');
    const live = read('services/DictationLive.qml');
    expect(live).toContain('readonly property bool inIsland: (hosts && onStage) || waking');
    expect(surface("shell/modules/island/IslandBar.qml")).toContain('readonly property bool voxHere: DictationLive.inIsland && (');
  });
  test('the pill shows on the take\'s screen and asks the host for Sound', () => {
    const host = read('modules/voxtype/VoxtypeHost.qml');
    expect(host).toContain('const take = DictationLive.onStage || Activities.voxActive ? DictationLive.takeScreen : "";');
    expect(host).toContain('path: host.runtime + "/kuwai/voxtype-pill-ask"');
    expect(host).toContain('if ((a.open !== "sound" && a.open !== "review") || !(Math.abs(Date.now() - Number(a.at)) < 5000)');
    expect(host).toContain('if (a.open === "review") { if (DictationLive.asking) DictationLive.open(');
    expect(host).toContain('if (host.kuu && host.kuu.state !== "gone" && host.kuu.monitor && Screens.present(host.kuu.monitor)) return host.kuu.monitor === name;');
    expect(read('modules/voxtype/VoxTarget.qml')).toContain('{ hide: Notifs.sharing, contrast: Theme.contrast, tag: tagAt ? Object.assign({ monitor: box.monitor }, tagAt) : null }');
  });
  test('the dictation panel never takes the keyboard from the window the words go to', () => {
    expect(read('services/Island.qml')).toContain('readonly property bool keyless: previewing || panel === "dictation"');
    const bar = surface("shell/modules/island/IslandBar.qml");
    expect(bar).toContain('(panelHere && !Island.keyless)');
    expect(bar).toContain('active: win.panelHere && win.armed && !Island.keyless');
    expect(bar).not.toContain('!Island.previewing');
    expect(read('services/KeyOwner.qml')).toContain('!Island.keyless');
  });
  test('words from outside are plain text', () => {
    for (const f of ['modules/island/DictationWords.qml', 'modules/island/DictationPanel.qml', 'modules/island/DictationMark.qml'])
      expect(read(f)).not.toMatch(/textFormat:\s*Text\.(RichText|StyledText|MarkdownText)/);
  });
});

describe('the Do key, in the same slot as a take', () => {
  const now = 1_800_000_000_000;
  test('a fresh receipt from the Do key is an ending; a stale or unknown one is not', () => {
    expect(D.doEnding({ result: 'sent', at_ms: now - 200, take_id: '9', class: 'kitty' }, now))
      .toEqual({ kind: 'sent', at: now - 200, take: '9', cls: 'kitty', chars: 0, limit: false });
    expect(D.doEnding({ result: 'gone', at_ms: now - 100 }, now).kind).toBe('send-gone');
    expect(D.doEnding({ result: 'moved', at_ms: now }, now).kind).toBe('send-moved');
    expect(D.doEnding({ result: 'commands', at_ms: now }, now).kind).toBe('commands');
    expect(D.doEnding({ result: 'waiting', at_ms: now }, now)).toBeNull();
    expect(D.doEnding({ result: 'sent', at_ms: now - D.DO_FRESH_MS - 1 }, now)).toBeNull();
    expect(D.doEnding(null, now)).toBeNull();
  });
  test('it says where it went, or why it went nowhere', () => {
    expect(D.said('sent', 'T3 Code')).toBe('Sent · T3 Code');
    expect(D.said('sent', '')).toBe('Sent');
    expect(D.said('send-gone', 'Kitty')).toBe('Not sent · window closed');
    expect(D.said('send-moved', 'Kitty')).toBe('Not sent · focus moved');
    expect(D.said('commands', '')).toBe('Commands are off');
    expect(D.tone('sent')).toBe('done');
    expect(D.tone('send-gone')).toBe('warn');
    expect(D.phase({ state: 'idle', ending: { kind: 'sent' } })).toBe('sent');
    expect(D.holdFor('sent')).toBe(D.holdFor('cancelled'));
  });
  test('its words never show the take', () => {
    expect(D.words({ phase: 'sent', final: 'secret words' })).toEqual({ mode: '', text: '' });
  });
});

describe('a command take (the Do key held)', () => {
  const now = 1_800_000_000_000;
  const read = p => readFileSync(new URL('../../shell/' + p, import.meta.url), 'utf8');
  test('listening and hearing are live, for as long as a take can be; then they are not', () => {
    expect(D.doLive({ result: 'listening', at_ms: now - 5000, take_id: '7', class: 'kitty' }, now))
      .toEqual({ state: 'listening', at: now - 5000, take: '7', cls: 'kitty' });
    expect(D.doLive({ result: 'hearing', at_ms: now - 100 }, now).state).toBe('hearing');
    expect(D.doLive({ result: 'hearing', at_ms: now - D.DO_LIVE_MS.hearing - 1 }, now)).toBeNull();
    expect(D.doLive({ result: 'did', at_ms: now }, now)).toBeNull();
    expect(D.doLive(null, now)).toBeNull();
  });
  test('its own phases: never the dictation pink, never mistaken for a take', () => {
    expect(D.phase({ state: 'recording', command: 'listening' })).toBe('do-listening');
    const wake = { result: 'listening', verb: 'wake', at_ms: 10000 };
    const command = D.doLive(wake, 10500).state;
    expect(D.phase({ state: 'idle', command })).toBe('do-listening');
    expect(D.phase({ state: 'recording', command })).toBe('listening');
    expect(D.phase({ state: 'transcribing', command })).toBe('writing');
    expect(D.doLive(wake, 15001)).toBeNull();
    expect(D.phase({ state: 'recording', command: 'listening', quiet: true })).toBe('do-listening');
    expect(D.phase({ state: 'recording', command: 'listening', muted: true })).toBe('muted');
    expect(D.phase({ state: 'transcribing', command: 'listening' })).toBe('do-working');
    expect(D.phase({ state: 'idle', command: 'hearing' })).toBe('do-working');
    expect(D.phase({ state: 'idle', command: '', ending: { kind: 'did' } })).toBe('did');
    for (const p of ['do-listening', 'do-working']) expect(D.tone(p)).toBe('writing');
    expect(D.LIVE).not.toContain('do-listening');
  });
  test('every ending: what it says, its colour, its mark', () => {
    const cases = [
      [{ result: 'did', verb: 'focus', say: 'Go to T3 Code' }, 'did', 'Go to T3 Code', 'done', 'check'],
      [{ result: 'did', verb: 'send', say: 'Sent · T3 Code' }, 'did', 'Sent · T3 Code', 'done', 'paper-plane-right'],
      [{ result: 'did', verb: 'keys', say: 'Pressed Enter' }, 'did', 'Pressed Enter', 'done', 'check'],
      [{ result: 'ask', verb: 'close', say: 'Close Zen?', until_ms: now + 6000 }, 'do-ask', 'Close Zen? · tap Do', 'warn', 'hand'],
      [{ result: 'ask', verb: 'focus', say: 'Which one?', options: [{ n: 1, say: 'Zen' }, { n: 2, say: 'Firefox' }] }, 'do-ask', 'Which one? · say a number', 'warn', 'hand'],
      [{ result: 'miss', verb: 'miss', heard: 'send this to the team' }, 'do-miss', 'Didn’t catch that', 'quiet', 'question'],
      [{ result: 'miss', verb: 'miss' }, 'do-miss', 'Didn’t catch that', 'quiet', 'question'],
      [{ result: 'nothing', verb: 'listen', hint: ['send', 'scratch that'] }, 'do-nothing', 'Say a command', 'quiet', 'question'],
      [{ result: 'help', verb: 'help', hint: ['send'] }, 'do-help', 'You can say', 'writing', 'command'],
      [{ result: 'not', verb: 'select_all', say: 'Not in a terminal' }, 'do-not', 'Not in a terminal', 'warn', 'prohibit'],
      [{ result: 'failed', verb: 'keys', say: 'Couldn’t press that' }, 'do-failed', 'Couldn’t press that', 'bad', 'warning-circle'],
      [{ result: 'cancelled', verb: 'cancel', say: 'Cancelled' }, 'do-cancelled', 'Cancelled · nothing done', 'quiet', 'x'],
    ];
    for (const [rec, kind, words, tone, glyph] of cases) {
      const e = D.doEnding({ at_ms: now, ...rec }, now);
      expect(e.kind).toBe(kind);
      expect(D.said(kind, 'Kitty', '', e)).toBe(words);
      expect(D.tone(kind)).toBe(tone);
      expect(D.glyph(kind, e.verb)).toBe(glyph);
      expect(D.holdFor(kind, e)).toBeGreaterThan(1000);
    }
  });
  test('a failed tap is still the send’s ending; a failed command is the command’s', () => {
    expect(D.doEnding({ result: 'failed', at_ms: now }, now).kind).toBe('send-failed');
    expect(D.doEnding({ result: 'failed', verb: 'keys', at_ms: now }, now).kind).toBe('do-failed');
  });
  test('a card holds until shuush lets it go, never longer than twice its time', () => {
    const e = D.doEnding({ result: 'ask', at_ms: now, until_ms: now + 6000, say: 'Close Zen?' }, now);
    expect(D.holdFor('do-ask', e)).toBe(6000);
    const long = D.doEnding({ result: 'ask', at_ms: now, until_ms: now + 600000 }, now);
    expect(D.holdFor('do-ask', long)).toBe(2 * D.HOLD_MS['do-ask']);
  });
  test('the words heard: live at the side, the end of them; long ones are cut', () => {
    expect(D.said('do-listening', 'Kitty', '', { heard: '' })).toBe('Say a command');
    expect(D.said('do-listening', 'Kitty', '', { heard: 'go to' })).toBe('go to');
    expect(D.said('do-listening', '', '', { heard: 'press control shift t and then something long enough' }).startsWith('…')).toBe(true);
    const e = D.doEnding({ result: 'miss', at_ms: now, heard: 'x'.repeat(300) }, now);
    expect(D.words({ phase: 'do-miss', heard: e.heard }).text.length).toBeLessThan(125);
  });
  test('what can be said, and which one, under the island; nothing else of a command', () => {
    expect(D.words({ phase: 'do-help', hint: ['send', 'new line'] })).toEqual({ mode: 'final', text: 'send · new line' });
    expect(D.words({ phase: 'do-help', hint: ['send', 'new line', 'scratch that', 'undo'] }).text).toBe('send · new line · scratch that');
    expect(D.words({ phase: 'do-miss', heard: 'send it now' })).toEqual({ mode: 'final', text: '“send it now”' });
    expect(D.words({ phase: 'do-miss', heard: 'send it now', hidden: true })).toEqual({ mode: '', text: '' });
    expect(D.words({ phase: 'do-ask', options: [{ n: 1, say: 'Zen' }, { n: 2, say: 'Firefox' }] })).toEqual({ mode: 'final', text: '1 Zen · 2 Firefox' });
    expect(D.words({ phase: 'do-ask', options: [] })).toEqual({ mode: '', text: '' });
    expect(D.words({ phase: 'do-ask', verb: 'teach', heard: 'nest window', options: [] })).toEqual({ mode: 'final', text: 'Heard “nest window”' });
    expect(D.words({ phase: 'do-ask', verb: 'teach', heard: 'nest window', hidden: true, options: [] })).toEqual({ mode: '', text: '' });
    expect(D.words({ phase: 'did', final: 'a take' })).toEqual({ mode: '', text: '' });
    expect(D.words({ phase: 'do-listening', open: true, text: 'go to' })).toEqual({ mode: '', text: '' });
  });
  test('agents: the approval allow would answer shows while Do is held, never on a shared screen', () => {
    const l = D.doLive({ result: 'listening', at_ms: now, take_id: '7', class: 'kitty', ask: 'Claude · kuwai · Run: npm test', asks: 1 }, now);
    expect(l.ask).toBe('Claude · kuwai · Run: npm test');
    expect(D.words({ phase: 'do-listening', ask: l.ask })).toEqual({ mode: 'final', text: 'Claude · kuwai · Run: npm test' });
    expect(D.words({ phase: 'do-working', ask: l.ask })).toEqual({ mode: 'final', text: 'Claude · kuwai · Run: npm test' });
    expect(D.words({ phase: 'do-listening', ask: l.ask, hidden: true })).toEqual({ mode: '', text: '' });
    expect(D.doLive({ result: 'listening', at_ms: now, ask: 'x'.repeat(300) }, now).ask.length).toBeLessThanOrEqual(D.ASK_CHARS);
  });
  test('agents: a card only a voice answers says so; status is a short summary with the agents under it', () => {
    const v = D.doEnding({ result: 'ask', at_ms: now, until_ms: now + 6000, verb: 'allow_always', say: 'Allow always?', voice: true, what: 'Claude · kuwai · Run: pnpm test' }, now);
    expect(v.voice).toBe(true);
    expect(D.said('do-ask', 'Kitty', '', v)).toBe('Allow always? · say yes');
    expect(D.words({ phase: 'do-ask', what: v.what })).toEqual({ mode: 'final', text: 'Claude · kuwai · Run: pnpm test' });
    expect(D.words({ phase: 'do-ask', what: v.what, hidden: true })).toEqual({ mode: '', text: '' });
    expect(D.words({ phase: 'do-ask', options: [{ n: 1, say: 'Claude · kuwai · Run: npm test' }, { n: 2, say: 'Codex · shuush · Edit: a.qml' }] }).text)
      .toBe('1 Claude · kuwai · 2 Codex · shuush');
    const s = D.doEnding({ result: 'status', at_ms: now, verb: 'status', say: '1 needs you · 2 working', hint: ['1 Claude · kuwai · Approval', '2 Codex · shuush · working', '3 Kiro · working', '4 more'] }, now);
    expect(s.kind).toBe('do-status');
    expect(D.said('do-status', '', '', s)).toBe('1 needs you · 2 working');
    expect(D.said('do-status', '', '', {})).toBe('No agent is working');
    expect(D.words({ phase: 'do-status', hint: s.hint }).text).toBe('1 Claude · kuwai · Approval');
    expect(D.words({ phase: 'do-status', hint: ['1 Claude · Approval', '2 Kiro · working', '3 Codex · working'] }).text).toBe('1 Claude · Approval · 2 Kiro · working');
    expect(D.words({ phase: 'do-status', hint: ['1 Claude · kittymux-production-hotfix · Approval', '2 Codex'] }).text).toBe('1 Claude · kittymux-production-hotfix · Approval');
    expect([D.tone('do-status'), D.glyph('do-status')]).toEqual(['writing', 'robot']);
    expect(D.holdFor('do-status', s)).toBe(6000);
  });
  test('the island answers the card through shuush, values as arguments', () => {
    const src = read('services/DictationLive.qml');
    expect(src).toMatch(/exec shuush do "\$@"', "sh"\]\.concat\(args\)/);
    expect(src).toMatch(/if \(rec && rec\.take_id && String\(rec\.take_id\) === doTake\) return;/);
    expect(src).toMatch(/if \(doing \|\| Activities\.voxActive \|\| !cur\) \{ const q = D\.later\(e, false\); if \(q\) queuedEnding = q; return; \}/);
    expect(src).toContain('function confirm(n) { const a = D.answer(ending, n); if (a.length) doCall(a); }');
    expect(src).toContain('function dismiss() { const a = D.leave(ending); if (a.length) doCall(a); }');
    expect(src).not.toMatch(/\["confirm"|\["dismiss"/);
  });
  test('a click answers the card it shows, by the card\'s id and the option\'s id; with no id, nothing', () => {
    const e = D.doEnding({ result: 'ask', at_ms: now, until_ms: now + 6000, verb: 'agent', say: 'Which agent?',
      options: [{ n: 1, say: 'Claude · kuwai' }, { n: 2, say: 'Claude · rice' }], ask_id: 'k0a1b2c3d4e5f6a7b', choices: ['c1', 'c2'] }, now);
    expect([e.askId, e.choices]).toEqual(['k0a1b2c3d4e5f6a7b', ['c1', 'c2']]);
    expect(D.answer(e, 2)).toEqual(['answer', 'k0a1b2c3d4e5f6a7b', 'c2']);
    expect(D.answer(e, 1)).toEqual(['answer', 'k0a1b2c3d4e5f6a7b', 'c1']);
    expect(D.answer(e, 3)).toEqual([]);
    expect(D.leave(e)).toEqual(['leave', 'k0a1b2c3d4e5f6a7b']);
    const old = D.doEnding({ result: 'ask', at_ms: now, until_ms: now + 6000, say: 'Close Zen?' }, now);
    expect([D.answer(old, 1), D.leave(old)]).toEqual([[], []]);
    const odd = D.doEnding({ result: 'ask', at_ms: now, ask_id: '--all; rm', choices: ['$(x)', 'ok1'] }, now);
    expect([odd.askId, odd.choices, D.answer(odd, 1)]).toEqual(['', ['ok1'], []]);
    expect(D.answer(D.doEnding({ result: 'did', at_ms: now, ask_id: 'k1', choices: ['c1'] }, now), 1)).toEqual([]);
    expect(D.answer(null, 1)).toEqual([]);
  });
  test('hidden: agent names, asks and options are taken out once, before anything is worded', () => {
    const ask = D.doEnding({ result: 'ask', at_ms: now, until_ms: now + 6000, verb: 'stop', say: 'Stop Claude · kuwai?', voice: true,
      what: 'Claude · kuwai · Run: rm -rf ~/work', options: [{ n: 1, say: 'Claude · kuwai' }, { n: 2, say: 'Codex · shuush' }] }, now);
    const r = D.redact(ask);
    const shown = JSON.stringify([D.said('do-ask', 'Kitty', '', r), D.words({ phase: 'do-ask', options: r.options, what: r.what }), r]);
    for (const secret of ['kuwai', 'Claude', 'Codex', 'shuush', 'rm -rf']) expect(shown).not.toContain(secret);
    expect(D.said('do-ask', 'Kitty', '', r)).toBe('Which one? · say a number');
    expect(D.words({ phase: 'do-ask', options: r.options })).toEqual({ mode: 'final', text: '1 · 2' });
    expect([r.askId, r.choices, r.voice]).toEqual([ask.askId, ask.choices, true]);
    const s = D.redact(D.doEnding({ result: 'status', at_ms: now, verb: 'status', say: '1 needs you · 2 working', hint: ['1 Claude · kuwai · Approval'] }, now));
    expect([D.said('do-status', '', '', s), D.words({ phase: 'do-status', hint: s.hint })]).toEqual(['1 needs you · 2 working', { mode: '', text: '' }]);
    const did = D.redact(D.doEnding({ result: 'did', at_ms: now, verb: 'allow', say: 'Allowed · Run: npm test' }, now));
    expect(D.said('did', '', '', did)).toBe('Done');
    const go = D.redact(D.doEnding({ result: 'did', at_ms: now, verb: 'agent', say: 'Go to Claude · kuwai' }, now));
    expect(D.said('did', '', '', go)).toBe('Done');
    const sent = D.redact(D.doEnding({ result: 'did', at_ms: now, verb: 'send', say: 'Sent · T3 Code' }, now));
    expect(D.said('did', '', '', sent)).toBe('Sent · T3 Code');
    expect(D.redact(D.doLive({ result: 'listening', at_ms: now, ask: 'Claude · kuwai · Run: npm test' }, now)).ask).toBe('');
    expect(D.redact(null)).toBeNull();
  });
  test('a card is read for as long as it lives, and stays in front of a password prompt', () => {
    const rec = { result: 'ask', verb: 'close', say: 'Close Zen?', at_ms: now - 5000, until_ms: now + 1000 };
    expect(D.doEnding(rec, now).kind).toBe('do-ask');
    expect(D.doEnding({ ...rec, at_ms: now - 7000, until_ms: now - 1000 }, now)).toBeNull();
    expect(D.doEnding({ result: 'did', verb: 'send', at_ms: now - 5000 }, now)).toBeNull();
    expect(D.doEnding({ ...rec, at_ms: now - 13000, until_ms: now + 600000 }, now)).toBeNull();
    const rest = read('modules/island/IslandRest.qml');
    expect(rest).toContain('readonly property string activity: DictationLive.hosts && DictationLive.phase === "do-ask" ? "vox"\n        : Island.authPending ? "auth"\n        : DictationLive.inIsland');
  });
  test('the panel closes only once the ending has shown, never in the gap before it', () => {
    const live = read('services/DictationLive.qml');
    expect(live).not.toMatch(/onPhaseChanged:[^\n]*Island\.close/);
    expect(live).toContain('function closeIfDone() { if (phase === "" && Island.panel === "dictation") { if (Island.history.length) Island.back(); else Island.close(); } }');
    expect(live).toMatch(/id: endHold\n[^}]*?root\.show\(q\);\n\s*root\.closeIfDone\(\);/);
    expect(live).toMatch(/root\.died\(\);\n\s*root\.closeIfDone\(\);/);
    expect(live).toContain('Timer { id: doLiveEnd; onTriggered: { root.doing = null; root.closeIfDone(); } }');
  });
  test('hidden: the panel, the notch and its accessible name read only what was redacted', () => {
    const live = read('services/DictationLive.qml');
    expect(live).toContain('readonly property var seen: hidden ? D.redact(ending) : ending');
    expect(live).toContain('readonly property var seenDoing: hidden ? D.redact(doing) : doing');
    expect(live).toMatch(/readonly property var told: commanding \? \(\{ heard: hidden \|\| waking \? "" : Activities\.voxText \}\) : seen\n/);
    expect(live).not.toMatch(/(?:hint|options|heard|what): ending|ask: doing/);
    const panel = read('modules/island/DictationPanel.qml');
    expect(panel).not.toMatch(/DictationLive\.(?:ending|doing)\.(?:say|options|hint|heard|what|ask)/);
  });
});

test("the island still passes an agent ask and its preview through the merge with the teach card", () => {
  const qml = readFileSync(new URL("../../shell/services/DictationLive.qml", import.meta.url), "utf8");
  const shown = qml.split("\n").find(l => l.includes("readonly property var shown:"));
  for (const k of ["ask:", "what:", "verb:", "heard:", "options:"]) expect(shown).toContain(k);
  const now = 1000000;
  const l = D.doLive({ result: 'listening', at_ms: now, take_id: '1', ask: 'Claude · Run: npm test' }, now);
  expect(D.words({ phase: 'do-listening', ask: l ? l.ask : 'Claude · Run: npm test' })).toEqual({ mode: 'final', text: 'Claude · Run: npm test' });
  const e = D.doEnding({ result: 'ask', at_ms: now, until_ms: now + 6000, verb: 'allow_always', say: 'Allow always?', voice: true, what: 'Claude · kuwai · Run: pnpm test' }, now);
  expect(D.words({ phase: 'do-ask', what: e.what, verb: e.verb })).toEqual({ mode: 'final', text: 'Claude · kuwai · Run: pnpm test' });
  expect(D.words({ phase: 'do-ask', verb: 'teach', heard: 'sand' })).toEqual({ mode: 'final', text: 'Heard “sand”' });
});

describe('where the cleanup came from', () => {
  const at = 1796308576837;
  const line = (via, take = '1796308576837568000', note = '-') => `${at} ${via} ${take} ${note}\n`;
  const take = '1796308576837568000';
  test('the source and how long it took', () => {
    expect(D.cleanupSource(D.cleanupResult(line('local')), take, 140)).toBe('Local · 140 ms');
    expect(D.cleanupSource(D.cleanupResult(line('groq')), take, 320)).toBe('Groq · 320 ms');
    expect(D.cleanupSource(D.cleanupResult(line('groq2-partial')), take, 410)).toBe('Groq · 410 ms');
    expect(D.cleanupSource(D.cleanupResult(line('local', take, 'backup')), take, 150)).toBe('Local · backup · 150 ms');
    expect(D.cleanupSource(D.cleanupResult(line('rules')), take, 3)).toBe('Rules · 3 ms');
    expect(D.cleanupSource(D.cleanupResult(line('groq')), take, -1)).toBe('Groq');
  });
  test('raw words say why', () => {
    expect(D.cleanupSource(D.cleanupResult(line('passthrough', take, 'off')), take, 6000)).toBe('Raw · timed out');
    expect(D.cleanupSource(D.cleanupResult(line('passthrough', take, 'off')), take, 80)).toBe('Raw · unavailable');
    expect(D.cleanupSource(D.cleanupResult(line('rules', take, 'off')), take, D.TIMED_OUT_MS)).toBe('Rules · timed out');
    expect(D.cleanupSource(D.cleanupResult(line('passthrough')), take, 2)).toBe('Raw');
  });
  test('only for this take, never for a private one, never from garbage', () => {
    expect(D.cleanupSource(D.cleanupResult(line('groq', '17')), take, 320)).toBe('');
    expect(D.cleanupSource(D.cleanupResult(line('private')), take, 5)).toBe('');
    expect(D.cleanupSource(D.cleanupResult(line('cloudflare')), take, 5)).toBe('');
    expect(D.cleanupResult(`${at} groq  -\n`)).toEqual({ at, via: 'groq', take: '', note: '' });
    for (const bad of ['', 'groq', `${at} <b>x</b> 1 -`, `${at} groq 1 - extra`, `nope groq 1 -`, null])
      expect(D.cleanupResult(bad)).toBeNull();
  });
  test('the time is the take\'s cleanup, from its timings only', () => {
    expect(D.cleanupMs(JSON.stringify({ durations_ms: { cleanup_ms: 318.6, asr_ms: 90 } }))).toBe(319);
    expect(D.cleanupMs('{"durations_ms": {}}')).toBe(-1);
    expect(D.cleanupMs('not json')).toBe(-1);
    expect(D.cleanupMs(JSON.stringify({ durations_ms: { cleanup_ms: -4 } }))).toBe(-1);
  });
  test('the panel shows it as one quiet line, and the service never reads the words for it', () => {
    const read = p => readFileSync(new URL('../../shell/' + p, import.meta.url), 'utf8');
    const live = read('services/DictationLive.qml');
    expect(live).toContain('path: root.dir + "/pp_result"');
    expect(live).toContain('path: root.endedTake ? root.dir + "/takes/" + root.endedTake + "/timing.json" : ""');
    expect(live).toMatch(/readonly property string source: hidden \|\|/);
    const panel = read('modules/island/DictationPanel.qml');
    expect(panel).toContain('text: DictationLive.source');
    expect(panel).toMatch(/text: DictationLive\.source\n\s*size: Theme\.tFootnote/);
  });
});

describe('the listening dot follows your voice', () => {
  test('it grows a little and brightens with the voice, never past its size by a third', () => {
    expect(D.voiceDot(0, false)).toEqual({ scale: 1, floor: 0.45 });
    expect(D.voiceDot(1, false)).toEqual({ scale: 1 + D.VOICE_SCALE, floor: 1 });
    expect(D.voiceDot(5, false).scale).toBe(1 + D.VOICE_SCALE);
    expect(D.voiceDot(NaN, false)).toEqual({ scale: 1, floor: 0.45 });
    expect(D.VOICE_SCALE).toBeLessThanOrEqual(1 / 3);
  });
  test('Reduce Motion keeps its size; only its brightness follows', () => {
    expect(D.voiceDot(0.8, true).scale).toBe(1);
    expect(D.voiceDot(0.8, true).floor).toBeCloseTo(0.89);
  });
  test('it reads the level DictationLive already meters, and only while listening', () => {
    const mark = readFileSync(new URL('../../shell/modules/island/DictationMark.qml', import.meta.url), 'utf8');
    expect(mark).toContain('readonly property var voice: mark.lead && mark.phase === "listening" ? D.voiceDot(DictationLive.level.glow, mark.still) : null');
    expect(mark).toContain('scale: voice ? voice.scale : 1');
    expect(mark).not.toMatch(/Behavior on scale/);
    expect(mark).not.toMatch(/PwNodePeakMonitor|FrameAnimation/);
  });
});
