// @ts-check

/** @typedef {{ id: string, label: string }} Choice */
/** @typedef {{ slot: string, fingers: number, diagram: string, title: string, gestureLabel: string, defaultAction: string, choices: readonly Choice[], caps: readonly string[] }} GestureSpec */

/** @type {readonly GestureSpec[]} */
export const TRACKPAD_GESTURES = Object.freeze([
    {
        slot: "3h",
        fingers: 3,
        diagram: "swipe-h",
        title: "Three fingers sideways",
        gestureLabel: "3-finger swipe left / right",
        defaultAction: "workspace",
        choices: [
            { id: "workspace", label: "Workspaces" },
            { id: "scroll_move", label: "Columns" },
            { id: "off", label: "Off" }
        ],
        caps: ["3 fingers", "← / →"]
    },
    {
        slot: "3v",
        fingers: 3,
        diagram: "swipe-v",
        title: "Three fingers up / down",
        gestureLabel: "3-finger swipe up / down",
        defaultAction: "overview",
        choices: [
            { id: "overview", label: "Mission Control" },
            { id: "volume", label: "Volume" },
            { id: "brightness", label: "Brightness" },
            { id: "off", label: "Off" }
        ],
        caps: ["3 fingers", "↑ / ↓"]
    },
    {
        slot: "3v-alt",
        fingers: 3,
        diagram: "swipe-v",
        title: "Alt + three fingers up / down",
        gestureLabel: "Alt + 3-finger swipe up / down",
        defaultAction: "volume",
        choices: [
            { id: "volume", label: "Volume" },
            { id: "brightness", label: "Brightness" },
            { id: "overview", label: "Mission Control" },
            { id: "off", label: "Off" }
        ],
        caps: ["Alt", "3 fingers", "↑ / ↓"]
    },
    {
        slot: "3p",
        fingers: 3,
        diagram: "pinch",
        title: "Three-finger pinch",
        gestureLabel: "3-finger pinch in / out",
        defaultAction: "float",
        choices: [
            { id: "float", label: "Tile / Float" },
            { id: "zoom", label: "Cursor zoom" },
            { id: "off", label: "Off" }
        ],
        caps: ["3 fingers", "Pinch"]
    },
    {
        slot: "4h",
        fingers: 4,
        diagram: "swipe-h",
        title: "Four fingers sideways",
        gestureLabel: "4-finger swipe left / right",
        defaultAction: "scroll_move",
        choices: [
            { id: "scroll_move", label: "Columns" },
            { id: "workspace", label: "Workspaces" },
            { id: "off", label: "Off" }
        ],
        caps: ["4 fingers", "← / →"]
    },
    {
        slot: "4v",
        fingers: 4,
        diagram: "swipe-v",
        title: "Four fingers up / down",
        gestureLabel: "4-finger swipe up / down",
        defaultAction: "brightness",
        choices: [
            { id: "brightness", label: "Brightness" },
            { id: "volume", label: "Volume" },
            { id: "overview", label: "Mission Control" },
            { id: "off", label: "Off" }
        ],
        caps: ["4 fingers", "↑ / ↓"]
    },
    {
        slot: "4v-super",
        fingers: 4,
        diagram: "swipe-v",
        title: "Super + four fingers up / down",
        gestureLabel: "Super + 4-finger swipe up / down",
        defaultAction: "fullscreen",
        choices: [
            { id: "fullscreen", label: "Fullscreen / Max" },
            { id: "off", label: "Off" }
        ],
        caps: ["Super", "4 fingers", "↑ / ↓"]
    },
    {
        slot: "4p",
        fingers: 4,
        diagram: "pinch",
        title: "Four-finger pinch in",
        gestureLabel: "4-finger pinch in",
        defaultAction: "overview",
        choices: [
            { id: "overview", label: "Mission Control" },
            { id: "special", label: "Scratchpad" },
            { id: "off", label: "Off" }
        ],
        caps: ["4 fingers", "Pinch in"]
    },
    {
        slot: "4p-alt",
        fingers: 4,
        diagram: "pinch",
        title: "Alt + four-finger pinch",
        gestureLabel: "Alt + 4-finger pinch",
        defaultAction: "special",
        choices: [
            { id: "special", label: "Scratchpad" },
            { id: "off", label: "Off" }
        ],
        caps: ["Alt", "4 fingers", "Pinch"]
    },
    {
        slot: "4p-super",
        fingers: 4,
        diagram: "pinch",
        title: "Super + four-finger pinch",
        gestureLabel: "Super + 4-finger pinch",
        defaultAction: "zoom",
        choices: [
            { id: "zoom", label: "Cursor zoom" },
            { id: "off", label: "Off" }
        ],
        caps: ["Super", "4 fingers", "Pinch"]
    }
]);

export const ACTION_DESC = /** @type {Record<string, string>} */ (Object.freeze({
    workspace: "Switch workspace (reversible)",
    scroll_move: "Scroll column tape",
    overview: "Open Mission Control",
    volume: "Adjust volume",
    brightness: "Adjust brightness",
    float: "Pinch in to tile, pinch out to float",
    zoom: "Live zoom at the cursor",
    fullscreen: "Up for fullscreen, down for maximize",
    special: "Toggle scratchpad",
    off: "Disabled"
}));

export const THUMB_MODES = Object.freeze([
    { id: "app", label: "Apps" },
    { id: "per-app", label: "Smart" },
    { id: "workspace", label: "Workspaces" },
    { id: "columns", label: "Columns" },
    { id: "overview", label: "Overview" },
    { id: "volume", label: "Volume" },
    { id: "media", label: "Media" }
]);

