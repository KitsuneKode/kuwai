import { expect, test } from "bun:test";
import * as O from "../../shell/services/outputs.mjs";
import { functions } from "../helpers/qml.mjs";

const JA11 = "alsa_output.usb-FIIO_JadeAudio_JA11-00.analog-stereo";
const D07 = "alsa_output.usb-TTGK_Technology_Co._Ltd_Audiocular_D07-00.analog-stereo";
const SPK = "alsa_output.pci-0000_00_1f.3.analog-stereo";
const HDMI = "alsa_output.pci-0000_01_00.1.hdmi-stereo";
const BUDS = "bluez_output.E4_98_E0_03_C9_C4.1";
const BUDS_ADDR = "E4:98:E0:03:C9:C4";

const NAMES = ["take", "checkTransport", "choose", "play", "send", "inCall", "anchor", "defaultMoved", "quiet", "speaking", "changed", "arrived", "ask", "expect",
               "left", "sayFellBack", "playerKey", "notePlayer", "playerStates", "armResume", "resume", "setVolume", "noteVolume", "setEq", "dev", "node", "eqFor", "knows", "start",
               "setDeviceType", "setWarned", "wasWarned", "setAppRoute", "clearAppRoute", "appRouteFor", "restoreStereo", "enableProfile", "setBtAutoswitch", "setRateMode", "deviceType", "deviceIcon", "limitFor"];

function world(opts) {
  const o = opts || {};
  let t = 1_000_000;
  const nodes = {};
  const wp = { configured: o.configured || "", history: (o.history || []).slice() };
  const sim = {
    cards: [], notes: [], played: [], helpers: [], moves: [], configures: [], files: Object.assign({}, o.files || {}), running: o.running !== false,
    advance(ms) { t += ms; },
    plug(name, kind, title, volume) {
      nodes[name] = { name, kind, title, address: name === BUDS ? BUDS_ADDR : kind === "bluetooth" ? name : "", audio: { volume, muted: false } };
      rescan();
      flush();
    },
    unplug(name) {
      delete nodes[name];
      rescan();
      flush();
    },
    volume(name) { return nodes[name].audio.volume; },
    run(fn) { fn(); flush(); },
    get wp() { return wp; }
  };
  const wpRank = n => n === HDMI ? 0 : n === SPK ? 1 : 2;
  let pending = false;
  function rescan() {
    const here = Object.keys(nodes);
    let pick = wp.configured && nodes[wp.configured] ? wp.configured : wp.history.find(h => nodes[h]);
    if (!pick) pick = here.sort((a, b) => wpRank(a) - wpRank(b))[0] || "";
    if (pick !== s.liveDefault) { s.liveDefault = pick; sim.moves.push(pick); }
    pending = true;
  }
  function configure(name) {
    if (wp.configured === name) return;
    wp.history = [wp.configured].concat(wp.history.filter(h => h !== name && h !== wp.configured)).filter(h => h);
    wp.configured = name;
    sim.configures.push(name);
    rescan();
  }
  function flush() {
    for (let i = 0; pending && i < 20; i++) { pending = false; s.take(); }
    if (pending) throw new Error("the service never settles");
  }
  function report() {
    const sinks = {};
    for (const n of Object.keys(nodes)) sinks[n] = { route: "Analog Output", routes: ["Analog Output"], eq: n in sim.files ? sim.files[n] : null, legacy: null };
    return { presets: ["cadenza"], flat: O.FLAT, readable: true, running: sim.running, sinks };
  }
  const s = {
    O, Date: { now: () => t }, Math, JSON, Object, String, Number, Array,
    pinned: false, armed: false, started: false, storeLoaded: true, store: o.store || O.empty(), present: [], known: [],
    report: { presets: [], sinks: {}, readable: false, running: false },
    firstSeen: {}, lostUsb: null, hand: null, inUse: "", wasInUse: "", inUseAt: 0, intent: "", intentAt: 0, quietUntil: 0, spokeAt: 0,
    asking: "", askBattery: -1, expecting: null, playing: "",
    liveDefault: "", safeLevel: 0.3,
    get configured() { return wp.configured && nodes[wp.configured] ? wp.configured : ""; },
    get live() {
      return Object.values(nodes).map(n => ({ name: n.name, kind: n.kind, title: n.title, detail: "", profile: n.profile, codec: n.kind === "bluetooth" ? "aac" : "",
                                              glyph: "", image: "", volume: n.audio.volume, muted: false, battery: -1, address: n.address }));
    },
    get inUseVolume() { const d = s.present.find(p => p.name === s.inUse); return d && typeof d.volume === "number" ? d.volume : -1; },
    get sinkNodes() { return Object.values(nodes); },
    get route() { return { name: s.inUse, eqOn: true, eqLine: "Cadenza EQ" }; },
    Pipewire: { ready: true, set preferredDefaultAudioSink(n) { configure(n.name); } },
    AudioRoute: { target: null },
    Saver: { away: false },
    Apps: { run() {} },
    Moments: { dropCardByKey(key) { sim.dropped = key; }, showCard(c) { sim.cards.push(c); }, dropCard() {}, show(m) { sim.notes.push(m); } },
    Theme: { textSecondary: "grey", textPrimary: "white" },
    console: { info() {} },
    MprisPlaybackState: { Stopped: 0, Playing: 1, Paused: 2 },
    Mpris: { players: { values: [] } },
    stoppedAt: {}, resumeWatch: null, interruption: null, lastPresent: [], goneList: [],
    resumeCheck: { restart() { s.resume(); } },
    askLater: { stop() {}, restart() { s.ask(); } },
    expectFor: { restart() {}, stop() {} },
    fellBack: { to: "", stop() { this.to = ""; }, restart() { s.sayFellBack(this.to); } },
    settle: { restart() { pending = true; } },
    helper(args, then) {
      sim.helpers.push(args);
      if (args[0] === "eq") sim.files[args[1]] = args[2] || O.FLAT;
      if (then) then();
    },
    refresh(then) { sim.helpers.push(["status"]); s.report = report(); if (then) then(); },
    syncLive() {},
    save() {}
  };
  functions("shell/services/Outputs.qml", NAMES, s);
  sim.s = s;
  sim.boot = list => {
    for (const [n, k, title, v] of list) nodes[n] = { name: n, kind: k, title, address: "", audio: { volume: v, muted: false } };
    rescan();
    sim.moves = [];
    s.start();
    flush();
    sim.helpers = [];
    sim.configures = [];
    t += 10_000;
  };
  sim.player = (name, state) => {
    const p = { dbusName: name, playbackState: state === "playing" ? 1 : 2, canPlay: true, play() { sim.played.push(name); p.playbackState = 1; s.notePlayer(p, true); } };
    s.Mpris.players.values.push(p);
    return p;
  };
  sim.pause = p => { p.playbackState = 2; s.notePlayer(p, false); };
  sim.eqWrites = () => sim.helpers.filter(h => h[0] === "eq" || h[0] === "migrate");
  return sim;
}

