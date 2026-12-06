import { describe, expect, test } from "bun:test";
import { isHeadphoneSink, shouldWarn } from "../../shell/services/earGuard.mjs";

describe("earGuard headphone safety", () => {
  test("detects USB DACs, IEMs, and Bluetooth headsets while ignoring speakers", () => {
    expect(isHeadphoneSink("alsa_output.usb-FiiO_JA11-00.analog-stereo", "FiiO JA11")).toBe(true);
    expect(isHeadphoneSink("bluez_output.AA_BB_CC.a2dp-sink", "AirPods Pro")).toBe(true);
    expect(isHeadphoneSink("alsa_output.pci-0000_00_1f.3.analog-stereo", "Built-in Speakers")).toBe(false);
    expect(isHeadphoneSink("alsa_output.pci-0000_01_00.1.hdmi-stereo", "Acer HDMI")).toBe(false);
  });

  test("warns only when playing unmuted loud audio on headphones and respects session ignore", () => {
    const base = {
      sinkName: "alsa_output.usb-FiiO_JA11-00.analog-stereo",
      sinkDesc: "FiiO JA11",
      volume: 0.82,
      muted: false,
      playing: true,
      ignoredSink: "",
    };
    expect(shouldWarn(base)).toBe(true);
    expect(shouldWarn({ ...base, volume: 0.65 })).toBe(false);
    expect(shouldWarn({ ...base, muted: true })).toBe(false);
    expect(shouldWarn({ ...base, playing: false })).toBe(false);
    expect(shouldWarn({ ...base, ignoredSink: base.sinkName })).toBe(false);
    expect(shouldWarn({ ...base, ignoredSinks: { [base.sinkName]: true } })).toBe(false);
    expect(shouldWarn({ ...base, ignoredSinks: { other: true } })).toBe(true);
  });
});
