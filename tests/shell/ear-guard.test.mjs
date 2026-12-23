import { describe, expect, test } from "bun:test";
import { describeSummary, emptySummary, parseSummary, recordListening, shouldWarn } from "../../shell/services/earGuard.mjs";
import * as O from "../../shell/services/outputs.mjs";

const bt = name => O.wornOnEars({ kind: "bluetooth", names: [name] });

describe("the ear warning", () => {
  test("only comes for loud, playing, unmuted sound on something worn", () => {
    const base = { sinkName: "usb-dac", worn: true, volume: 0.82, muted: false, playing: true };
    expect(shouldWarn(base)).toBe(true);
    expect(shouldWarn({ ...base, worn: false })).toBe(false);
    expect(shouldWarn({ ...base, volume: 0.65 })).toBe(false);
    expect(shouldWarn({ ...base, muted: true })).toBe(false);
    expect(shouldWarn({ ...base, playing: false })).toBe(false);
    expect(shouldWarn({ ...base, ignoredSinks: { "usb-dac": true } })).toBe(false);
    expect(shouldWarn({ ...base, ignoredSinks: { other: true } })).toBe(true);
    expect(shouldWarn({})).toBe(false);
  });

  test("never comes for a Bluetooth speaker, whatever form it reports", () => {
    for (const name of ["Mini boost 4", "JBL Flip 6", "JBL Go 3", "JBL Charge 5", "Soundcore Motion Boom", "SRS-XB13", "Bose SoundLink Mini", "UE BOOM 3", "Samsung Soundbar", "Living Room TV", "HomePod mini", "Echo Dot"])
      expect([name, bt(name)]).toEqual([name, false]);
  });

  test("comes for earbuds, headphones and headsets", () => {
    for (const name of ["AirPods Pro", "AirPods Max", "WF-C510", "WH-1000XM5", "Galaxy Buds3 Pro", "Pixel Buds Pro", "Bose QuietComfort Ultra", "OnePlus Buds 4", "Soundcore Liberty 4", "boAt Airdopes 141", "Nothing Ear (2)", "HyperX Cloud Headset"])
      expect([name, bt(name)]).toEqual([name, true]);
  });

  test("a Bluetooth name that says nothing is left alone", () => {
    expect(bt("LE-7731")).toBe(false);
    expect(O.wornOnEars({ kind: "bluetooth", names: ["", undefined, null] })).toBe(false);
  });

  test("the headphone jack counts, the laptop's speakers and a screen do not", () => {
    expect(O.wornOnEars({ kind: "builtin", jack: true, names: ["Built-in Audio"] })).toBe(true);
    expect(O.wornOnEars({ kind: "builtin", jack: false, names: ["Built-in Audio"] })).toBe(false);
    expect(O.wornOnEars({ kind: "hdmi", names: ["Headphone out"] })).toBe(false);
  });

  test("a device you have a picture for is what the picture says", () => {
    expect(O.wornOnEars({ kind: "usb", names: ["JadeAudio JA11"], art: "iem" })).toBe(true);
    expect(O.wornOnEars({ kind: "usb", names: ["FiiO K7"], art: "speaker" })).toBe(false);
  });

  test("what you said wins and is remembered", () => {
    expect(O.wornOnEars({ kind: "bluetooth", names: ["AirPods"], said: "speaker" })).toBe(false);
    expect(O.wornOnEars({ kind: "bluetooth", names: ["LE-7731"], said: "worn" })).toBe(true);
    const dev = { name: "bluez_output.X", kind: "bluetooth", title: "Buds" };
    const said = O.setField(O.empty(), dev, "worn", "speaker");
    expect(said.devices["bluez_output.X"].worn).toBe("speaker");
    expect(O.setField(said, dev, "worn", "maybe")).toBe(said);
    expect(O.parse(JSON.stringify(said)).devices["bluez_output.X"].worn).toBe("speaker");
    const bad = JSON.parse(JSON.stringify(said));
    bad.devices["bluez_output.X"].worn = "$(rm)";
    expect(O.parse(JSON.stringify(bad)).devices["bluez_output.X"].worn).toBeUndefined();
  });

  test("never repeats a warning for an already-warned device", () => {
    const base = { sinkName: "usb-dac", worn: true, volume: 0.85, muted: false, playing: true };
    expect(shouldWarn({ ...base, warnedSinks: { "usb-dac": 12345 } })).toBe(false);
    expect(shouldWarn({ ...base, warnedSinks: { other: 12345 } })).toBe(true);
  });

  test("opt-in listening summary records only worn devices when enabled and never nags", () => {
    const now = Date.UTC(2026, 11, 23, 12, 0, 0);
    let s = emptySummary();
    s = recordListening(s, { enabled: false, worn: true, playing: true, muted: false, volume: 0.8, deviceTitle: "WF-C510", now });
    expect(s.days).toEqual([]);
    s = recordListening(s, { enabled: true, worn: false, playing: true, muted: false, volume: 0.9, deviceTitle: "JBL Flip 6", now });
    expect(s.days).toEqual([]);
    s = recordListening(s, { enabled: true, worn: true, playing: true, muted: true, volume: 0.9, deviceTitle: "WF-C510", now });
    expect(s.days).toEqual([]);

    s = recordListening(s, { enabled: true, worn: true, playing: true, muted: false, volume: 0.5, deviceTitle: "WF-C510", now, minutes: 30 });
    s = recordListening(s, { enabled: true, worn: true, playing: true, muted: false, volume: 0.8, deviceTitle: "WF-C510", now, minutes: 10 });
    const round = parseSummary(JSON.stringify(s));
    const desc = describeSummary(round, now);
    expect(desc.todayMinutes).toBe(40);
    expect(desc.weekMinutes).toBe(40);
    expect(desc.weekLoudMinutes).toBe(10);
    expect(desc.headline).toContain("Today: 40 min");
    expect(desc.detail).toContain("WF-C510");
  });
});
