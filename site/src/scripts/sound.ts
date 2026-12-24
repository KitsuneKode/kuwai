type Note = [from: number, to: number, seconds: number, gain: number, wave?: OscillatorType, after?: number];
const notes: Record<string, Note[]> = {
  yes: [[392, 392, 0.12, 0.09], [587, 587, 0.32, 0.09, "sine", 0.09]],
  no: [[220, 180, 0.2, 0.08]],
  snap: [[180, 70, 0.09, 0.22, "triangle"]],
  lift: [[300, 420, 0.09, 0.05]],
  sent: [[420, 900, 0.22, 0.06], [1175, 1175, 0.3, 0.05, "sine", 0.2]],
  back: [[420, 260, 0.2, 0.06]],
  skip: [[760, 330, 0.09, 0.12, "triangle"], [1500, 900, 0.05, 0.03]],
  sink: [[260, 60, 0.5, 0.12]],
  open: [[330, 330, 0.5, 0.05], [494, 494, 0.6, 0.05, "sine", 0.08], [659, 659, 0.9, 0.05, "sine", 0.16]],
};
let audio: AudioContext | null = null;
let rising: { osc: OscillatorNode; gain: GainNode } | null = null;

export function soundOn(on: boolean) {
  if (on) {
    audio ??= new AudioContext();
    void audio.resume();
    play("yes");
  } else {
    void audio?.close();
    audio = null;
  }
}

function tone([from, to, seconds, loud, wave = "sine", after = 0]: Note, ctx: AudioContext) {
  const at = ctx.currentTime + after;
  const osc = ctx.createOscillator();
  const gain = ctx.createGain();
  osc.type = wave;
  osc.frequency.setValueAtTime(from, at);
  osc.frequency.exponentialRampToValueAtTime(to, at + seconds);
  gain.gain.setValueAtTime(0, at);
  gain.gain.linearRampToValueAtTime(loud, at + 0.008);
  gain.gain.exponentialRampToValueAtTime(0.0001, at + seconds);
  osc.connect(gain).connect(ctx.destination);
  osc.start(at);
  osc.stop(at + seconds + 0.02);
}

export function play(name: string) {
  const ctx = audio;
  if (ctx) for (const note of notes[name]) tone(note, ctx);
}

export function hold(on: boolean) {
  if (rising && audio) {
    rising.gain.gain.setTargetAtTime(0, audio.currentTime, 0.02);
    rising.osc.stop(audio.currentTime + 0.12);
    rising = null;
  }
  if (!on || !audio) return;
  const osc = audio.createOscillator();
  const gain = audio.createGain();
  osc.frequency.setValueAtTime(196, audio.currentTime);
  osc.frequency.linearRampToValueAtTime(392, audio.currentTime + 0.8);
  gain.gain.setValueAtTime(0, audio.currentTime);
  gain.gain.linearRampToValueAtTime(0.05, audio.currentTime + 0.1);
  osc.connect(gain).connect(audio.destination);
  osc.start();
  rising = { osc, gain };
}