const BOOT = [[JA11, "usb", "FiiO JA11", 0.36], [SPK, "builtin", "Built-in Speakers", 0.4]];
const FILES = { [JA11]: "cadenza", [SPK]: O.FLAT, [BUDS]: O.FLAT, [D07]: "cadenza", [HDMI]: O.FLAT };

function sony() {
  const w = world({ configured: JA11, files: FILES });
  w.boot(BOOT);
  w.plug(BUDS, "bluetooth", "Sony WF-C510", 0.4);
  w.run(() => w.s.play(BUDS));
  const p = Object.assign(w.player("cider", "playing"), {
    canPause: true, uniqueId: 7, trackTitle: "Song", trackArtist: "Artist", positionSupported: true, position: 42,
    pause() { w.pause(p); }
  });
  const profile = value => { w.s.node(BUDS).profile = value; w.s.take(); };
  return { w, p, voice: () => profile("headset-head-unit"), music: () => profile("a2dp-sink") };
}

test("Sony voice profile pauses once and restores only its own acknowledged pause", () => {
  const { w, p, voice, music } = sony();
  voice();
  expect(p.playbackState).toBe(2);
  voice();
  music();
  music();
  expect(w.played).toEqual(["cider"]);
  expect(w.s.inUse).toBe(BUDS);
});

test("unknown, paused, ambiguous and uncontrollable players are left alone", () => {
  for (const patch of [{ identity: "Firefox" }, { playbackState: 2 }, { canPause: false }, { trackTitle: "" }, { identity: "VLC" }]) {
    const { w, p, voice, music } = sony();
    Object.assign(p, patch, { pause() { throw Error("unexpected pause"); } });
    voice();
    music();
    expect(w.played).toEqual([]);
  }
  const { w, p, voice } = sony();
  w.player("browser", "playing");
  voice();
  expect(p.playbackState).toBe(1);
});

test("seek, replay, track change, output change or disconnect cancel restoration", () => {
  for (const change of [
    ({ p }) => p.position++,
    ({ p }) => p.uniqueId++,
    ({ w, p }) => { p.playbackState = 1; w.s.notePlayer(p, true); w.pause(p); },
    ({ w }) => w.run(() => w.s.play(JA11)),
    ({ w }) => { w.s.node(BUDS).address = "AA:BB:CC:DD:EE:FF"; },
    ({ w }) => w.unplug(BUDS)
  ]) {
    const ctx = sony();
    ctx.voice();
    change(ctx);
    if (ctx.w.s.node(BUDS)) ctx.music();
    expect(ctx.w.played).toEqual([]);
  }
});

