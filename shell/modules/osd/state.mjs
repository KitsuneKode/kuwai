// @ts-check

/**
 * @typedef {{ name: string, wired?: boolean }} OsdOutput
 * @typedef {{ name: string, key: string, image?: string, title?: string }} OsdExternalInput
 * @typedef {{ key: string, glyph?: string, image?: string, title?: string, link: string, gone: boolean }} OsdPendingCard
 * @typedef {{
 *   armed: boolean, sinkSwitchedAt: number, sinkTries: number,
 *   lastOut: OsdOutput | null, leftOut: OsdOutput | null,
 *   firstSeen: Record<string, number>, knownIns: OsdExternalInput[],
 *   insChangedAt: number, inWas: string, soundOutWas: string, soundInWas: string
 * }} OsdState
 * @typedef {{ raw: string, title: string }} SourceInfo
 */

export const SWITCH_SETTLE_MS = 600;
export const ZERO_HOLD_MS = 400;
export const FRESH_NODE_MS = 10000;
export const INPUT_SETTLE_SUPPRESS_MS = 2500;
export const MAX_SINK_TRIES = 12;

/** @returns {OsdState} */
export function createOsdState() {
    return {
        armed: false,
        sinkSwitchedAt: 0,
        sinkTries: 0,
        lastOut: null,
        leftOut: null,
        firstSeen: {},
        knownIns: [],
        insChangedAt: 0,
        inWas: "",
        soundOutWas: "",
        soundInWas: ""
    };
}

/** @param {OsdState} state @param {number} volume @param {number} now @returns {"ignore" | "holdZero" | "show"} */
export function volumeDecision(state, volume, now) {
    if (!state.armed || volume < 0 || now - state.sinkSwitchedAt <= SWITCH_SETTLE_MS) return "ignore";
    return volume === 0 ? "holdZero" : "show";
}

/** @param {OsdState} state @param {number} volume @param {number} now @returns {boolean} */
export function shouldFireZeroHold(state, volume, now) {
    return !!(state.armed && now - state.sinkSwitchedAt > ZERO_HOLD_MS && volume === 0);
}

/** @param {OsdState} state @param {number} now @returns {boolean} */
export function shouldShowMute(state, now) {
    return !!(state.armed && now - state.sinkSwitchedAt > SWITCH_SETTLE_MS);
}

/** @param {Record<string, number> | null | undefined} firstSeen @param {string[]} deviceNames @param {boolean} armed @param {number} now @returns {Record<string, number>} */
export function updateFirstSeen(firstSeen, deviceNames, armed, now) {
    /** @type {Record<string, number>} */
    const seen = {};
    const prev = firstSeen || {};
    for (let i = 0; i < deviceNames.length; i++) {
        const name = deviceNames[i];
        seen[name] = prev[name] || (armed ? now : 1);
    }
    return seen;
}

/** @param {Record<string, number> | null | undefined} firstSeen @param {string} name @param {number} now @param {number} [windowMs] @returns {boolean} */
export function isFreshNode(firstSeen, name, now, windowMs) {
    const limit = windowMs || FRESH_NODE_MS;
    const t = (firstSeen && firstSeen[name]) || 0;
    return t > 0 && now - t < limit;
}

/** @param {OsdOutput | null | undefined} leftOut @param {string} currentOutName @param {string[] | null | undefined} nodeNames @returns {boolean} */
export function isUnplugged(leftOut, currentOutName, nodeNames) {
    if (!leftOut || !leftOut.wired) return false;
    if (currentOutName && leftOut.name === currentOutName) return false;
    return !(nodeNames || []).includes(leftOut.name);
}

/**
 * @param {{
 *   bar?: string, leftOut?: OsdOutput | null, currentOut?: OsdOutput | null,
 *   currentOutName: string, nodeNames?: string[], firstSeen?: Record<string, number>,
 *   now: number, quietSound?: boolean
 * }} opts
 * @returns {{ notifyGone: boolean, action: "inputCard" | "showVolume" }}
 */
export function resolveOutputSwitch(opts) {
    const notifyGone = opts.bar === "island" && isUnplugged(opts.leftOut, opts.currentOutName, opts.nodeNames);
    const current = opts.currentOut;
    const showConnectedCard = !!(
        opts.bar === "island" &&
        current &&
        current.wired &&
        isFreshNode(opts.firstSeen, opts.currentOutName, opts.now) &&
        !opts.quietSound
    );
    return {
        notifyGone,
        action: showConnectedCard ? "inputCard" : "showVolume"
    };
}

