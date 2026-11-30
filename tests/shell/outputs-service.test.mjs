import { expect, test } from "bun:test";
import * as O from "../../shell/services/outputs.mjs";
import { functions } from "../helpers/qml.mjs";

const JA11 = "alsa_output.usb-FIIO_JadeAudio_JA11-00.analog-stereo";
const SPK = "alsa_output.pci-0000_00_1f.3.analog-stereo";
const HDMI = "alsa_output.pci-0000_01_00.1.hdmi-stereo";
const BUDS = "bluez_output.41_42_FC_8B_C5_71.1";

const NAMES = ["choose", "play", "defaultMoved", "quiet", "speaking", "changed", "arrived", "ask", "left", "sayFellBack",
               "setVolume", "noteVolume", "syncEq", "dev", "node", "eqFor", "knows"];

function world(opts) {
  const o = opts || {};
  let t = 1_000_000;
  const clock = { now: () => t };
  const FakeDate = { now: () => t };
  const nodes = {};
  const sim = {
    cards: [], helpers: [], defaults: [],
    wpRemembers: o.wpRemembers || [],
    advance(ms) { t += ms; },
    plug(name, kind, title, volume) {
      nodes[name] = { name, kind, title, audio: { volume, muted: false } };
      s.firstSeen = Object.assign({}, s.firstSeen, { [name]: s.armed ? t : 0 });
      sync();
      if (sim.wpRemembers.indexOf(name) >= 0) wpSet(name);
    },
    unplug(name) {
      delete nodes[name];
      if (s.liveDefault === name) wpSet(Object.keys(nodes).sort((a, b) => wpRank(a) - wpRank(b))[0] || "");
      sync();
    },
    volume(name) { return nodes[name].audio.volume; }
  };
  const wpRank = n => n === HDMI ? 0 : n === SPK ? 1 : 2;
  function sync() {
    s.present = Object.values(nodes).map(n => ({ name: n.name, kind: n.kind, title: n.title, detail: "", codec: n.kind === "bluetooth" ? "aac" : "",
                                                 glyph: "", image: "", volume: n.audio.volume, muted: false, battery: -1 }));
    s.changed();
  }
  function wpSet(name) {
    s.liveDefault = name;
    sim.defaults.push(name);
    s.defaultMoved();
  }
  const s = {
    O, Date: FakeDate, Math, JSON, Object, String, Number,
    pinned: false, armed: false, storeLoaded: true, store: o.store || O.empty(), present: [], known: [],
    report: { presets: ["cadenza"], flat: O.FLAT, readable: true, sinks: {} },
    firstSeen: {}, inUse: "", wasInUse: "", inUseAt: 0, intent: "", intentAt: 0, quietUntil: 0, spokeAt: 0, asking: "",
    liveDefault: "", safeLevel: 0.3, inUseVolume: -1,
    get sinkNodes() { return Object.values(nodes); },
    Pipewire: { set preferredDefaultAudioSink(n) { wpSet(n.name); } },
    AudioRoute: { target: null },
    Saver: { away: false },
    Moments: { showCard(c) { sim.cards.push(c); }, dropCard() {} },
    askLater: { restart() { s.ask(); } },
    fellBack: { gone: "", to: "", restart() { s.sayFellBack(this.gone, this.to); } },
    helper(args, then) { sim.helpers.push(args); if (then) then(); },
    refresh(then) { if (then) then(); },
    save() {}
  };
  functions("shell/services/Outputs.qml", NAMES, s);
  sim.s = s;
  sim.boot = names => {
    for (const [n, k, title, v] of names) nodes[n] = { name: n, kind: k, title, audio: { volume: v, muted: false } };
    for (const n of Object.keys(nodes)) s.firstSeen[n] = 0;
    s.present = Object.values(nodes).map(n => ({ name: n.name, kind: n.kind, title: n.title, volume: n.audio.volume, glyph: "", image: "", detail: "", codec: "", battery: -1 }));
    for (const d of s.present) s.store = O.adopt(s.store, d, t, d.name === JA11 ? "cadenza" : undefined);
    s.known = s.present.map(p => p.name);
    s.liveDefault = JA11; s.inUse = JA11; s.playing = JA11;
    s.armed = true;
    t += 10_000;
  };
  return sim;
}

const BOOT = [[JA11, "usb", "FiiO JA11", 0.36], [SPK, "builtin", "Built-in Speakers", 0.4]];

test("earbuds WirePlumber remembers connect: the sound is put back on the JA11 and the notch asks", () => {
  const w = world({ wpRemembers: [BUDS] });
  w.boot(BOOT);
  w.plug(BUDS, "bluetooth", "Sony WF-C510", 1);
  expect(w.defaults).toEqual([BUDS, JA11]);
  expect(w.s.liveDefault).toBe(JA11);
  expect(w.s.inUse).toBe(JA11);
  expect(w.volume(BUDS)).toBe(0.3);
  const ask = w.cards.find(c => c.kind === "output");
  expect(ask.title).toBe("Play through Sony WF-C510?");
  expect(ask.sub).toBe("Sound stays on JA11");
  expect(w.s.quiet()).toBe(true);
});

