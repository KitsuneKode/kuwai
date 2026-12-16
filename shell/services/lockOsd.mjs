// @ts-check

/** @param {unknown} name @returns {boolean} */
export function isInternalScreen(name) {
    return typeof name === "string" && /^(?:eDP|LVDS|DSI)-/i.test(name.trim());
}

/** @param {unknown} eventOutput @param {unknown} screenName @returns {boolean} */
export function matchesScreen(eventOutput, screenName) {
    const out = typeof eventOutput === "string" ? eventOutput.trim() : "";
    const screen = typeof screenName === "string" ? screenName.trim() : "";
    if (!out || !screen) return true;
    return out === screen;
}

/** @param {unknown} screenName @param {unknown} focusedName @param {number} screenCount @returns {boolean} */
export function matchesVolumeScreen(screenName, focusedName, screenCount) {
    if (screenCount <= 1) return true;
    const screen = typeof screenName === "string" ? screenName.trim() : "";
    const focused = typeof focusedName === "string" ? focusedName.trim() : "";
    if (!screen || !focused) return true;
    return screen === focused;
}

/** @param {unknown} text @returns {{ output: string, value: number } | null} */
export function parseDdcLine(text) {
    const raw = String(text || "").trim();
    if (!raw) return null;
    const parts = raw.split(/\s+/);
    if (parts.length >= 2) {
        const value = Number(parts[1]);
        if (Number.isFinite(value) && value >= 0 && value <= 100) {
            return { output: parts[0], value: value };
        }
    }
    const only = Number(parts[0]);
    if (Number.isFinite(only) && only >= 0 && only <= 100) {
        return { output: "", value: only };
    }
    return null;
}

/** @param {boolean} active @param {boolean} brightnessFeed @param {boolean} screensOff @param {unknown} screenName @param {boolean} hasBacklight @returns {boolean} */
export function shouldPollBacklight(active, brightnessFeed, screensOff, screenName, hasBacklight) {
    if (!active || brightnessFeed || screensOff || !hasBacklight) return false;
    const screen = typeof screenName === "string" ? screenName.trim() : "";
    return screen === "" || isInternalScreen(screen);
}

/** @param {any} ev @returns {{ output: string, value: number, error: string } | null} */
export function parseBrightnessEvent(ev) {
    if (!ev || ev.kind !== "brightness") return null;
    const output = typeof ev.output === "string" ? ev.output : "";
    const error = typeof ev.error === "string" ? ev.error.trim() : "";
    const hasValue = typeof ev.value === "number" && Number.isFinite(ev.value);
    if (error || !hasValue) {
        return { output: output, value: -1, error: error || "Brightness unavailable" };
    }
    return { output: output, value: Math.max(0, Math.min(1, ev.value / 100)), error: "" };
}
