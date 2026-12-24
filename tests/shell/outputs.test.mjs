import { expect, test } from "bun:test";
import * as O from "../../shell/services/outputs.mjs";

const JA11 = "alsa_output.usb-FIIO_JadeAudio_JA11-00.analog-stereo";
const D07 = "alsa_output.usb-TTGK_Technology_Co._Ltd_Audiocular_D07-00.analog-stereo";
const SPK = "alsa_output.pci-0000_00_1f.3.analog-stereo";
const HDMI = "alsa_output.pci-0000_01_00.1.hdmi-stereo";
const BUDS = "bluez_output.41_42_FC_8B_C5_71.1";

const dev = (name, kind, title, volume) => ({ name, kind, title, volume: volume === undefined ? 0.4 : volume });
const ja11 = dev(JA11, "usb", "FiiO JA11", 0.36);
const d07 = dev(D07, "usb", "Audiocular D07", 0.35);
const spk = dev(SPK, "builtin", "Built-in Speakers", 0.4);
const hdmi = dev(HDMI, "hdmi", "XV272U X1", 0.55);
const buds = dev(BUDS, "bluetooth", "Sony WF-C510", 1);

function known(...ds) {
  let s = O.empty();
  for (const d of ds) s = O.adopt(s, d, 1000, d.name === JA11 || d.name === D07 ? "cadenza" : undefined);
  return s;
}

test("the kind comes from what PipeWire says about the device", () => {
  expect(O.kindOf({ "device.api": "bluez5" }, BUDS)).toBe("bluetooth");
  expect(O.kindOf({ "device.bus": "usb", "device.profile.name": "analog-stereo" }, JA11)).toBe("usb");
  expect(O.kindOf({ "device.bus": "pci", "device.profile.name": "hdmi-stereo" }, HDMI)).toBe("hdmi");
  expect(O.kindOf({ "device.bus": "pci", "device.profile.name": "analog-stereo" }, SPK)).toBe("builtin");
  expect(O.kindOf({}, BUDS)).toBe("bluetooth");
  expect(O.kindOf({}, "something")).toBe("other");
});

test("a new output takes its place by kind: DACs, then Bluetooth, then the speakers, HDMI last", () => {
  const rows = O.ordered(O.empty(), [hdmi, spk, buds, ja11]);
  expect(rows.map(r => r.name)).toEqual([JA11, BUDS, SPK, HDMI]);
  expect(rows.every(r => r.present)).toBe(true);
});

test("HDMI never asks by default; everything else asks", () => {
  expect(O.defaults("hdmi").onConnect).toBe("never");
  for (const k of ["usb", "bluetooth", "builtin", "other"]) expect(O.defaults(k).onConnect).toBe("ask");
});

test("a device that has never been seen starts at the safe level, and the cap is remembered", () => {
  const r = O.appear(O.empty(), buds, 5000, 0.3);
  expect(r.isNew).toBe(true);
  expect(r.volume).toBe(0.3);
  expect(r.action).toBe("ask");
  expect(r.store.devices[BUDS].started).toBe(0.3);
  expect(O.appear(O.empty(), dev(BUDS, "bluetooth", "Sony WF-C510", 0.2), 5000, 0.3).volume).toBe(null);
});

test("a device seen before keeps the volume WirePlumber restores; kuwai doesn't set it again", () => {
  let s = known(buds);
  s = O.noteVolume(s, BUDS, 0.42);
  const r = O.appear(s, buds, 9000, 0.3);
  expect(r.isNew).toBe(false);
  expect(r.volume).toBe(null);
});

test("a limit holds on arrival and above it", () => {
  let s = O.setField(known(ja11), ja11, "limit", 0.5);
  expect(O.appear(s, dev(JA11, "usb", "FiiO JA11", 0.8), 2, 0.3).volume).toBe(0.5);
  expect(O.appear(s, ja11, 2, 0.3).volume).toBe(null);
  expect(O.overLimit(s, JA11, 0.9)).toBe(0.5);
  expect(O.overLimit(s, JA11, 0.5)).toBe(null);
  expect(O.overLimit(known(spk), SPK, 1)).toBe(null);
});