test("a late pause is not treated as acknowledgement, even across fallback", () => {
  for (const disconnect of [false, true]) {
    const { w, p, voice, music } = sony();
    p.pause = () => {};
    voice();
    if (disconnect) w.unplug(BUDS);
    w.advance(2000);
    w.pause(p);
    if (!disconnect) music();
    expect(w.played).toEqual([]);
  }
});

test("only an identified Sony Bluetooth transport with positive profile or codec evidence counts", () => {
  const d = { name: BUDS, kind: "bluetooth", address: BUDS_ADDR, title: "WF-C510", codec: "aac" };
  expect(O.sonyTransport(d)).toBe("music");
  expect(O.sonyTransport({ ...d, profile: "headset-head-unit-msbc" })).toBe("voice");
  expect(O.sonyTransport({ ...d, codec: "msbc" })).toBe("voice");
  for (const patch of [{ address: "" }, { title: "Other" }, { kind: "usb" }, { codec: "" }, { profile: "off" }])
    expect(O.sonyTransport({ ...d, ...patch })).toBe("");
});

test("BlueZ multipoint handoff works for any Bluetooth headset and shows pause/resume moments", () => {
  const w = world({ configured: JA11, files: FILES });
  w.boot(BOOT);
  const AIR = "bluez_output.11_22_33_44_55_66.1";
  w.plug(AIR, "bluetooth", "Nothing Ear", 0.4);
  w.run(() => w.s.play(AIR));
  const p = Object.assign(w.player("cider", "playing"), {
    canPause: true, uniqueId: 9, trackTitle: "Track", trackArtist: "Band", positionSupported: true, position: 10,
    pause() { w.pause(p); }
  });
  w.s.node(AIR).profile = "headset-head-unit-msbc";
  w.s.take();
  expect(p.playbackState).toBe(2);
  expect(w.notes.some(n => n.label === "Paused for " + O.short("Nothing Ear"))).toBe(true);
  w.s.node(AIR).profile = "a2dp-sink";
  w.s.take();
  expect(w.played).toEqual(["cider"]);
  expect(w.notes.some(n => n.label === "Resumed on " + O.short("Nothing Ear"))).toBe(true);
  expect(O.btTransport({ name: AIR, kind: "bluetooth", address: "11:22:33:44:55:66", codec: "aptx_hd" })).toBe("music");
  expect(O.btTransport({ name: AIR, kind: "bluetooth", address: "11:22:33:44:55:66", codec: "lc3" })).toBe("voice");
});

test("at start kuwai touches nothing: no EQ file, no volume, no default moved", () => {
  const w = world({ configured: JA11, files: FILES });
  w.boot(BOOT);
  expect(w.s.armed).toBe(true);
  expect(w.s.inUse).toBe(JA11);
  w.s.take();
  expect(w.eqWrites()).toEqual([]);
  expect(w.moves).toEqual([]);
  expect(w.volume(JA11)).toBe(0.36);
});

test("WirePlumber still pointing at earbuds that left is re-pointed at the output playing, without moving the sound", () => {
  const w = world({ configured: BUDS, history: [JA11], files: FILES });
  w.boot(BOOT);
  expect(w.wp.configured).toBe(JA11);
  expect(w.s.liveDefault).toBe(JA11);
  w.plug(BUDS, "bluetooth", "Sony WF-C510", 0.5);
  expect(w.moves).toEqual([]);
  expect(w.s.liveDefault).toBe(JA11);
  const ask = w.cards.filter(c => c.kind === "output");
  expect(ask.length).toBe(1);
  expect(ask[0].title).toBe("Play on WF-C510?");
});

test("Play moves the sound once and writes no EQ: EasyEffects' own autoload follows the device", () => {
  const w = world({ configured: JA11, files: FILES });
  w.boot(BOOT);
  w.plug(BUDS, "bluetooth", "Sony WF-C510", 0.5);
  w.advance(3000);
  w.run(() => w.cards.find(c => c.kind === "output").act.primary[1]());
  expect(w.moves).toEqual([BUDS]);
  expect(w.s.inUse).toBe(BUDS);
  expect(w.eqWrites()).toEqual([]);
});

test("Not now leaves everything where it was", () => {
  const w = world({ configured: JA11, files: FILES });
  w.boot(BOOT);
  w.plug(BUDS, "bluetooth", "Sony WF-C510", 0.5);
  w.run(() => w.cards.find(c => c.kind === "output").act.secondary[1]());
  expect(w.s.liveDefault).toBe(JA11);
  expect(w.moves).toEqual([]);
});