test("Play on the card switches to the earbuds, with their EQ written first", () => {
  const w = world();
  w.boot(BOOT);
  w.plug(BUDS, "bluetooth", "Sony WF-C510", 0.5);
  expect(w.s.liveDefault).toBe(JA11);
  w.advance(3000);
  w.cards.find(c => c.kind === "output").act.primary[1]();
  expect(w.s.liveDefault).toBe(BUDS);
  expect(w.s.inUse).toBe(BUDS);
  expect(w.helpers).toContainEqual(["eq", BUDS, ""]);
  const eqAt = w.helpers.findIndex(h => h[0] === "eq" && h[1] === BUDS);
  expect(eqAt).toBeGreaterThanOrEqual(0);
});

test("Not now leaves everything where it was", () => {
  const w = world();
  w.boot(BOOT);
  w.plug(BUDS, "bluetooth", "Sony WF-C510", 0.5);
  w.cards.find(c => c.kind === "output").act.secondary[1]();
  expect(w.s.liveDefault).toBe(JA11);
  expect(w.defaults).toEqual([]);
});

test("a device set to always plays at once, and one set to never says nothing", () => {
  let store = O.setField(O.adopt(O.empty(), { name: BUDS, kind: "bluetooth", title: "Sony WF-C510" }, 0), { name: BUDS }, "onConnect", "switch");
  let w = world({ store });
  w.boot(BOOT);
  w.plug(BUDS, "bluetooth", "Sony WF-C510", 0.4);
  expect(w.s.liveDefault).toBe(BUDS);
  expect(w.cards.filter(c => c.kind === "output")).toEqual([]);
  store = O.setField(store, { name: BUDS }, "onConnect", "never");
  w = world({ store, wpRemembers: [BUDS] });
  w.boot(BOOT);
  w.plug(BUDS, "bluetooth", "Sony WF-C510", 0.4);
  expect(w.s.liveDefault).toBe(JA11);
  expect(w.cards).toEqual([]);
});

test("the earbuds in use disconnect: the best output left plays and the notch says so once, with the others to pick", () => {
  const w = world();
  w.boot(BOOT);
  w.plug(BUDS, "bluetooth", "Sony WF-C510", 0.4);
  w.advance(3000);
  w.cards.find(c => c.kind === "output").act.primary[1]();
  w.advance(60_000);
  w.unplug(BUDS);
  expect(w.s.liveDefault).toBe(JA11);
  const fb = w.cards.filter(c => c.kind === "fallback");
  expect(fb.length).toBe(1);
  expect(fb[0].title).toBe("Playing on JA11");
  expect(fb[0].sub).toBe("WF-C510 disconnected");
  expect(fb[0].choices.map(c => c.name)).toEqual([SPK]);
  expect(w.s.store.devices[BUDS].seen).toBe(1_000_000 + 10_000 + 3000 + 60_000);
});

test("the JA11 unplugged with HDMI present: the speakers play, not the display WirePlumber picked", () => {
  const w = world();
  w.boot(BOOT.concat([[HDMI, "hdmi", "XV272U X1", 0.55]]));
  w.unplug(JA11);
  expect(w.s.liveDefault).toBe(SPK);
  expect(w.defaults).toEqual([HDMI, SPK]);
  expect(w.cards.find(c => c.kind === "fallback").title).toBe("Playing on Built-in Speakers");
});

test("HDMI plugged in for a display never takes the sound or asks", () => {
  const w = world({ wpRemembers: [HDMI] });
  w.boot(BOOT);
  w.plug(HDMI, "hdmi", "XV272U X1", 0.55);
  expect(w.s.liveDefault).toBe(JA11);
  expect(w.cards).toEqual([]);
});

test("an output that isn't playing going away changes nothing", () => {
  const w = world();
  w.boot(BOOT);
  w.unplug(SPK);
  expect(w.s.liveDefault).toBe(JA11);
  expect(w.cards).toEqual([]);
});

test("a device seen before comes back at its own volume, not the safe level", () => {
  const w = world();
  w.boot(BOOT);
  w.plug(BUDS, "bluetooth", "Sony WF-C510", 1);
  expect(w.volume(BUDS)).toBe(0.3);
  w.s.store = O.noteVolume(w.s.store, BUDS, 0.45);
  w.unplug(BUDS);
  w.plug(BUDS, "bluetooth", "Sony WF-C510", 1);
  expect(w.volume(BUDS)).toBe(0.45);
});

test("choosing an output that has been there a while is the owner's choice and stays", () => {
  const w = world();
  w.boot(BOOT);
  w.s.liveDefault = SPK;
  w.s.defaultMoved();
  expect(w.s.inUse).toBe(SPK);
  expect(w.s.liveDefault).toBe(SPK);
});

test("locked, nothing asks; the sound still stays put", () => {
  const w = world({ wpRemembers: [BUDS] });
  w.boot(BOOT);
  w.s.Saver.away = true;
  w.plug(BUDS, "bluetooth", "Sony WF-C510", 0.4);
  expect(w.s.liveDefault).toBe(JA11);
  expect(w.cards).toEqual([]);
});