test("connecting asks, unless the owner said play or never for that device", () => {
  let s = known(buds);
  expect(O.appear(s, buds, 1, 0.3).action).toBe("ask");
  s = O.setField(s, buds, "onConnect", "switch");
  expect(O.appear(s, buds, 1, 0.3).action).toBe("switch");
  s = O.setField(s, buds, "onConnect", "never");
  expect(O.appear(s, buds, 1, 0.3).action).toBe("none");
});

test("a device that just appeared and took the default by itself is put back", () => {
  const s = known(ja11, buds);
  const ctx = { prev: JA11, next: BUDS, store: s, now: 10000, freshAt: { [BUDS]: 8000 }, present: [JA11, BUDS] };
  expect(O.guard(ctx)).toBe("revert");
  expect(O.guard(Object.assign({}, ctx, { intent: BUDS, intentAt: 9500 }))).toBe("accept");
  expect(O.guard(Object.assign({}, ctx, { store: O.setField(s, buds, "onConnect", "switch") }))).toBe("accept");
  expect(O.guard(Object.assign({}, ctx, { now: 8000 + O.FRESH_MS + 1 }))).toBe("accept");
  expect(O.guard(Object.assign({}, ctx, { present: [BUDS] }))).toBe("accept");
});

test("HDMI plugged in for a display doesn't take the sound", () => {
  const s = known(ja11);
  expect(O.guard({ prev: JA11, next: HDMI, kind: "hdmi", store: s, now: 3, freshAt: { [HDMI]: 1 }, present: [JA11, HDMI] })).toBe("revert");
});

test("the owner choosing an output that has been there a while is never undone", () => {
  const s = known(ja11, spk);
  expect(O.guard({ prev: JA11, next: SPK, store: s, now: 100000, freshAt: { [SPK]: 0 }, present: [JA11, SPK] })).toBe("accept");
});

test("EasyEffects' own sink as the default is moved to the device behind it", () => {
  expect(O.guard({ prev: JA11, next: "easyeffects_sink", behind: JA11, store: O.empty(), now: 1, present: [JA11] })).toBe("behind");
  expect(O.guard({ prev: JA11, next: "easyeffects_sink", behind: "", store: O.empty(), now: 1, present: [JA11] })).toBe("accept");
});

test("when the output in use goes, the best one left plays, skipping those set to never", () => {
  let s = known(ja11, d07, buds, spk, hdmi);
  expect(O.fallback(s, JA11, [d07, spk, hdmi])).toBe(D07);
  expect(O.fallback(s, JA11, [spk, hdmi])).toBe(SPK);
  expect(O.fallback(s, JA11, [hdmi])).toBe(HDMI);
  expect(O.fallback(s, JA11, [])).toBe(null);
  expect(O.move(s, [spk], SPK, -10)).toBe(s);
  for (let i = 0; i < 3; i++) s = O.move(s, [spk], SPK, -1);
  expect(O.ordered(s, [])[0].name).toBe(SPK);
  expect(O.fallback(s, BUDS, [ja11, spk])).toBe(SPK);
});

test("moving a device up and down reorders the list and keeps absent ones", () => {
  let s = known(ja11, d07, buds);
  s = O.move(s, [ja11, d07], BUDS, -1);
  expect(O.ordered(s, [ja11, d07]).map(r => r.name)).toEqual([JA11, BUDS, D07]);
  s = O.move(s, [ja11, d07], JA11, -1);
  expect(O.ordered(s, []).map(r => r.name)).toEqual([JA11, BUDS, D07]);
  s = O.move(s, [ja11, d07, spk], SPK, -1);
  expect(O.ordered(s, [spk]).map(r => r.name)).toEqual([JA11, BUDS, SPK, D07]);
});

test("the store survives a round trip and refuses what doesn't belong", () => {
  let s = known(ja11, buds);
  s = O.setField(s, buds, "eq", "");
  s = O.setField(s, buds, "onConnect", "never");
  const back = O.parse(O.serialize(s));
  expect(back.order).toEqual(s.order);
  expect(back.devices[BUDS].onConnect).toBe("never");
  expect(back.devices[JA11].eq).toBe("cadenza");
  const bad = O.parse(JSON.stringify({ devices: { "../x": {}, easyeffects_sink: {}, [JA11]: { onConnect: "always", eq: "../../etc", limit: 9, kind: "usb" } }, order: [1, JA11, JA11] }));
  expect(Object.keys(bad.devices)).toEqual([JA11]);
  expect(bad.devices[JA11].onConnect).toBe("ask");
  expect(bad.devices[JA11].eq).toBe("");
  expect(bad.devices[JA11].limit).toBe(0);
  expect(bad.order).toEqual([JA11]);
  expect(O.parse("not json")).toEqual(O.empty());
  expect(O.setField(s, buds, "onConnect", "sometimes")).toBe(s);
  expect(O.setField(s, buds, "eq", "a/b")).toBe(s);
});