test("the earbuds in use go: WirePlumber's pick is kept, anchored, and they come back to a question, not a takeover", () => {
  const w = world({ configured: JA11, files: FILES });
  w.boot(BOOT);
  w.plug(BUDS, "bluetooth", "Sony WF-C510", 0.4);
  w.advance(3000);
  w.run(() => w.cards.find(c => c.kind === "output").act.primary[1]());
  w.advance(60_000);
  w.unplug(BUDS);
  expect(w.s.liveDefault).toBe(JA11);
  expect(w.moves).toEqual([BUDS, JA11]);
  expect(w.wp.configured).toBe(JA11);
  expect(w.cards.filter(c => c.kind !== "output")).toEqual([]);
  expect(w.notes.map(n => n.label)).toEqual(["Sound on JA11"]);
  w.advance(60_000);
  w.cards = [];
  w.plug(BUDS, "bluetooth", "Sony WF-C510", 0.4);
  expect(w.moves).toEqual([BUDS, JA11]);
  expect(w.cards.filter(c => c.kind === "output").length).toBe(1);
  expect(w.eqWrites()).toEqual([]);
});

test("the owner's order beats WirePlumber's memory: JA11 above D07 plays when the earbuds go", () => {
  let store = O.empty();
  for (const [n, k, title] of [[JA11, "usb", "FiiO JA11"], [D07, "usb", "Audiocular D07"]]) store = O.adopt(store, { name: n, kind: k, title }, 0);
  store = O.move(store, [], JA11, -1);
  expect(store.order.slice(0, 2)).toEqual([JA11, D07]);
  const w = world({ store, configured: BUDS, history: [D07, JA11], files: FILES });
  w.boot([[JA11, "usb", "FiiO JA11", 0.36], [D07, "usb", "Audiocular D07", 0.35], [SPK, "builtin", "Built-in Speakers", 0.4], [BUDS, "bluetooth", "Sony WF-C510", 0.4]]);
  expect(w.s.inUse).toBe(BUDS);
  w.advance(60_000);
  w.unplug(BUDS);
  expect(w.s.liveDefault).toBe(JA11);
  expect(w.s.inUse).toBe(JA11);
  expect(w.wp.configured).toBe(JA11);
  expect(w.notes.map(n => n.label)).toEqual(["Sound on JA11"]);
  expect(w.cards).toEqual([]);
});

test("a device set to always plays at once; one set to never says nothing and moves nothing", () => {
  let store = O.setField(O.adopt(O.empty(), { name: BUDS, kind: "bluetooth", title: "Sony WF-C510" }, 0), { name: BUDS }, "onConnect", "switch");
  let w = world({ store, configured: JA11, files: FILES });
  w.boot(BOOT);
  w.plug(BUDS, "bluetooth", "Sony WF-C510", 0.4);
  expect(w.s.liveDefault).toBe(BUDS);
  expect(w.moves).toEqual([BUDS]);
  expect(w.cards.filter(c => c.kind === "output")).toEqual([]);
  store = O.setField(store, { name: BUDS }, "onConnect", "never");
  w = world({ store, configured: JA11, files: FILES });
  w.boot(BOOT);
  w.plug(BUDS, "bluetooth", "Sony WF-C510", 0.4);
  expect(w.moves).toEqual([]);
  expect(w.cards).toEqual([]);
});

test("a device WirePlumber moves to by itself is put back once", () => {
  const w = world({ configured: JA11, files: FILES });
  w.boot(BOOT);
  w.s.liveDefault = BUDS;
  w.plug(BUDS, "bluetooth", "Sony WF-C510", 0.4);
  expect(w.s.liveDefault).toBe(JA11);
  expect(w.s.inUse).toBe(JA11);
});

test("the JA11 unplugged with HDMI present: the speakers play, not the display WirePlumber picked", () => {
  const w = world({ files: FILES });
  w.boot(BOOT.concat([[HDMI, "hdmi", "XV272U X1", 0.55]]));
  expect(w.s.inUse).toBe(HDMI);
  w.run(() => w.s.choose(JA11));
  w.advance(60_000);
  w.unplug(JA11);
  expect(w.s.liveDefault).toBe(SPK);
  expect(w.notes.map(n => n.label)).toEqual(["Sound on Built-in Speakers"]);
});

test("HDMI plugged in for a display never takes the sound or asks", () => {
  const w = world({ configured: JA11, files: FILES });
  w.boot(BOOT);
  w.plug(HDMI, "hdmi", "XV272U X1", 0.55);
  expect(w.moves).toEqual([]);
  expect(w.cards).toEqual([]);
});

