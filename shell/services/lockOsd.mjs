export function isInternalScreen(name) {
    return typeof name === "string" && /^(?:eDP|LVDS|DSI)-/i.test(name.trim());
}

export function matchesScreen(eventOutput, screenName) {
    const out = typeof eventOutput === "string" ? eventOutput.trim() : "";
    const screen = typeof screenName === "string" ? screenName.trim() : "";
    if (!out || !screen) return true;
    return out === screen;
}

export function matchesVolumeScreen(screenName, focusedName, screenCount) {
    if (screenCount <= 1) return true;
    const screen = typeof screenName === "string" ? screenName.trim() : "";
    const focused = typeof focusedName === "string" ? focusedName.trim() : "";
    if (!screen || !focused) return true;
    return screen === focused;
}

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

export function shouldPollBacklight(active, brightnessFeed, screensOff, screenName, hasBacklight) {
    if (!active || brightnessFeed || screensOff || !hasBacklight) return false;
    const screen = typeof screenName === "string" ? screenName.trim() : "";
    return screen === "" || isInternalScreen(screen);
}