test("forgetting an absent device drops it from the list", () => {
  const s = O.forget(known(ja11, buds), BUDS);
  expect(O.ordered(s, []).map(r => r.name)).toEqual([JA11]);
});

test("WirePlumber is anchored to the output in use, only when that moves no sound", () => {
  const base = { armed: true, inUse: JA11, liveDefault: JA11, configured: "", present: [JA11, SPK] };
  expect(O.anchor(base)).toBe(JA11);
  expect(O.anchor(Object.assign({}, base, { configured: JA11 }))).toBe("");
  expect(O.anchor(Object.assign({}, base, { liveDefault: SPK }))).toBe("");
  expect(O.anchor(Object.assign({}, base, { armed: false }))).toBe("");
  expect(O.anchor(Object.assign({}, base, { present: [SPK] }))).toBe("");
  expect(O.anchor(Object.assign({}, base, { inUse: "easyeffects_sink", liveDefault: "easyeffects_sink" }))).toBe("");
});

test("a new device with no EQ file of its own gets None once; one with a file is left alone", () => {
  const report = { readable: true, sinks: { [BUDS]: { eq: null, legacy: null }, [JA11]: { eq: "cadenza", legacy: null } } };
  expect(O.needsFlat(report, BUDS, true)).toBe(true);
  expect(O.needsFlat(report, BUDS, false)).toBe(false);
  expect(O.needsFlat(report, JA11, true)).toBe(false);
  expect(O.needsFlat({ readable: false, sinks: report.sinks }, BUDS, true)).toBe(false);
  expect(O.needsFlat(report, "nobody", true)).toBe(false);
});

test("a present device's EQ is what EasyEffects will load for it, not what kuwai once wrote down", () => {
  const s = known(ja11, buds);
  const report = { sinks: { [JA11]: { eq: O.FLAT }, [BUDS]: { eq: null } } };
  const rows = O.ordered(s, [ja11, buds], report);
  expect(rows.find(r => r.name === JA11).eq).toBe("");
  expect(rows.find(r => r.name === BUDS).eq).toBe("");
  expect(O.ordered(s, [], report).find(r => r.name === JA11).eq).toBe("cadenza");
  expect(O.autoloadEq(report, JA11)).toBe("");
  expect(O.autoloadEq(report, BUDS)).toBe(null);
});

test("Playing now and the playing row say the same EQ, and the headphones are never read as the EQ", () => {
  const rt = O.route({ name: JA11, title: "FiiO JA11", detail: "Kiwi Ears Cadenza", running: false, effects: false, preset: "cadenza" });
  expect(rt.eqLine).toBe("EQ off");
  expect(rt.stopped).toBe(true);
  expect(O.playingDetail(rt)).toBe("With Kiwi Ears Cadenza");
  const rows = O.ordered(known(ja11), [Object.assign({}, ja11, { detail: "Kiwi Ears Cadenza" })]);
  expect(O.rowLine(rows[0], JA11, 0, rt)).toBe("Playing · EQ off · with Kiwi Ears Cadenza");
  const on = O.route({ name: JA11, title: "FiiO JA11", running: true, effects: true, preset: "cadenza" });
  expect(O.rowLine(rows[0], JA11, 0, on)).toBe("Playing · Cadenza EQ · with Kiwi Ears Cadenza");
  expect(O.rowLine(rows[0], SPK, 0, on)).toBe("Connected · with Kiwi Ears Cadenza");
});