test("an output that isn't playing going away changes nothing", () => {
  const w = world({ configured: JA11, files: FILES });
  w.boot(BOOT);
  w.unplug(SPK);
  expect(w.moves).toEqual([]);
  expect(w.cards).toEqual([]);
});

test("a never-seen device starts at the safe level and gets None once; after that its volume and EQ are its own", () => {
  const w = world({ configured: JA11, files: { [JA11]: "cadenza", [SPK]: O.FLAT } });
  w.boot(BOOT);
  w.plug(BUDS, "bluetooth", "Sony WF-C510", 1);
  expect(w.volume(BUDS)).toBe(0.3);
  expect(w.eqWrites()).toEqual([["eq", BUDS, ""]]);
  w.unplug(BUDS);
  w.helpers = [];
  w.plug(BUDS, "bluetooth", "Sony WF-C510", 0.8);
  expect(w.volume(BUDS)).toBe(0.8);
  expect(w.eqWrites()).toEqual([]);
});

test("a Bluetooth connect is one card: the ask carries the battery the link card had", () => {
  const w = world({ configured: JA11, files: FILES });
  w.boot(BOOT);
  expect(w.s.expect({ key: "sony wf-c510", title: "Sony WF-C510", battery: 0.8 }, BUDS_ADDR)).toBe(true);
  w.plug(BUDS, "bluetooth", "Sony WF-C510", 0.4);
  expect(w.cards.length).toBe(1);
  expect(w.cards[0].kind).toBe("output");
  expect(w.cards[0].battery).toBe(0.8);
  expect(w.s.expecting).toBe(null);
});

test("a link card for earbuds whose sound is already here says where the sound stays, at once", () => {
  const w = world({ configured: JA11, files: FILES });
  w.boot(BOOT);
  w.plug(BUDS, "bluetooth", "Sony WF-C510", 0.4);
  w.cards = [];
  w.advance(10_000);
  expect(w.s.expect({ key: "sony wf-c510", title: "Sony WF-C510", battery: 0.8 }, BUDS_ADDR)).toBe(true);
  expect(w.cards.length).toBe(1);
  expect(w.cards[0].detail).toBe("Sound stays on JA11");
  expect(w.s.expecting).toBe(null);
});

test("choosing an EQ writes only on a yes, and loads now only for the output playing", () => {
  const w = world({ configured: JA11, files: FILES });
  w.boot(BOOT);
  w.s.setEq({ name: JA11 }, "");
  expect(w.helpers[0]).toEqual(["eq", JA11, "", "--now"]);
  w.helpers = [];
  w.s.setEq({ name: SPK }, "cadenza");
  expect(w.helpers[0]).toEqual(["eq", SPK, "cadenza"]);
  w.helpers = [];
  w.s.setEq({ name: BUDS, kind: "bluetooth", title: "Sony WF-C510" }, "cadenza");
  expect(w.eqWrites()).toEqual([]);
  expect(w.s.store.devices[BUDS].eq).toBe("cadenza");
});

test("locked, nothing asks; the sound still stays put", () => {
  const w = world({ configured: JA11, files: FILES });
  w.boot(BOOT);
  w.s.Saver.away = true;
  w.plug(BUDS, "bluetooth", "Sony WF-C510", 0.4);
  expect(w.moves).toEqual([]);
  expect(w.cards).toEqual([]);
});

test("earbuds connecting and dropping 100 times while music plays on the JA11: the sound never moves, EasyEffects is never touched, and only a real reconnect asks", () => {
  const w = world({ configured: BUDS, history: [JA11], files: FILES });
  w.boot(BOOT);
  let asks = 0, since = Infinity;
  for (let i = 0; i < 100; i++) {
    if (since >= O.REAPPEAR_MS) asks++;
    w.plug(BUDS, "bluetooth", "Sony WF-C510", 0.4);
    w.advance(i % 3 === 0 ? 200 : 9000);
    w.unplug(BUDS);
    since = i % 5 === 0 ? 50 : i % 2 ? 4000 : 7000;
    w.advance(since);
  }
  expect(w.moves).toEqual([]);
  expect(w.s.liveDefault).toBe(JA11);
  expect(w.s.inUse).toBe(JA11);
  expect(w.eqWrites()).toEqual([]);
  expect(w.notes).toEqual([]);
  expect(asks).toBeGreaterThan(10);
  expect(asks).toBeLessThan(100);
  expect(w.cards.filter(c => c.kind === "output").length).toBe(asks);
});

