export function shouldWarn({
    sinkName = "",
    worn = false,
    volume = 0,
    muted = false,
    playing = false,
    ignoredSinks = null,
    threshold = 0.75,
} = {}) {
    if (!playing || muted || !sinkName || !worn) return false;
    if (ignoredSinks && ignoredSinks[sinkName]) return false;
    return Number(volume) >= threshold;
}