test("the route says the device, the EQ and a Bluetooth codec", () => {
  expect(O.route({ title: "FiiO JA11", effects: true, preset: "cadenza" }).line).toBe("Cadenza EQ");
  expect(O.route({ title: "Sony WF-C510", effects: true, preset: O.FLAT, codec: "aac" }).line).toBe("EQ off · AAC");
  expect(O.route({ effects: false, preset: "cadenza" }).eqOn).toBe(false);
  expect(O.route({ effects: true, bypass: true, preset: "cadenza" }).line).toBe("EQ off");
  expect(O.route({ effects: true, bypass: true, preset: "cadenza" }).bypassed).toBe(true);
  expect(O.route({ running: false, effects: true, preset: "cadenza" }).eqOn).toBe(false);
  expect(O.codecLabel("sbc_xq")).toBe("SBC XQ");
  expect(O.codecLabel("weird")).toBe("WEIRD");
});

test("the EQ choices are None and EasyEffects' presets, without kuwai's flat one", () => {
  expect(O.presetChoices(["cadenza", O.FLAT, "bad/name"], "").map(c => c.id)).toEqual(["", "cadenza"]);
  expect(O.presetChoices([], "gone").map(c => c.id)).toEqual(["", "gone"]);
});

test("the cards say it in few words", () => {
  const ask = O.askCard(buds);
  expect(ask.title).toBe("Play on WF-C510?");
  expect(ask.sub).toBe("");
  expect(ask.kind).toBe("output");
  expect(ask.link).toBe("bluetooth");
  expect(O.fallbackNote(ja11).label).toBe("Sound on JA11");
  expect(O.fallbackNote(ja11).kind).toBe("output");
});

test("only Bluetooth and USB outputs connecting are worth a question", () => {
  const now = 100_000;
  expect(O.freshConnect(buds, [], now)).toBe(true);
  expect(O.freshConnect(ja11, [], now)).toBe(true);
  expect(O.freshConnect(spk, [], now)).toBe(false);
  expect(O.freshConnect(hdmi, [], now)).toBe(false);
  expect(O.freshConnect(dev("x", "other", "Loopback"), [], now)).toBe(false);
});

test("a device back within seconds is a re-apply or a rename, not a connect; anything right after a disconnect is churn", () => {
  const now = 100_000;
  const gone = (d, ago) => Object.assign({}, d, { at: now - ago });
  expect(O.freshConnect(ja11, [gone(ja11, 1500)], now)).toBe(false);
  expect(O.freshConnect(ja11, [gone(ja11, 4000)], now)).toBe(false);
  expect(O.freshConnect(ja11, [gone(ja11, 6000)], now)).toBe(true);
  const renamed = Object.assign({}, buds, { name: BUDS.replace(/\.1$/, ".2"), address: "AC:80:0A:11:22:04" });
  expect(O.freshConnect(renamed, [gone(Object.assign({}, buds, { address: "AC:80:0A:11:22:04" }), 3000)], now)).toBe(false);
  expect(O.freshConnect(d07, [gone(buds, 300)], now)).toBe(false);
  expect(O.freshConnect(d07, [gone(buds, 3000)], now)).toBe(true);
  expect(O.recentGone([gone(buds, 9000), gone(ja11, 10)], now).map(g => g.name)).toEqual([JA11]);
});

test("a resume is armed only for headphone-class fallbacks and only for players playing in the second before", () => {
  const at = 50_000;
  const players = [
    { name: "cider", playing: true, paused: false },
    { name: "zen", playing: false, paused: true, stoppedAt: at - 400 },
    { name: "vlc", playing: false, paused: true, stoppedAt: at - 60_000 }
  ];
  expect(O.resumeArm(players, at, "usb").names).toEqual(["cider", "zen"]);
  expect(O.resumeArm(players, at, "bluetooth").names).toEqual(["cider", "zen"]);
  expect(O.resumeArm(players, at, "builtin")).toBe(null);
  expect(O.resumeArm(players, at, "hdmi")).toBe(null);
  expect(O.resumeArm([{ name: "vlc", playing: false, paused: true, stoppedAt: at - 5000 }], at, "usb")).toBe(null);
});

test("only a pause right around the fallback is undone, never a stop, never late, never a player that was already paused", () => {
  const at = 50_000;
  const arm = { at, names: ["cider", "zen"] };
  const p = (name, paused, stoppedAt) => ({ name, playing: !paused, paused, stoppedAt });
  expect(O.toResume(arm, [p("cider", true, at + 250)], at + 300)).toEqual(["cider"]);
  expect(O.toResume(arm, [p("zen", true, at - 400)], at + 300)).toEqual(["zen"]);
  expect(O.toResume(arm, [p("cider", false, at + 250)], at + 300)).toEqual([]);
  expect(O.toResume(arm, [{ name: "cider", playing: false, paused: false, stoppedAt: at + 100 }], at + 300)).toEqual([]);
  expect(O.toResume(arm, [p("cider", true, at + 250)], at + O.RESUME_AFTER_MS + 1)).toEqual([]);
  expect(O.toResume(arm, [p("vlc", true, at + 100)], at + 300)).toEqual([]);
  expect(O.toResume(null, [p("cider", true, at + 100)], at + 300)).toEqual([]);
});

