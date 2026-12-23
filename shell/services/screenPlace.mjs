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