export const TILT_MODES = Object.freeze([
    { id: "app", label: "Apps" },
    { id: "columns", label: "Columns" },
    { id: "workspace", label: "Workspaces" },
    { id: "volume", label: "Volume" }
]);

export const GAP_CLICK_MODES = Object.freeze([
    { id: "off", label: "Off" },
    { id: "overview", label: "Overview" },
    { id: "launcher", label: "Launcher" },
    { id: "maximize", label: "Maximize" }
]);

export const HOT_CORNER_MODES = Object.freeze([
    { id: "off", label: "Off" },
    { id: "overview", label: "Overview" },
    { id: "launcher", label: "Launcher" },
    { id: "notifs", label: "Notifs" },
    { id: "controls", label: "Controls" },
    { id: "scratchpad", label: "Scratchpad" },
    { id: "lock", label: "Lock" }
]);

export const MAC_KEY_SUMMARY = Object.freeze([
    { keys: ["Super", "C"], text: "Copy (Ctrl+Shift+C in terminals)" },
    { keys: ["Super", "V"], text: "Paste (Ctrl+Shift+V in terminals; Clipboard moves to Super+Alt+V)" },
    { keys: ["Super", "X"], text: "Cut (does nothing in terminals)" },
    { keys: ["Super", "Z"], text: "Undo · Super+Shift+Z Redo (Ctrl+Z stays intact in terminals)" },
    { keys: ["Super", "T"], text: "New tab · Super+W Close tab (Ctrl+Shift+T / W in terminals)" },
    { keys: ["Super", "Q"], text: "Close / quit window" },
    { keys: ["Super", "Tab"], text: "Switch apps (release Super to switch; Mission Control on Super+Ctrl+↑)" },
    { keys: ["Super", "Space"], text: "Launcher (Spotlight-style)" }
]);

/**
 * Current configured action for a gesture slot given SessionState.values.
 * @param {Record<string, string> | null | undefined} kv
 * @param {GestureSpec} spec
 * @returns {string}
 */
export function gestureAction(kv, spec) {
    const raw = kv && kv["gest." + spec.slot];
    return raw || spec.defaultAction;
}

/**
 * Palette rows for active trackpad, mouse, and island gestures so Super+/
 * shows gestures alongside keyboard shortcuts.
 * @param {Record<string, string> | null | undefined} kv
 * @param {{ notchWheelVolume?: boolean }} [opts]
 */
export function gesturePaletteEntries(kv, opts) {
    const out = [];
    for (const spec of TRACKPAD_GESTURES) {
        const act = gestureAction(kv, spec);
        if (act === "off") continue;
        out.push({
            id: "g:" + spec.slot,
            kind: "gesture",
            group: "Gestures",
            sub: "Trackpad · " + spec.gestureLabel,
            text: ACTION_DESC[act] || act,
            name: spec.slot,
            on: true,
            fixed: true,
            keys: spec.caps.join(" + "),
            aid: "",
            altKeys: [],
            caps: spec.caps.slice(),
            alt: []
        });
    }
    const volume = !!opts && !!opts.notchWheelVolume;
    out.push({
        id: "g:notch-wheel",
        kind: "gesture",
        group: "Gestures",
        sub: "Mouse · Scroll on the notch",
        text: volume ? "Volume up and down" : "Turn through what’s live",
        name: "notch-wheel",
        on: true,
        fixed: true,
        keys: "Notch + Wheel",
        aid: "",
        altKeys: [],
        caps: ["Notch", "Wheel"],
        alt: []
    });
    out.push({
        id: "g:pills-wheel",
        kind: "gesture",
        group: "Gestures",
        sub: "Mouse · Scroll on workspace pills",
        text: "Step workspaces on the island",
        name: "pills-wheel",
        on: true,
        fixed: true,
        keys: "Pills + Wheel",
        aid: "",
        altKeys: [],
        caps: ["Pills", "Wheel"],
        alt: []
    });
    out.push({
        id: "g:notch-drop",
        kind: "gesture",
        group: "Gestures",
        sub: "Mouse · Drag file onto the notch",
        text: "Open drop shelf (Keep, Copy text, Send to phone)",
        name: "notch-drop",
        on: true,
        fixed: true,
        keys: "Drag file → Notch",
        aid: "",
        altKeys: [],
        caps: ["Drag file", "Notch"],
        alt: []
    });
    if (!kv || (kv["mouse.edge-tile"] || "on") === "on") {
        out.push({
            id: "g:edge-tile",
            kind: "gesture",
            group: "Gestures",
            sub: "Mouse · Drag floating window to edge",
            text: "Snap floating window to half screen or maximize",
            name: "edge-tile",
            on: true,
            fixed: true,
            keys: "Drag → Edge",
            aid: "",
            altKeys: [],
            caps: ["Drag", "Screen edge"],
            alt: []
        });
    }
    return out;
}

/** @param {string | undefined} layout @param {string | undefined} variant @param {string} id @returns {{ layout: string, variant: string }} */
export function toggleLayout(layout, variant, id) {
    const variants = String(variant || "").split(",");
    const pairs = String(layout || "us").split(",").map((name, i) => ({ name, variant: variants[i] || "" })).filter(x => x.name);
    const kept = pairs.filter(x => x.name !== id);
    const next = kept.length < pairs.length ? kept : pairs.concat([{ name: id, variant: "" }]);
    if (!next.length) next.push({ name: "us", variant: "" });
    return { layout: next.map(x => x.name).join(","), variant: next.some(x => x.variant) ? next.map(x => x.variant).join(",") : "" };
}