test("the status line says what the device is doing", () => {
  const rows = O.ordered(known(ja11, buds), [ja11]);
  expect(O.status(rows[0], JA11, 0)).toBe("Playing");
  expect(O.status(rows[1], JA11, 1000 + 3 * 86400000)).toBe("Not connected · 3 days ago");
  expect(O.ago(30 * 60000)).toBe("30 min ago");
});

test("a device that goes is remembered as seen when it went", () => {
  const s = O.gone(known(buds), BUDS, 99000);
  expect(s.devices[BUDS].seen).toBe(99000);
  expect(O.gone(s, "nobody", 1)).toBe(s);
});

test("USB digital audio stays USB, including older records without changing policy", () => {
  const digital = JA11.replace("analog-stereo", "iec958-stereo");
  expect(O.kindOf({"device.profile.name":"iec958-stereo"}, digital)).toBe("usb");
  expect(O.validName("auto_null")).toBe(false);
  const saved = O.parse(JSON.stringify({order:[JA11,digital,"auto_null"],devices:{
    [JA11]:ja11, [digital]:{kind:"hdmi",onConnect:"never"}, auto_null:{kind:"other"}}}));
  expect(saved.devices[digital]).toMatchObject({kind:"usb",onConnect:"never"});
  expect(saved.order).toEqual([JA11,digital]);
  expect(O.missingPreferred(O.ordered(saved,[spk]))?.name).toBe(JA11);
  expect(O.missingPreferred(O.ordered(saved,[{...ja11,name:digital}]))).toBeNull();
});

test("one device type source of truth covers speaker, headphones, earbuds, car, TV and hearing aid", () => {
  expect(O.DEVICE_TYPES).toEqual(["speaker", "headphones", "earbuds", "car", "tv", "hearing-aid"]);
  expect(O.deviceType({ kind: "bluetooth", names: ["Toyota Car Audio"] })).toBe("car");
  expect(O.deviceType({ kind: "bluetooth", names: ["Living Room TV"] })).toBe("tv");
  expect(O.deviceType({ kind: "hdmi", names: ["XV272U X1"] })).toBe("tv");
  expect(O.deviceType({ kind: "bluetooth", names: ["Phonak Hearing Aid"] })).toBe("hearing-aid");
  expect(O.deviceType({ kind: "bluetooth", names: ["Sony WF-C510"] })).toBe("earbuds");
  expect(O.deviceType({ kind: "bluetooth", names: ["WH-1000XM5"] })).toBe("headphones");
  expect(O.deviceType({ kind: "bluetooth", names: ["JBL Flip 6"] })).toBe("speaker");
  expect(O.wornOnEars({ kind: "bluetooth", names: ["Phonak Hearing Aid"] })).toBe(true);
  expect(O.wornOnEars({ kind: "bluetooth", names: ["Toyota Car Audio"] })).toBe(false);
  expect(O.wornOnEars({ kind: "bluetooth", names: ["Living Room TV"] })).toBe(false);
  expect(O.deviceIcon("car")).toBe("car");
  expect(O.deviceIcon("tv")).toBe("television");
  expect(O.deviceIcon("earbuds")).toBe("ear");
  expect(O.deviceIcon("headphones")).toBe("headphones");
  expect(O.deviceIcon("hearing-aid")).toBe("ear");
  expect(O.deviceIcon("speaker")).toBe("speaker-high");
  expect(O.deviceLabel("hearing-aid")).toBe("Hearing aid");

  let s = known(buds);
  s = O.setField(s, buds, "form", "car");
  expect(s.devices[BUDS].form).toBe("car");
  expect(s.devices[BUDS].worn).toBe("speaker");
  const back = O.parse(O.serialize(s));
  expect(back.devices[BUDS].form).toBe("car");
  expect(back.devices[BUDS].worn).toBe("speaker");
  expect(O.ordered(back, [buds])[0].form).toBe("car");
  expect(O.ordered(back, [buds])[0].worn).toBe(false);
});