test("the speakers re-appearing as the earbuds drop ask nothing, and nothing is asked on a disconnect", () => {
  const w = world({ configured: JA11, files: FILES });
  w.boot(BOOT);
  w.plug(BUDS, "bluetooth", "Sony WF-C510", 0.4);
  w.advance(3000);
  w.run(() => w.cards.find(c => c.kind === "output").act.primary[1]());
  w.unplug(SPK);
  w.advance(60_000);
  w.cards = [];
  w.unplug(BUDS);
  w.plug(SPK, "builtin", "Built-in Speakers", 0.4);
  w.plug(D07, "usb", "Audiocular D07", 0.35);
  expect(w.cards).toEqual([]);
  expect(w.s.liveDefault).toBe(JA11);
  expect(w.notes.map(n => n.label)).toEqual(["Sound on JA11"]);
});

test("a DAC re-applied by ACP or renamed comes back without a question; plugged in later, it asks", () => {
  const w = world({ configured: JA11, files: FILES });
  w.boot(BOOT.concat([[D07, "usb", "Audiocular D07", 0.35]]));
  w.unplug(D07);
  w.advance(800);
  w.plug(D07, "usb", "Audiocular D07", 0.35);
  expect(w.cards).toEqual([]);
  w.unplug(D07);
  w.advance(60_000);
  w.plug(D07, "usb", "Audiocular D07", 0.35);
  expect(w.cards.filter(c => c.kind === "output").map(c => c.title)).toEqual(["Play on Audiocular D07?"]);
});

test("music paused by the app as the earbuds drop plays on through the JA11; to the speakers, or paused long before, it stays paused", () => {
  let w = world({ configured: JA11, files: FILES });
  w.boot(BOOT);
  const cider = w.player("cider", "playing");
  const vlc = w.player("vlc", "paused");
  w.plug(BUDS, "bluetooth", "Sony WF-C510", 0.4);
  w.advance(3000);
  w.run(() => w.cards.find(c => c.kind === "output").act.primary[1]());
  w.advance(60_000);
  w.unplug(BUDS);
  w.advance(250);
  w.pause(cider);
  expect(w.played).toEqual(["cider"]);
  w.advance(500);
  w.pause(cider);
  expect(w.played).toEqual(["cider"]);

  w = world({ configured: SPK, files: FILES });
  w.boot([[SPK, "builtin", "Built-in Speakers", 0.4]]);
  const c2 = w.player("cider", "playing");
  w.plug(BUDS, "bluetooth", "Sony WF-C510", 0.4);
  w.advance(3000);
  w.run(() => w.cards.find(c => c.kind === "output").act.primary[1]());
  w.advance(60_000);
  w.unplug(BUDS);
  w.advance(250);
  w.pause(c2);
  expect(w.played).toEqual([]);

  w = world({ configured: JA11, files: FILES });
  w.boot(BOOT);
  const c3 = w.player("cider", "playing");
  w.plug(BUDS, "bluetooth", "Sony WF-C510", 0.4);
  w.advance(3000);
  w.run(() => w.cards.find(c => c.kind === "output").act.primary[1]());
  w.advance(60_000);
  w.unplug(BUDS);
  w.advance(O.RESUME_AFTER_MS + 500);
  w.pause(c3);
  expect(w.played).toEqual([]);
});

test("short USB reset returns to the exact active DAC, preserving EQ and not resuming media", () => {
  const w = world({ configured: JA11, files: FILES });
  w.boot(BOOT);
  w.unplug(JA11);
  expect(w.s.liveDefault).toBe(SPK);
  w.advance(2000);
  w.plug(JA11, "usb", "FiiO JA11", 0.36);
  expect(w.s.liveDefault).toBe(JA11);
  expect(w.wp.configured).toBe(JA11);
  expect(w.cards).toEqual([]);
  expect(w.played).toEqual([]);
  expect(w.eqWrites()).toEqual([]);
});

test("choosing the fallback during a USB reset cancels restoration", () => {
  const w = world({ configured: JA11, files: FILES });
  w.boot(BOOT);
  w.unplug(JA11);
  w.run(() => w.s.play(SPK));
  w.advance(2000);
  w.plug(JA11, "usb", "FiiO JA11", 0.36);
  expect(w.s.liveDefault).toBe(SPK);
  expect(w.wp.configured).toBe(SPK);
});

test("a later return counts as fresh, keeps current audio and offers a choice", () => {
  const w = world({ configured: JA11, files: FILES });
  w.boot(BOOT);
  w.unplug(JA11);
  w.advance(60_000);
  w.wp.configured = JA11;
  w.plug(JA11, "usb", "FiiO JA11", 0.36);
  expect(w.s.liveDefault).toBe(SPK);
  expect(w.cards.filter(c => c.kind === "output")).toHaveLength(1);
});

