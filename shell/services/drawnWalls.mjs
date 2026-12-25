export const DRAWN = [
    { name: "Rain", drawn: "rain", step: 50, about: "Rain runs down a window, over your own picture." },
    { name: "Tide", drawn: "tide", step: 66, about: "A dark, quiet sea under your own picture." },
];

export function cards(folder) {
    return DRAWN.map(wall => Object.assign({ path: "", thumb: folder + "/" + wall.drawn + ".jpg" }, wall));
}

export function cost(onBattery, still) {
    if (still) return "It stays still because Reduce Motion is on.";
    return onBattery
        ? "Keeps the graphics chip working while you see it, also on battery, as you chose in Settings. Stops behind windows and on the lock screen."
        : "Keeps the graphics chip working while you see it. Stops behind windows, on battery and on the lock screen.";
}

export function isDrawnOn(choice, name) {
    return !!choice && choice.mode === "shader" && choice.path === name;
}

export function toClear(screens, choiceOf) {
    return screens.filter(name => choiceOf(name).mode !== "shader");
}

export function stepOf(name) {
    return (DRAWN.find(wall => wall.drawn === name) || DRAWN[0]).step;
}