test("device and microphone names strip PipeWire/ALSA plumbing into human labels", () => {
  expect(O.cleanDeviceName("Family 17h/19h HD Audio Controller Analog Stereo", { kind: "builtin", jack: false })).toBe("Built-in Speakers");
  expect(O.cleanDeviceName("ALC257 Analog", { kind: "builtin", jack: true })).toBe("Headphone Jack");
  expect(O.cleanDeviceName("GA104 High Definition Audio Controller Digital Stereo (HDMI)", { kind: "hdmi", monitor: "Acer XV272U" })).toBe("Acer XV272U");
  expect(O.cleanDeviceName("GA104 High Definition Audio Controller Digital Stereo (HDMI)", { kind: "hdmi" })).toBe("Display Audio");
  expect(O.cleanDeviceName("JadeAudio JA11 Analog Stereo", { kind: "usb" })).toBe("JadeAudio JA11");
  expect(O.cleanDeviceName("Easy Effects Sink", { kind: "other" })).toBe("Output");
  expect(O.cleanMicName("BOYA mini Analog Mono")).toBe("BOYA mini");
  expect(O.cleanMicName("Family 17h/19h HD Audio Controller Analog Stereo", { internal: true })).toBe("Built-in Microphone");
  expect(O.cleanMicName("easyeffects_source")).toBe("Microphone");
});

test("call audio detects HFP degradation and recommends a good local mic, or confirms stereo kept", () => {
  const sources = [
    { name: "bluez_input.41_42_FC_8B_C5_71.0", title: "WF-C510", kind: "bluetooth" },
    { name: "alsa_input.pci-0000_00_1f.3.analog-stereo", title: "Built-in Microphone", kind: "pci", internal: true },
    { name: "alsa_input.usb-BOYA_mini-00.mono-fallback", title: "BOYA mini", kind: "usb", bus: "usb" }
  ];
  expect(O.pickGoodMic(sources)).toEqual({ name: "alsa_input.usb-BOYA_mini-00.mono-fallback", title: "BOYA mini" });

  const hfp = O.callAudioState({
    activeOutput: { ...buds, address: "AC:80:0A:11:22:04", profile: "headset-head-unit-msbc" },
    sources
  });
  expect(hfp?.kind).toBe("degraded");
  expect(hfp?.goodMic?.title).toBe("BOYA mini");
  expect(hfp?.detail).toContain("BOYA mini");

  const kept = O.callAudioState({
    activeOutput: { ...buds, address: "AC:80:0A:11:22:04", profile: "a2dp-sink-aac" },
    activeSource: { name: "alsa_input.usb-BOYA_mini-00.mono-fallback", title: "BOYA mini", kind: "usb" },
    sources,
    micInUse: true
  });
  expect(kept?.kind).toBe("protected");
  expect(kept?.title).toContain("Stereo kept");
});

test("soundIssue prioritizes actionable sound problems with one fix step", () => {
  expect(O.soundIssue({ pwReady: false })?.id).toBe("service-down");
  expect(O.soundIssue({ pwReady: true, btFailed: { name: "Sony WF-C510", address: "AA:BB", reason: "Out of range" } })?.id).toBe("bt-failed");
  expect(O.soundIssue({ pwReady: true, btConnecting: { name: "Sony WF-C510", address: "AA:BB" } })?.id).toBe("bt-connecting");
  expect(O.soundIssue({ pwReady: true, usbProfileOff: { title: "FiiO JA11", card: "alsa_card.usb-ja11" } })?.actionLabel).toBe("Enable audio");
  expect(O.soundIssue({ pwReady: true, activeOutput: null, sinkCount: 0 })?.id).toBe("no-output");
  expect(O.soundIssue({ pwReady: true, activeOutput: buds, sinkCount: 1, callState: { kind: "degraded", title: "Call mode", detail: "Low quality", goodMic: { name: "usb_mic", title: "BOYA" } } })?.actionLabel).toBe("Restore stereo");
  expect(O.soundIssue({ pwReady: true, activeOutput: ja11, sinkCount: 1, muted: true })?.actionLabel).toBe("Unmute");
  expect(O.soundIssue({ pwReady: true, activeOutput: ja11, sinkCount: 1, muted: false, volume: 0, hasPlayingApp: true })?.actionLabel).toBe("Set to 30%");
  expect(O.soundIssue({ pwReady: true, activeOutput: ja11, sinkCount: 1, muted: false, volume: 0.4, hasPlayingApp: false })).toBeNull();
});

