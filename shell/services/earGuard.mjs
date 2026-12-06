const HEADPHONE_RE = /(bluez_output|headphone|headset|earbud|earphone|airpods|buds|iem|fiio|audiocular|dongle|dac|usb-audio|usb_audio)/i;
const SPEAKER_RE = /(hdmi|displayport|speaker|built-in|internal|sof-hda-dsp.*speaker|easyeffects)/i;

export function isHeadphoneSink(name = "", desc = "") {
    const hay = `${name} ${desc}`;
    if (!hay.trim()) return false;
    if (HEADPHONE_RE.test(hay)) return true;
    return !SPEAKER_RE.test(hay) && /analog-headphones|usb-/i.test(hay);
}

export function shouldWarn({
    sinkName = "",
    sinkDesc = "",
    volume = 0,
    muted = false,
    playing = false,
    ignoredSink = "",
    ignoredSinks = null,
    threshold = 0.75,
} = {}) {
    if (!playing || muted || !sinkName) return false;
    if (ignoredSink === sinkName || (ignoredSinks && ignoredSinks[sinkName])) return false;
    if (!isHeadphoneSink(sinkName, sinkDesc)) return false;
    return Number(volume) >= threshold;
}
