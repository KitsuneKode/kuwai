export function fit(length, windowLength) {
    return Math.min(length, windowLength - 40);
}

export function launcherRows(rowHeight) {
    return Math.max(3, Math.floor(350 / rowHeight));
}

export function launcherHeight(rowHeight, footerHeight) {
    return 64 + launcherRows(rowHeight) * rowHeight + footerHeight;
}