test("per-app output routing is remembered, serialized, validated and cleared cleanly", () => {
  let s = O.setAppRoute(known(ja11, buds), "Discord", BUDS);
  expect(O.appRouteFor(s, "discord")).toBe(BUDS);
  const back = O.parse(O.serialize(s));
  expect(O.appRouteFor(back, "discord")).toBe(BUDS);
  expect(O.setAppRoute(back, "discord", "easyeffects_sink")).toBe(back);
  const cleared = O.clearAppRoute(back, "discord");
  expect(O.appRouteFor(cleared, "discord")).toBe("");
});

test("sample rate format labels and starter EQ presets work cleanly", () => {
  expect(O.formatLabel(48000, "s24le")).toBe("48 kHz · 24-bit");
  expect(O.formatLabel(44100, "float32le")).toBe("44.1 kHz · 32-bit");
  expect(O.presetChoices(["cadenza"], "", true).map(c => c.label)).toEqual(["None", "Cadenza", "Warm", "Vocal", "Bass", "Bright"]);
  expect(O.rateModeChoices().map(c => c.id)).toEqual(["smooth", "hires", "follow"]);
  expect(O.rateModeInfo("follow").detail).toContain("44.1");
});

const EARS = "bluez_output.AA_AA_AA_AA_AA_AA.1";
const BOX = "bluez_output.BB_BB_BB_BB_BB_BB.1";
function pair() {
  let s = O.adopt(O.empty(), { name: EARS, kind: "bluetooth", title: "Ears" }, 1);
  s = O.adopt(s, { name: "alsa_output.usb-X-00.analog-stereo", kind: "usb", title: "DAC" }, 1);
  return O.adopt(s, { name: BOX, kind: "bluetooth", title: "Box" }, 1);
}

test("between two Bluetooth devices the higher one plays, and a pick made with both here holds", () => {
  const s = pair();
  expect(O.contest(s, BOX, EARS, null)).toBe("next");
  expect(O.contest(s, EARS, BOX, null)).toBe("current");
  expect(O.contest(s, BOX, EARS, O.handPick(BOX, [BOX, EARS]))).toBe("current");
  expect(O.contest(s, BOX, EARS, O.handPick(BOX, [BOX]))).toBe("next");
  expect(O.contest(s, BOX, EARS.replace(/1$/, "2"), null)).toBe("current");
  expect(O.contest(s, BOX, BOX.replace(/1$/, "2"), null)).toBe("");
  expect(O.contest(s, "alsa_output.usb-X-00.analog-stereo", EARS, null)).toBe("");
  expect(O.contest(O.setField(s, { name: EARS }, "onConnect", "never"), BOX, EARS, null)).toBe("current");
  expect(O.handPick("alsa_output.usb-X-00.analog-stereo", [EARS])).toBe(null);
});

test("moving a Bluetooth device trades places with the next Bluetooth one and leaves the rest alone", () => {
  const s = pair();
  const before = s.order.slice();
  const m = O.moveBluetooth(s, [], BOX, -1);
  expect(m.order.filter(n => n.startsWith("bluez"))).toEqual([BOX, EARS]);
  expect(m.order.indexOf("alsa_output.usb-X-00.analog-stereo")).toBe(before.indexOf("alsa_output.usb-X-00.analog-stereo"));
  expect(O.moveBluetooth(s, [], EARS, -1)).toBe(s);
  expect(O.moveBluetooth(s, [], BOX, 1)).toBe(s);
  expect(O.moveBluetooth(s, [], "bluez_output.nobody.1", 1)).toBe(s);
});

test("what happens on connecting says that the order decides between Bluetooth devices", () => {
  expect(O.policyLine({ kind: "usb", onConnect: "ask" })).toBe("Asks before playing through it");
  expect(O.policyLine({ kind: "bluetooth", onConnect: "switch" })).toContain("their order decides");
  expect(O.policyLine({ kind: "bluetooth", onConnect: "never" })).not.toContain("order");
});
