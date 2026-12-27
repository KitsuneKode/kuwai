/** @typedef {"away" | "everywhere" | "reach"} RecordControls */
/** @typedef {"none" | "dot" | "satellite"} RecordShow */

/** @param {string[]} screens @param {string[]} named @param {string} target @returns {string[]} */
export function recordedScreens(screens, named, target) {
    const list = Array.isArray(screens) ? screens.filter(s => !!s) : [];
    const listed = (Array.isArray(named) ? named : []).filter(n => list.indexOf(n) >= 0);
    if (listed.length) return listed;
    if (target && list.indexOf(target) >= 0) return [target];
    return list.slice();
}

/** @param {{ recording: boolean, here: boolean, anyFree: boolean, controls: string, reach: boolean, bare: boolean, away: boolean, follow?: boolean, reaper?: boolean }} o
 * @returns {RecordShow} */
export function recordShow(o) {
    if (!o || !o.recording || o.away) return "none";
    if (o.reaper && (o.here || o.follow)) return "none";
    const controls = o.controls === "everywhere" || o.controls === "reach" ? o.controls : "away";
    const satellite = controls === "everywhere" ? true
        : controls === "reach" ? !!o.reach
        : !o.here || ((!o.anyFree || !!o.follow) && !!o.reach);
    if (satellite) return "satellite";
    return o.bare ? "none" : "dot";
}

/** @param {string[]} before @param {string[]} after @returns {boolean} */
export function switchedScreens(before, after) {
    const a = (before || []).slice().sort().join(","), b = (after || []).slice().sort().join(",");
    return a !== "" && b !== "" && a !== b;
}

/** @typedef {"lock" | "manual" | "resumed" | "ended"} LockEvent */

/** @param {{ lockPaused: boolean, paused: boolean, canPause: boolean, stopping: boolean }} s @param {LockEvent} event
 * @returns {{ lockPaused: boolean, pause: boolean }} */
export function lockStep(s, event) {
    if (event === "lock") {
        const pause = !!s.canPause && !s.paused && !s.stopping;
        return { lockPaused: pause || (!!s.lockPaused && !!s.paused), pause: pause };
    }
    if (event === "manual" || event === "resumed" || event === "ended") return { lockPaused: false, pause: false };
    return { lockPaused: !!s.lockPaused, pause: false };
}

/** @param {boolean} paused @param {boolean} lockPaused @returns {string} */
export function pausedLabel(paused, lockPaused) {
    return !paused ? "" : lockPaused ? "Paused while locked" : "Paused";
}

/** @param {boolean} want @param {string} file @param {string} bin @returns {string[]} */
export function pauseArgs(want, file, bin) {
    const script = [
        "[ -s \"$1\" ] || exit 0",
        "p=$(head -n1 \"$1\" 2>/dev/null | cut -f5)",
        "[ \"${p:-0}\" = \"$2\" ] && exit 0",
        "[ \"$2\" = 1 ] && exec \"$3\" pause",
        "\"$3\" resume; s=$?",
        "[ \"$s\" -eq 2 ] && exec \"$3\" pause",
        "exit \"$s\"",
    ].join("\n");
    return ["sh", "-c", script, "sh", file, want ? "1" : "0", bin];
}

export function privacyMarks({awake = false, row = false, cam = false, mic = false, known = false,
    sharing = false, recording = false, recorded = false, clean = false} = {}) {
    const corner = awake && !row;
    return { cam: corner && cam, mic: corner && mic, share: corner && known && sharing,
        rec: awake && recording && !clean && !recorded };
}