test("disconnecting an offered output retires its prompt and its action is inert", () => {
  const w = world({ configured: JA11, files: FILES });
  w.boot(BOOT);
  w.plug(D07, "usb", "Audiocular D07", 0.32);
  const card = w.cards.find(c => c.kind === "output");
  w.unplug(D07);
  expect(w.dropped).toBe("output:" + D07);
  w.run(card.act.primary[1]);
  expect(w.s.liveDefault).toBe(JA11);
  expect(w.s.asking).toBe("");
});

test("a system with no real output drops its playing label and keeps the remembered device", () => {
  const w = world({ configured: JA11, files: FILES });
  w.boot([BOOT[0]]);
  w.unplug(JA11);
  expect(w.s.playing).toBe("");
  expect(w.s.inUse).toBe("");
  expect(w.s.store.devices[JA11].title).toBe("FiiO JA11");
});

test("a first hotplug with no available fallback still respects first volume", () => {
  const w = world();
  w.boot([]);
  w.plug(D07, "usb", "Audiocular D07", 0.95);
  expect(w.volume(D07)).toBe(0.3);
});

test("the full six second hub dropout restores only the lost wired output", () => {
  const w = world({ configured: JA11, files: FILES });
  w.boot(BOOT.concat([[D07, "usb", "Audiocular D07", 0.35]]));
  w.unplug(D07);
  w.unplug(JA11);
  expect(w.s.liveDefault).toBe(SPK);
  w.advance(6180);
  w.plug(D07, "usb", "Audiocular D07", 0.35);
  w.plug(JA11, "usb", "FiiO JA11", 0.36);
  expect(w.s.liveDefault).toBe(JA11);
  expect(w.eqWrites()).toEqual([]);
});

test("an audio helper storm keeps one pending status and the last EQ for each device", () => {
  const runner = { running: true, job: {args:["status"]} };
  const s = functions("shell/services/Outputs.qml", ["helper","refresh","next"], {runner, jobs:[], pinned:false, Paths:{bin:"/test"}});
  let called = 0;
  for (let i = 0; i < 100; i++) s.refresh();
  s.refresh(() => called++);
  s.refresh(() => called++);
  expect(s.jobs.length).toBe(1);
  s.jobs[0].then();
  expect(called).toBe(2);
  for (let i = 0; i < 100; i++) s.helper(["eq", JA11, String(i)]);
  expect(s.jobs.map(j => j.args)).toEqual([["status"], ["eq", JA11, "99"]]);
  runner.running = false;
  s.next();
  expect(s.jobs.length).toBe(2);
  runner.job = null;
  s.next();
  expect(runner.command).toEqual(["setpriv","--pdeathsig","KILL","--","/test/kuwai-sound","status"]);
  expect(s.jobs).toHaveLength(1);
});

test("a shared hub that loses the main DAC before the temporary DAC still restores the main DAC", () => {
  const w = world({ configured: JA11, files: FILES });
  w.boot(BOOT.concat([[D07, "usb", "Audiocular D07", 0.35]]));
  w.unplug(JA11);
  expect(w.s.liveDefault).toBe(D07);
  w.advance(100);
  w.unplug(D07);
  expect(w.s.liveDefault).toBe(SPK);
  w.advance(6100);
  w.plug(D07, "usb", "Audiocular D07", 0.35);
  w.advance(200);
  w.plug(JA11, "usb", "FiiO JA11", 0.36);
  expect(w.s.liveDefault).toBe(JA11);
  expect(w.s.asking).toBe("");
  expect(w.cards).toHaveLength(0);
});

test("device type override, non-repeating ear warning memory, per-app routes and helper actions work end to end", () => {
  const w = world({ configured: JA11, files: FILES });
  w.boot(BOOT);
  w.plug(BUDS, "bluetooth", "Sony WF-C510", 0.4);
  expect(w.s.deviceType(BUDS)).toBe("earbuds");
  expect(w.s.deviceIcon(BUDS)).toBe("ear");

  w.s.setDeviceType({ name: BUDS, kind: "bluetooth", title: "Sony WF-C510" }, "car");
  expect(w.s.deviceType(BUDS)).toBe("car");
  expect(w.s.deviceIcon(BUDS)).toBe("car");
  expect(w.s.store.devices[BUDS].worn).toBe("speaker");

  expect(w.s.wasWarned(JA11)).toBe(false);
  w.s.setWarned(JA11);
  expect(w.s.wasWarned(JA11)).toBe(true);
  w.unplug(JA11);
  w.advance(10_000);
  w.plug(JA11, "usb", "FiiO JA11", 0.8);
  expect(w.s.wasWarned(JA11)).toBe(true);

  w.s.setAppRoute("discord", BUDS);
  expect(w.s.appRouteFor("discord")).toBe(BUDS);
  w.s.clearAppRoute("discord");
  expect(w.s.appRouteFor("discord")).toBe("");

  w.helpers = [];
  w.s.restoreStereo(BUDS, "alsa_input.usb-BOYA-00.mono");
  w.s.enableProfile("alsa_card.usb-ja11");
  w.s.setBtAutoswitch(false);
  w.s.setRateMode("hires");
  expect(w.helpers.filter(h => h[0] !== "status")).toEqual([
    ["restore-stereo", BUDS, "alsa_input.usb-BOYA-00.mono"],
    ["enable-profile", "alsa_card.usb-ja11"],
    ["bt-autoswitch", "off"],
    ["rate", "hires"]
  ]);
});

