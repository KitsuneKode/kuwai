// @ts-check
export const ASK_MS = 12000;

/**
 * @param {{ name: string, title: string, detail: string }} screen
 * @param {(choice: "mirror" | "left") => void} choose
 */
export function card(screen, choose) {
    return {
        key: "display:" + screen.name,
        kind: "update",
        id: "display-place",
        ok: true,
        icon: "monitor",
        title: screen.title,
        sub: screen.detail ? "To the right · " + screen.detail : "Beside your screen, to the right",
        act: {
            secondary: ["Mirror", () => choose("mirror")],
            primary: ["Put left", () => choose("left")]
        }
    };
}

export const PLACES = [
    { id: "extend", label: "Auto" },
    { id: "left", label: "Left" },
    { id: "right", label: "Right" },
    { id: "above", label: "Above" },
    { id: "below", label: "Below" },
    { id: "mirror", label: "Mirror" }
];

/** @param {{ name: string, description?: string }[]} screens */
export function anchor(screens) {
    return screens.find(s => /^(eDP|LVDS|DSI)-/.test(s.name)) || screens[0] || null;
}

/**
 * @param {{ name: string, description?: string }[]} screens
 * @param {string} name
 */
export function placeable(screens, name) {
    const base = anchor(screens);
    return screens.length > 1 && !!base && base.name !== name;
}

/**
 * @param {string} place
 * @param {{ name: string, description?: string }[]} screens
 */
export function placeDetail(place, screens) {
    const base = anchor(screens);
    const other = screens.length === 2 && base ? base.description || base.name : "your other screens";
    if (place === "mirror") return "Shows the same picture as " + (base ? base.description || base.name : "your other screen");
    if (place === "above") return "Above " + other;
    if (place === "below") return "Below " + other;
    if (place === "left") return "To the left of " + other;
    if (place === "right") return "To the right of " + other;
    return "Its saved place, or to the right";
}