/**
 * @param {OsdExternalInput[] | null | undefined} knownIns
 * @param {OsdExternalInput[] | null | undefined} currentIns
 * @param {{ armed?: boolean, bar?: string, prevChangedAt?: number, externalMicGlyph?: string, now: number }} opts
 * @returns {{ knownIns: OsdExternalInput[], baselineKeys: string[], pendingCard: OsdPendingCard | null, insChangedAt: number }}
 */
export function diffExternalInputs(knownIns, currentIns, opts) {
    const prev = knownIns || [];
    const curr = currentIns || [];
    const added = curr.filter(x => !prev.some(k => k.name === x.name));
    const gone = prev.filter(k => !curr.some(x => x.name === k.name));
    if (!opts.armed) {
        return {
            knownIns: curr,
            baselineKeys: curr.map(x => x.key),
            pendingCard: null,
            insChangedAt: opts.prevChangedAt || 0
        };
    }
    if (opts.bar !== "island" || (!added.length && !gone.length)) {
        return {
            knownIns: curr,
            baselineKeys: [],
            pendingCard: null,
            insChangedAt: opts.prevChangedAt || 0
        };
    }
    const pick = added.length ? added[added.length - 1] : gone[gone.length - 1];
    return {
        knownIns: curr,
        baselineKeys: [],
        pendingCard: {
            key: pick.key,
            glyph: opts.externalMicGlyph,
            image: pick.image,
            title: pick.title,
            link: "usb",
            gone: !added.length
        },
        insChangedAt: opts.now
    };
}

/** @param {OsdPendingCard | null | undefined} pendingCard @param {SourceInfo | null | undefined} currentSourceInfo @returns {(OsdPendingCard & { detail: string }) | null} */
export function resolveInputCard(pendingCard, currentSourceInfo) {
    if (!pendingCard) return null;
    const isIt = !!currentSourceInfo && currentSourceInfo.raw.toLowerCase() === pendingCard.key;
    const detail = pendingCard.gone
        ? (currentSourceInfo ? "Input on " + currentSourceInfo.title : "")
        : isIt ? "Microphone"
        : (currentSourceInfo ? "Input is still " + currentSourceInfo.title : "Microphone");
    return Object.assign({}, pendingCard, { detail });
}

/** @param {{ sourceName?: string, now: number, insChangedAt: number, quietSound?: boolean, inWas?: string }} opts @returns {boolean} */
export function shouldAnnounceInputSwitch(opts) {
    if (!opts.sourceName) return false;
    if (opts.now - opts.insChangedAt < INPUT_SETTLE_SUPPRESS_MS) return false;
    if (opts.quietSound) return false;
    return opts.sourceName !== opts.inWas;
}

/** @param {{ armed?: boolean, outName?: string, soundOutWas?: string, sourceName?: string, soundInWas?: string }} opts @returns {"none" | "showVolume" | "inSwitch"} */
export function resolveSoundClose(opts) {
    if (!opts.armed) return "none";
    if (opts.outName && opts.outName !== opts.soundOutWas) return "showVolume";
    if (opts.sourceName && opts.sourceName !== opts.soundInWas) return "inSwitch";
    return "none";
}

/** @param {string | null | undefined} text @returns {{ volume: number, muted: boolean } | null} */
export function parseWpctlVolume(text) {
    const s = String(text || "");
    const m = /Volume:\s*([0-9]+(?:\.[0-9]+)?)/.exec(s);
    if (!m) return null;
    const volume = Number(m[1]);
    if (!isFinite(volume) || volume < 0) return null;
    return { volume, muted: /\[MUTED\]/.test(s) };
}

/**
 * @param {{ asked?: string, shown?: string, showing?: boolean, explicit?: boolean, focused?: string, screens: ReadonlyArray<string> }} opts
 * @returns {string}
 */
export function hudScreen(opts) {
    const has = (/** @type {string | undefined} */ n) => !!n && opts.screens.indexOf(n) >= 0;
    if (opts.showing && !opts.explicit && has(opts.shown)) return /** @type {string} */ (opts.shown);
    if (has(opts.asked)) return /** @type {string} */ (opts.asked);
    if (has(opts.shown)) return /** @type {string} */ (opts.shown);
    if (has(opts.focused)) return /** @type {string} */ (opts.focused);
    return opts.screens.length ? opts.screens[0] : "";
}

/** @param {number | null | undefined} v @returns {"sun-horizon" | "sun-dim" | "sun"} */
export function brightnessGlyph(v) {
    if (v === null || v === undefined || !Number.isFinite(v) || v < 34) return "sun-horizon";
    return v < 67 ? "sun-dim" : "sun";
}