const BOX = "bluez_output.BB_BB_BB_BB_BB_BB.1";
function two(first, policy) {
  let store = O.empty();
  for (const [n, title] of first === BUDS ? [[BUDS, "Sony WF-C510"], [BOX, "JBL Flip"]] : [[BOX, "JBL Flip"], [BUDS, "Sony WF-C510"]]) {
    store = O.adopt(store, { name: n, kind: "bluetooth", title }, 0);
    store = O.setField(store, { name: n }, "onConnect", policy || "ask");
  }
  const w = world({ store, configured: JA11, files: FILES });
  w.boot(BOOT);
  return w;
}
const plugBox = w => w.plug(BOX, "bluetooth", "JBL Flip", 0.3);
const plugBuds = w => w.plug(BUDS, "bluetooth", "Sony WF-C510", 0.3);

test("the higher Bluetooth device takes the sound from the lower one, says so, and asks nothing", () => {
  const w = two(BUDS);
  plugBox(w);
  w.run(() => w.s.play(BOX));
  w.advance(60_000);
  w.cards.length = 0;
  plugBuds(w);
  expect(w.s.inUse).toBe(BUDS);
  expect(w.cards).toEqual([]);
  expect(w.notes.map(n => n.label)).toEqual(["Sound on WF-C510"]);
});

test("a lower one that always plays doesn't take the sound from a higher one; it asks", () => {
  const w = two(BUDS, "switch");
  plugBuds(w);
  expect(w.s.inUse).toBe(BUDS);
  w.advance(60_000);
  plugBox(w);
  expect(w.s.inUse).toBe(BUDS);
  expect(w.moves).toEqual([BUDS]);
  expect(w.cards.map(c => c.name)).toEqual([BOX]);
  w.run(() => w.cards[0].act.primary[1]());
  expect(w.s.inUse).toBe(BOX);
});

test("two that always play, connecting together: the higher one plays whichever came last", () => {
  for (const order of [[plugBox, plugBuds], [plugBuds, plugBox]]) {
    const w = two(BUDS, "switch");
    for (const plug of order) { plug(w); w.advance(300); }
    expect(w.s.inUse).toBe(BUDS);
  }
});

test("a lower one picked by hand with both here keeps the sound when the higher one comes back, until it leaves itself", () => {
  const w = two(BUDS, "switch");
  plugBox(w);
  w.advance(60_000);
  plugBuds(w);
  w.advance(60_000);
  w.run(() => w.s.play(BOX));
  w.advance(60_000);
  w.unplug(BUDS);
  w.advance(60_000);
  plugBuds(w);
  expect(w.s.inUse).toBe(BOX);
  w.advance(60_000);
  w.unplug(BOX);
  expect(w.s.hand).toBe(null);
  w.advance(60_000);
  w.run(() => w.s.send(BUDS));
  w.advance(60_000);
  plugBox(w);
  expect(w.s.inUse).toBe(BUDS);
});

test("picking in another mixer counts as a pick by hand", () => {
  const w = two(BUDS, "switch");
  plugBox(w);
  w.advance(60_000);
  plugBuds(w);
  w.advance(60_000);
  w.run(() => { w.s.Pipewire.preferredDefaultAudioSink = w.s.node(BOX); });
  expect(w.s.inUse).toBe(BOX);
  w.advance(60_000);
  w.unplug(BUDS);
  w.advance(60_000);
  plugBuds(w);
  expect(w.s.inUse).toBe(BOX);
});

test("on a call the higher one asks instead of taking the sound", () => {
  const w = two(BUDS, "switch");
  plugBox(w);
  w.s.node(BOX).profile = "headset-head-unit";
  w.advance(60_000);
  plugBuds(w);
  expect(w.s.inUse).toBe(BOX);
  expect(w.cards.map(c => c.name)).toEqual([BUDS]);
});

test("a wired output playing is never taken by the Bluetooth order", () => {
  const w = two(BUDS);
  plugBox(w);
  w.advance(60_000);
  plugBuds(w);
  expect(w.moves).toEqual([]);
  expect(w.s.inUse).toBe(JA11);
});
